import AppKit

/// Checks GitHub for a newer Fastsnip for Mac and puts it in place of this one.
///
/// The check asks the GitHub API for this repository's recent releases and takes the highest
/// version (not GitHub's "latest", which is the one finished last): its version, its notes and the
/// download's address come back, nothing is sent. Updating downloads the release's
/// zip, checks that it holds Fastsnip (its id and the version expected) with an intact signature,
/// then, once Fastsnip has quit, a small script swaps the apps and opens the new one.
@MainActor
final class Updater {
    static let shared = Updater()
    static let repo = "codeime/fastsnip"
    /// Universal zip suffix (used by older versions and as fallback); per-arch zips use `_mac_arm64.zip` / `_mac_x86_64.zip`.
    nonisolated static let zipSuffix = "_mac.zip"

    /// This Mac's native CPU architecture (`arm64` or `x86_64`). Detects Rosetta 2 so an Intel build
    /// running on Apple Silicon upgrades to the native `arm64` package.
    nonisolated static var currentArch: String {
        #if arch(arm64)
        return "arm64"
        #else
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0, translated == 1 {
            return "arm64"
        }
        return "x86_64"
        #endif
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)            // the new version
        case downloading(Double)          // 0…1
        case installing
        case waiting                      // ready, once the capture that is open is over
        case failed(String)
    }

    var isIdleForRefresh: Bool {
        switch state {
        case .checking, .downloading, .installing, .waiting: return false
        case .idle, .upToDate, .available, .failed: return true
        }
    }

    struct Release {
        let version: String, zip: URL, page: URL, size: Int, body: String
        /// What is new, in Fastsnip's language: one entry a line, as the release's notes list them.
        var notes: [String] { Updater.notes(in: body, chinese: L.current != .en) }
    }

    /// The entries under "What's new" (or its Chinese heading) in a release's notes, up to the next heading.
    nonisolated static func notes(in body: String, chinese: Bool) -> [String] {
        let heading = chinese ? "### 更新内容" : "### What's new"
        var out: [String] = [], inside = false
        for raw in body.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") { inside = line == heading; continue }
            guard inside, !line.isEmpty else { continue }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { out.append(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)) }
            else if out.isEmpty { out.append(line) }
            else { out[out.count - 1] += " " + line }                  // an entry going on
        }
        return out
    }

    private(set) var state: State = .idle { didSet { onChange.forEach { $0.value(state) } } }
    private(set) var latest: Release?
    /// Who shows the state (the About page, the menu); keyed so a closed page can leave.
    var onChange: [ObjectIdentifier: (State) -> Void] = [:]

    private var download: URLSessionDownloadTask?
    private var progress: NSKeyValueObservation?
    /// Counts the downloads, so one given up says nothing more.
    private var round = 0
    private var waiting: Timer?
    private var unpacked: URL?                // the new app, while it waits

    nonisolated static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    /// a > b, as semantic versions: the numbers between the dots first; with those equal, a
    /// version without a pre-release part ("1.1") is above its betas ("1.1-beta.2"), and betas
    /// compare part by part ("beta.2" < "beta.10", "beta" < "rc").
    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        func split(_ v: String) -> ([Int], [Substring]?) {
            let parts = v.split(separator: "-", maxSplits: 1)
            let core = (parts.first ?? "").split(separator: ".").map { Int($0) ?? 0 }
            return (core, parts.count > 1 ? parts[1].split(separator: ".") : nil)
        }
        let (x, xp) = split(a), (y, yp) = split(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        switch (xp, yp) {
        case (nil, nil): return false
        case (nil, _?): return true
        case (_?, nil): return false
        case let (s?, t?):
            for i in 0..<max(s.count, t.count) {
                guard i < s.count else { return false }   // fewer parts: lower
                guard i < t.count else { return true }
                if s[i] == t[i] { continue }
                switch (Int(s[i]), Int(t[i])) {
                case let (m?, n?): return m > n
                case (_?, nil): return false              // numbers below words
                case (nil, _?): return true
                default: return s[i] > t[i]
                }
            }
            return false
        }
    }

    /// Whether a version is a pre-release ("1.1-beta.1"). A pre-release of Fastsnip is offered the
    /// pre-releases after it as well as the releases; a release is offered releases only.
    nonisolated static func isPrerelease(_ v: String) -> Bool { v.contains("-") }

    // MARK: checking

    /// Only accept HTTPS URLs on GitHub's own download/release hosts.
    nonisolated static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    /// Of the releases the API lists, the highest version that is published (not a draft; not a
    /// pre-release unless `betas`) and has a zip for this Mac (preferring `_mac_<arch>.zip`, falling back to `_mac.zip`).
    nonisolated static func highest(_ list: [[String: Any]], betas: Bool = false, arch: String = currentArch) -> Release? {
        let archSuffix = "_mac_\(arch).zip"
        return list.compactMap { json -> Release? in
            guard json["draft"] as? Bool != true,
                  let tag = json["tag_name"] as? String, tag.hasPrefix("macos-v"),
                  betas || (json["prerelease"] as? Bool != true && !isPrerelease(String(tag.dropFirst("macos-v".count)))),
                  let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
                  page.scheme?.lowercased() == "https",
                  let assets = json["assets"] as? [[String: Any]],
                  let asset = assets.first(where: { ($0["name"] as? String)?.hasSuffix(archSuffix) == true })
                    ?? assets.first(where: { ($0["name"] as? String)?.hasSuffix(zipSuffix) == true }),
                  let zip = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
                  zip.scheme?.lowercased() == "https"
            else { return nil }
            return Release(version: String(tag.dropFirst("macos-v".count)), zip: zip, page: page,
                           size: asset["size"] as? Int ?? 0, body: json["body"] as? String ?? "")
        }
        .max { newer($1.version, than: $0.version) }
    }

    /// At start-up and every few hours: when automatic checks are on and their period
    /// (a day, a week or a month) has gone by since the last one.
    func startAutomaticChecks() {
        Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { _ in Task { @MainActor in Updater.shared.checkIfDue() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.checkIfDue() }
    }

    private func checkIfDue() {
        guard Prefs.shared.autoCheckUpdates,
              Date().timeIntervalSince(Prefs.shared.lastUpdateCheck) > Prefs.shared.updateIntervalSeconds else { return }
        check(quiet: true)
    }

    /// `quiet`: an automatic check, which shows nothing unless a new version is found.
    func check(quiet: Bool = false) {
        switch state { case .checking, .downloading, .installing, .waiting: return; default: break }
        if !quiet { state = .checking }
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Updater.repo)/releases?per_page=50")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Fastsnip", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        let session = Self.ephemeralSession()
        session.dataTask(with: req) { data, response, error in
            let result: Result<Release, Error> = Result {
                if let error { throw error }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 { throw UpdateError.message("HTTP \(status)") }
                guard let data,
                      let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                      let r = Updater.highest(list, betas: Updater.isPrerelease(Updater.current))
                else { throw UpdateError.message(L.t("updNoRelease")) }
                return r
            }
            Task { @MainActor in
                let u = Updater.shared
                // an update was started while this was on its way: it goes on
                switch u.state { case .downloading, .installing, .waiting: return; default: break }
                switch result {
                case .success(let r):
                    Prefs.shared.lastUpdateCheck = Date()
                    u.latest = r
                    Log.write("update check: latest \(r.version), this \(Updater.current)")
                    if Updater.newer(r.version, than: Updater.current) {
                        // one the user skipped is not offered again, unless they ask
                        if quiet && Prefs.shared.skippedVersion == r.version { break }
                        u.state = .available(r.version)
                        if quiet { UpdateWindow.offer() } else { UpdateWindow.show(activate: true) }
                    } else if !quiet { u.state = .upToDate }
                case .failure(let e):
                    Log.write("update check failed: \(e.localizedDescription)")
                    if !quiet { u.state = .failed(String(format: L.t("updCheckFailed"), e.localizedDescription)) }
                }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    private static func ephemeralSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }

    // MARK: updating

    enum UpdateError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    func install() {
        switch state { case .available, .failed: break; default: return }
        guard let r = latest, Updater.isTrustedDownloadURL(r.zip) else { return }
        let app = URL(fileURLWithPath: Bundle.main.bundlePath)
        // the app can only be replaced where it can be written: else, the release page
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path),
              FileManager.default.isWritableFile(atPath: app.path) else {
            NSWorkspace.shared.open(r.page)
            return
        }
        state = .downloading(0)
        round += 1
        let mine = round
        let session = Self.ephemeralSession()
        let task = session.downloadTask(with: r.zip) { file, response, error in
            // the file is gone when this returns: move it first
            var kept: URL?
            if let file, (response as? HTTPURLResponse)?.statusCode == 200 {
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("Fastsnip-update-\(UUID().uuidString).zip")
                if (try? FileManager.default.moveItem(at: file, to: dest)) != nil { kept = dest }
            }
            let message = error?.localizedDescription ?? L.t("updDownloadFailed")
            Task { @MainActor in
                let u = Updater.shared
                guard u.round == mine else { if let kept { try? FileManager.default.removeItem(at: kept) }; return }   // given up
                u.progress = nil
                guard let kept else { u.state = .failed(String(format: L.t("updFailed"), message)); return }
                u.state = .installing
                u.unpackAndSwap(kept, release: r, replacing: app)
            }
        }
        progress = task.progress.observe(\.fractionCompleted) { p, _ in
            let f = p.fractionCompleted
            Task { @MainActor in
                if Updater.shared.round == mine, case .downloading = Updater.shared.state { Updater.shared.state = .downloading(f) }
            }
        }
        download = task
        task.resume()
        session.finishTasksAndInvalidate()
    }

    private func unpackAndSwap(_ zip: URL, release r: Release, replacing app: URL) {
        let mine = round
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<URL, Error> = Result {
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Fastsnip-update-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                var good = false
                defer {
                    try? FileManager.default.removeItem(at: zip)
                    if !good { try? FileManager.default.removeItem(at: dir) }
                }
                guard Updater.run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]) == 0 else { throw UpdateError.message(L.t("updUnzipFailed")) }
                let new = dir.appendingPathComponent("Fastsnip.app")
                // Reject symlinks (zip-slip) and verify bundle id, version, and signature integrity.
                let vals = try? new.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                guard vals?.isSymbolicLink != true, vals?.isDirectory == true,
                      let info = Bundle(url: new)?.infoDictionary,
                      info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                      info["CFBundleShortVersionString"] as? String == r.version,
                      Updater.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path]) == 0,
                      Updater.teamMatches(new: new, current: app)
                else { throw UpdateError.message(L.t("updNotValid")) }
                _ = Updater.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", new.path])
                good = true
                return new
            }
            DispatchQueue.main.async {
                guard Updater.shared.round == mine else {       // one from the settings process took its place
                    if case .success(let new) = result { try? FileManager.default.removeItem(at: new.deletingLastPathComponent()) }
                    return
                }
                switch result {
                case .success(let new):
                    if SettingsHelper.isChildProcess {
                        Updater.shared.unpacked = new
                        Updater.shared.state = .waiting
                        SettingsHelper.handOverUpdate(new)
                    } else {
                        Updater.shared.swapWhenFree(new, replacing: app)
                    }
                case .failure(let e): Updater.shared.state = .failed(String(format: L.t("updFailed"), e.localizedDescription))
                }
            }
        }
    }

    /// The new app the settings process has unpacked and checked: this process, the one that runs
    /// Fastsnip, puts it in place, since it is the one that has to quit for it. It takes the place
    /// of one this process has on its way: the settings process waits for this one.
    func adopt(_ new: URL) {
        switch state {
        case .downloading, .waiting: cancel()
        case .installing: round += 1
        default: break
        }
        adopted = true
        swapWhenFree(new, replacing: URL(fileURLWithPath: Bundle.main.bundlePath))
    }
    /// The settings process gave that update up while it waited.
    func dropAdopted() { if adopted { cancel() } }
    private var adopted = false

    /// The app could not be replaced: said here, and in the settings process if it is its update.
    func swapFailed(_ why: String) {
        state = .failed(why)
        if adopted { adopted = false; Self.tellFailed(why) }
    }
    /// (The tests take its place.)
    static var tellFailed: (String) -> Void = { SettingsHelper.updateFailed($0) }

    /// In the settings process: the main one could not replace the app. Trying again starts over.
    func handOverFailed(_ why: String) {
        guard state == .waiting else { return }
        if let dir = unpacked?.deletingLastPathComponent() { try? FileManager.default.removeItem(at: dir) }
        unpacked = nil
        state = .failed(why)
    }

    /// Not in the middle of a capture, nor before its picture is where it goes: it would be lost.
    private static var free: Bool { CaptureSession.current == nil && !ScrollCapture.isActive && Work.count == 0 }

    private func swapWhenFree(_ new: URL, replacing app: URL) {
        if Self.free { Updater.swap(new, app); return }
        unpacked = new
        state = .waiting
        waiting?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { t in
            MainActor.assumeIsolated {
                guard Self.free else { return }
                t.invalidate()
                Updater.shared.waiting = nil
                Updater.shared.unpacked = nil
                Updater.swap(new, app)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        waiting = t
    }
    /// The last step (the tests take its place).
    static var swap: (URL, URL) -> Void = { swapAndRelaunch($0, replacing: $1) }

    /// Gives up a download, or an update that waits for a capture to be over. One that failed can be
    /// installed again.
    func cancel() {
        switch state {
        case .downloading, .waiting: break
        case .failed where latest.map { Updater.newer($0.version, than: Updater.current) } == true: break
        default: return
        }
        if SettingsHelper.isChildProcess, state == .waiting { SettingsHelper.cancelUpdate() }
        adopted = false
        round += 1
        download?.cancel()
        download = nil
        progress = nil
        waiting?.invalidate()
        waiting = nil
        if let dir = unpacked?.deletingLastPathComponent() { try? FileManager.default.removeItem(at: dir) }
        unpacked = nil
        state = latest.map { .available($0.version) } ?? .idle
    }

    /// Not this version: it is not offered again by itself.
    func skip() {
        guard let r = latest, Updater.isTrustedDownloadURL(r.zip) else { return }
        Prefs.shared.skippedVersion = r.version
        state = .idle
    }

    /// After this Fastsnip has quit: stage the new app onto the same volume as the old one so the
    /// final swap is atomic, roll back cleanly if anything fails, remove the temp dir, then open.
    private static func swapAndRelaunch(_ new: URL, replacing app: URL) {
        Log.write("updating \(app.path) from \(new.path)")
        Log.flush()
        let tempParent = new.deletingLastPathComponent().path
        let script = """
        n=0; while kill -0 "$0" 2>/dev/null && [ "$n" -lt 150 ]; do sleep 0.2; n=$((n+1)); done
        staged="$1.new-$$"
        old="$1.old-$$"
        if ditto "$2" "$staged" && mv "$1" "$old"; then
            if mv "$staged" "$1"; then
                rm -rf "$old" "$3"
            else
                rm -rf "$staged"
                [ -d "$old" ] && mv "$old" "$1"
            fi
        else
            rm -rf "$staged"
        fi
        open "$1"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, String(ProcessInfo.processInfo.processIdentifier), app.path, new.path, tempParent]
        // without the script nothing would take this one's place: it stays
        do { try p.run() } catch {
            shared.swapFailed(String(format: L.t("updFailed"), error.localizedDescription))
            return
        }
        NSApp.terminate(nil)
    }

    /// If the running app is signed with a TeamIdentifier, require the update to have the exact same one.
    nonisolated private static func teamMatches(new: URL, current: URL) -> Bool {
        guard let curTeam = teamID(of: current) else { return true }
        return teamID(of: new) == curTeam
    }

    nonisolated private static func teamID(of app: URL) -> String? {
        let p = Process()
        let err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["-dvv", app.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        guard (try? p.run()) != nil else { return nil }
        let data = (try? err.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(separator: "\n") where line.hasPrefix("TeamIdentifier=") {
            let id = String(line.dropFirst("TeamIdentifier=".count)).trimmingCharacters(in: .whitespaces)
            return id.isEmpty || id == "not set" ? nil : id
        }
        return nil
    }

    @discardableResult
    nonisolated private static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
