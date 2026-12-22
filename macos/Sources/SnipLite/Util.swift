import AppKit
import os
import UniformTypeIdentifiers

/// Work whose result the user is waiting for, with no window of its own that says so: a picture on
/// its way to the clipboard or a file, a save panel, text being read. Fastsnip does not quit by
/// itself (an update, the refresh while locked) as long as there is any. Main thread only.
enum Work {
    private(set) static var count = 0
    static func begin() { count += 1 }
    static func end() { count = max(0, count - 1) }
}

/// Runs a modal alert from the run loop, not from a block on the main queue: that queue stands
/// still until such a block returns, and with it the shortcuts and everything else sent there.
private func modally(_ run: @escaping () -> Void) {
    RunLoop.main.perform(inModes: [.common], block: run)
    CFRunLoopWakeUp(CFRunLoopGetMain())
}

enum Clipboard {
    private static let queue = DispatchQueue(label: "fastsnip.clipboard", qos: .userInitiated)

    /// Copies an image as PNG and TIFF, with its size in points so it pastes at screen size. The
    /// clipboard is taken at once, so what is copied after this stays; the data is made off the
    /// main thread (a whole screen as PNG takes 60 ms and more, and the event tap that every key
    /// press goes through is on it). Whoever pastes before it is ready waits for it.
    static func copy(_ img: CGImage, size: CGSize, to pb: NSPasteboard = .general) {
        let data = ImageData(), item = NSPasteboardItem()
        item.setDataProvider(data, forTypes: [.png, .tiff])
        pb.clearContents()
        pb.writeObjects([item])
        let mine = pb.changeCount
        Work.begin()
        queue.async {
            autoreleasepool {
                let rep = NSBitmapImageRep(cgImage: img)
                rep.size = size
                data.set(png: rep.representation(using: .png, properties: [:]), tiff: rep.tiffRepresentation)
            }
            DispatchQueue.main.async {
                defer { Work.end() }
                guard pb.changeCount == mine else { return }     // something else was copied since
                let (png, tiff) = data.get()
                guard png != nil || tiff != nil else { pb.clearContents(); NSSound.beep(); return }
                // the data itself in place of the promise: it stays when Fastsnip quits
                if let png { pb.setData(png, forType: .png) }
                if let tiff { pb.setData(tiff, forType: .tiff) }
            }
        }
    }

    /// The data of a copy, promised to the clipboard before it is made.
    private final class ImageData: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
        private let made = DispatchGroup()
        private var png: Data?, tiff: Data?      // set once, before `made` is over; read after it
        override init() { super.init(); made.enter() }
        func set(png: Data?, tiff: Data?) { self.png = png; self.tiff = tiff; made.leave() }
        func get() -> (png: Data?, tiff: Data?) { made.wait(); return (png, tiff) }
        func pasteboard(_ pb: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            let d = get()
            if let data = type == .png ? d.png : d.tiff { item.setData(data, forType: type) }
        }
    }
}

enum Saver {
    private static var lastDir: URL? {
        get { UserDefaults.standard.url(forKey: "saveDir") }
        set { UserDefaults.standard.set(newValue, forKey: "saveDir") }
    }
    private static var panels: [NSSavePanel] = []

    /// Brings an open save panel back to the front.
    static func focus() {
        guard let p = panels.last else { return }
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    /// Asks where, then writes the file. `done` tells whether it was written: not when the user
    /// cancels, nor when it fails (which is said here), so whoever has the picture can keep it.
    static func save(_ img: CGImage, size: CGSize, done: @escaping (Bool) -> Void = { _ in }) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Fastsnip_\(FileName.stamp()).png"
        panel.allowedContentTypes = [.png, .jpeg]
        panel.directoryURL = lastDir ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.level = .floating
        Work.begin()
        panels.append(panel)
        func finish(_ ok: Bool) { Work.end(); done(ok) }
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { answer in
            panels.removeAll { $0 === panel }
            guard answer == .OK, let url = panel.url else { finish(false); return }
            lastDir = url.deletingLastPathComponent()
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try write(img, size: size, to: url) }
                DispatchQueue.main.async {
                    guard case .failure(let error) = result else { finish(true); return }
                    Log.write("save failed: \(error)")
                    modally {
                        NSApp.activate(ignoringOtherApps: true)
                        NSAlert(error: error).runModal()
                        finish(false)
                    }
                }
            }
        }
    }

    /// PNG, or JPEG where the name says so.
    static func write(_ img: CGImage, size: CGSize, to url: URL) throws {
        try autoreleasepool {
            let rep = NSBitmapImageRep(cgImage: img)
            rep.size = size
            let jpeg = ["jpg", "jpeg"].contains(url.pathExtension.lowercased())
            guard let data = rep.representation(using: jpeg ? .jpeg : .png, properties: jpeg ? [.compressionFactor: 0.92] : [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try data.write(to: url, options: .atomic)
        }
    }

    /// As `save`, for a picture that is nowhere else (a long screenshot): not saved, it asks
    /// whether to throw it away.
    static func saveOrAsk(_ img: CGImage, size: CGSize) {
        save(img, size: size) { ok in
            guard !ok else { return }
            Work.begin()
            modally {
                let a = NSAlert()
                a.messageText = L.t("longUnsaved")
                a.addButton(withTitle: L.t("longSaveAgain"))
                a.addButton(withTitle: L.t("longThrowAway")).hasDestructiveAction = true
                NSApp.activate(ignoringOtherApps: true)
                let again = a.runModal() == .alertFirstButtonReturn
                if again { saveOrAsk(img, size: size) }
                Work.end()
            }
        }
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
