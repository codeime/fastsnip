import AppKit
import ServiceManagement

/// The app was called sniplite, with another app id, until it became Fastsnip.
///
/// The updater of those versions installs only a "sniplite.app" with the old id, from a zip whose
/// name ends in "_macos.zip". So each release also has such a zip: its sniplite.app is this same
/// program under the old name and id, with Fastsnip.app inside. Opened by the old updater, it puts
/// Fastsnip.app beside itself, opens it and is gone (`handOver`). Fastsnip's first start then takes
/// the settings over (`takeOver`). Fastsnip itself updates from the zip ending in "_mac.zip", which
/// the old versions pass over.
@MainActor
enum Rename {
    /// The ids before this one, the latest first: sniplite's, and the one it had until 1.0.1.
    nonisolated static let oldIDs = ["io.github.codeime.sniplite", "io.github.mrtangluyao.sniplite"]
    private static let doneKey = "movedFromSniplite"
    /// Left in the old settings by `handOver`: sniplite was opened at login.
    private static let loginKey = "moveLaunchAtLogin"

    // MARK: in the old sniplite.app

    /// The Fastsnip.app carried inside, when this is the sniplite.app made for the old updater.
    static var carried: URL? {
        guard let id = Bundle.main.bundleIdentifier, oldIDs.contains(id) else { return nil }
        return Bundle.main.url(forResource: "Fastsnip", withExtension: "app")
    }

    /// Puts Fastsnip.app beside this app and opens it once this one has quit; this one is then deleted.
    /// If it cannot be put there, this one stays as it is, and the releases page opens.
    static func handOver(_ new: URL) {
        let old = Bundle.main.bundleURL
        let dest: URL
        do { dest = try place(new, in: old.deletingLastPathComponent()) } catch {
            Log.write("moving to Fastsnip failed: \(error.localizedDescription)")
            let a = NSAlert()
            a.messageText = L.t("renameFailed")
            a.informativeText = String(format: L.t("renameFailedInfo"), error.localizedDescription)
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
            NSWorkspace.shared.open(URL(string: "https://github.com/\(Updater.repo)/releases/latest")!)
            return
        }
        // a login item belongs to the app id: off here, on again in Fastsnip
        if SMAppService.mainApp.status == .enabled {
            UserDefaults.standard.set(true, forKey: loginKey)
            try? SMAppService.mainApp.unregister()
        }
        // its permission entries: here, since tccutil knows only the apps that are there
        if let id = Bundle.main.bundleIdentifier { Permission.allCases.forEach { $0.resetEntry(for: id) } }
        Log.write("sniplite is now Fastsnip: \(dest.path)")
        Log.flush()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while kill -0 \"$0\" 2>/dev/null && [ \"$n\" -lt 150 ]; do sleep 0.2; n=$((n+1)); done; if [ -d \"$2\" ] && open \"$2\"; then rm -rf \"$1\"; fi",
                       String(ProcessInfo.processInfo.processIdentifier), old.path, dest.path]
        try? p.run()
    }

    /// Copies the app into the folder. One of the same id already there is replaced, unless it is newer;
    /// anything else of that name is left alone, and that is an error.
    nonisolated static func place(_ new: URL, in folder: URL) throws -> URL {
        let fm = FileManager.default
        let dest = folder.appendingPathComponent(new.lastPathComponent)
        func info(_ app: URL, _ key: String) -> String? {
            NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?[key] as? String
        }
        let there = fm.fileExists(atPath: dest.path)
        if there {
            guard let id = info(dest, "CFBundleIdentifier"), id == info(new, "CFBundleIdentifier")
            else { throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: dest.path]) }
            let v = "CFBundleShortVersionString"
            if Updater.newer(info(dest, v) ?? "0", than: info(new, v) ?? "0") { return dest }
        }
        // whole before it has its name
        let part = folder.appendingPathComponent(".Fastsnip-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: part) }
        try fm.copyItem(at: new, to: part)
        if there { _ = try fm.replaceItemAt(dest, withItemAt: part) } else { try fm.moveItem(at: part, to: dest) }
        return dest
    }

    // MARK: in Fastsnip

    /// The first start of Fastsnip: takes over the settings kept under the old id, and whether it opens
    /// at login, and removes the old ids' permission entries, which would otherwise stay in System
    /// Settings' lists, switched on but applying to nothing (that works only for a sniplite.app still
    /// there, as after an install by hand; `handOver` does it for the one it deletes). A sniplite still
    /// running is asked to quit: both would answer the same shortcuts.
    static func takeOver() {
        let d = UserDefaults.standard
        guard Bundle.main.bundleIdentifier == Permission.bundleID, !d.bool(forKey: doneKey) else { return }
        var old: [String: Any]?
        for id in oldIDs {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
            if old == nil, let found = d.persistentDomain(forName: id), !found.isEmpty {
                old = found
                let taken = settings(from: found, present: { d.object(forKey: $0) != nil })
                for (k, v) in taken { d.set(v, forKey: k) }
                Log.write("settings taken over from \(id): \(taken.count) values")
            }
        }
        let idsToReset = oldIDs
        DispatchQueue.global(qos: .utility).async {
            for id in idsToReset {
                for p in Permission.allCases { p.resetEntry(for: id) }
            }
        }
        if old?[loginKey] as? Bool == true {
            do { try SMAppService.mainApp.register() } catch { Log.write("open at login not set: \(error.localizedDescription)") }
        }
        d.set(true, forKey: doneKey)
    }

    /// What to take from the old settings: all that is not set here already, without the marks of a move.
    nonisolated static func settings(from old: [String: Any], present: (String) -> Bool) -> [String: Any] {
        old.filter { !["moveLaunchAtLogin", "movedFromOldID"].contains($0.key) && !present($0.key) }
    }
}
