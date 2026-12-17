import AppKit
import os
import UniformTypeIdentifiers

enum Clipboard {
    /// Copies an image as PNG and TIFF, with its size in points so it pastes at screen size.
    static func copy(_ img: CGImage, size: CGSize) {
        let rep = NSBitmapImageRep(cgImage: img)
        rep.size = size
        let pb = NSPasteboard.general
        pb.clearContents()
        if let png = rep.representation(using: .png, properties: [:]) { pb.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
    }
}

enum Saver {
    private static var lastDir: URL? {
        get { UserDefaults.standard.url(forKey: "saveDir") }
        set { UserDefaults.standard.set(newValue, forKey: "saveDir") }
    }

    static func save(_ img: CGImage, size: CGSize) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Fastsnip_\(FileName.stamp()).png"
        panel.allowedContentTypes = [.png, .jpeg]
        panel.directoryURL = lastDir ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        lastDir = url.deletingLastPathComponent()
        let rep = NSBitmapImageRep(cgImage: img)
        rep.size = size
        let jpeg = ["jpg", "jpeg"].contains(url.pathExtension.lowercased())
        guard let data = rep.representation(using: jpeg ? .jpeg : .png, properties: jpeg ? [.compressionFactor: 0.92] : [:]) else {
            NSAlert(error: CocoaError(.fileWriteUnknown)).runModal()
            return
        }
        do { try data.write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
    }
}

/// File names with the date and time, the same whatever the region and calendar macOS is set to
/// (a Buddhist or Japanese calendar, Arabic digits would change them).
enum FileName {
    private static let formatter: OSAllocatedUnfairLock<DateFormatter> = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyyMMdd_HHmmss"
        return OSAllocatedUnfairLock(initialState: f)
    }()
    static func stamp(_ d: Date = Date()) -> String {
        formatter.withLock { $0.string(from: d) }
    }
}

enum TextInput {
    /// Plain typing: no completion, spelling, substitutions, predictions or Writing Tools,
    /// so the system's AutoFill / text services have nothing to attach to.
    static func quiet(_ tv: NSTextView) {
        tv.isAutomaticTextCompletionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.inlinePredictionType = .no
        tv.smartInsertDeleteEnabled = false
        tv.allowsCharacterPickerTouchBarItem = false
        if #available(macOS 15.0, *) { tv.writingToolsBehavior = .none }
    }
}

/// Diagnostics in ~/Library/Logs/Fastsnip.log (kept small: started over above 256 KB).
enum Log {
    private static let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Logs/Fastsnip.log")
    fileprivate static let q = DispatchQueue(label: "fastsnip.log")
    private static let iso = ISO8601DateFormatter()

    static func write(_ s: String) {
        guard let url else { return }
        let now = Date()
        let pid = getpid()
        q.async {
            let line = "\(iso.string(from: now)) [\(pid)] \(s)\n"
            guard let bytes = line.data(using: .utf8) else { return }
            let fm = FileManager.default
            let dir = url.deletingLastPathComponent()
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            if size > 262_144 { try? fm.removeItem(at: url) }
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: bytes)
            } else {
                try? bytes.write(to: url)
            }
        }
    }
}

extension Log {
    /// Waits until what was written is on disk (before quitting).
    static func flush() { q.sync {} }
}

/// The capture screens cover every display: if Fastsnip stopped responding while they are up,
/// nothing on the Mac could be used. While a capture is open, a thread of its own checks every
/// second that the main thread still answers; after 6 s without an answer Fastsnip quits, which
/// takes the capture screens away (the system's own Force Quit would be under them), and opens
/// again.
final class Watchdog {
    static let shared = Watchdog()
    private let queue = DispatchQueue(label: "sniplite.watchdog")
    private var timer: DispatchSourceTimer?
    /// When the main thread last answered, in system uptime: it stops while the Mac sleeps and
    /// never jumps with the clock, so neither looks like a hang. Read and written on `queue` only.
    private var lastAnswer: TimeInterval = 0
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// A capture opened (true) or closed (false). Nothing runs while no capture is open.
    func watch(_ on: Bool) {
        queue.async { [self] in
            timer?.cancel(); timer = nil
            guard on else { return }
            lastAnswer = Self.now
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(250))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume()
            timer = t
        }
    }

    /// Once a second: a tiny task for the main thread, which notes when it ran. While the main
    /// thread is stuck these wait in its queue (at most about six before the end).
    private func tick() {
        if Self.now - lastAnswer > 6 { giveUp() }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.queue.async { self.lastAnswer = Self.now }
        }
    }

    /// Quits at once and opens Fastsnip again. Nothing here may wait on the stuck main thread:
    /// the new one is started with posix_spawn, and _exit skips the clean-up an exit would run.
    private func giveUp() -> Never {
        Log.write("watchdog: no answer from the main thread for 6 s during a capture, quitting")
        let script = "n=0; while kill -0 \"$1\" 2>/dev/null && [ \"$n\" -lt 75 ]; do sleep 0.2; n=$((n+1)); done; /usr/bin/open \"$0\""
        let args = ["/bin/sh", "-c", script, Bundle.main.bundlePath, String(getpid())]
        var argv = args.map { strdup($0) } + [nil]
        var attr: posix_spawnattr_t?
        if posix_spawnattr_init(&attr) == 0 {
            posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        }
        var pid: pid_t = 0
        _ = posix_spawn(&pid, "/bin/sh", nil, &attr, &argv, environ)
        if attr != nil { posix_spawnattr_destroy(&attr) }
        _exit(3)
    }
}
