import AppKit
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    fileprivate(set) var status: NSStatusItem!
    private var observers: [NSObjectProtocol] = []
    private var distObservers: [NSObjectProtocol] = []
    private let launchedAt = ProcessInfo.processInfo.systemUptime
    private var relaunching = false

    func applicationDidFinishLaunching(_ n: Notification) {
        Rename.takeOver()
        Prefs.shared.applyTheme()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = status.button {
            b.image = MenuBarIcon.image()
            b.toolTip = "Fastsnip"
        }
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        Log.write("start \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "") screen recording \(Capture.hasPermission) accessibility \(AXIsProcessTrusted())")
        // Nothing is reset or asked for here: a stale entry (left by an earlier build with another
        // signature) is removed when the user clicks "Allow…" (PermissionGuide.start), and macOS's
        // Accessibility prompt is never shown at start-up, after an install or an update, from the
        // menu bar, or when a permission is found taken back; only on that click, on macOS 27.3+.
        HotKeyCenter.shared.handler = { a in AppDelegate.run(a) }
        HotKeyCenter.shared.registerAll()
        TopRowKeys.shared.update(prompt: false)

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in Capture.invalidate(); Capture.prewarm() })
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                Capture.invalidate()
                Capture.prewarm()
                TopRowKeys.shared.update(prompt: false)
            })
        }
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMemoryWhileLocked() }
        })
        distObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMemoryWhileLocked() }
        })
        Capture.prewarm()
        Updater.shared.startAutomaticChecks()
        SettingsHelper.registerMainObservers()

        if CommandLine.arguments.contains("--capture") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { CaptureSession.start() }
        } else {
            PermissionsWindow.showIfNeeded()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SettingsHelper.terminateChild()
    }

    private static var last: (HotAction, TimeInterval)?

    static func run(_ a: HotAction) {
        // the event tap and the Carbon hotkey can both see one press: act once
        let now = ProcessInfo.processInfo.systemUptime
        if let (la, t) = last, la == a, now - t < 0.35 { return }
        last = (a, now)
        Log.write("run \(a.rawValue)")
        if !HotAction.active.contains(a) { return }   // switched off (text recognition, quick capture)
        switch a {
        case .capture: CaptureSession.start(.normal)
        case .longCapture: CaptureSession.start(.long)
        case .quickCapture: QuickCapture.run()
        case .ocr: CaptureSession.start(.ocr)
        case .ocrCopy: CaptureSession.start(.ocrCopy)
        case .pinClipboard: PinWindow.pinClipboard()
        case .togglePins: PinWindow.toggleAll()
        }
    }

    /// The menu is rebuilt each time it opens, so shortcut changes show at once.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if case .available(let v) = Updater.shared.state {
            // a newer version was found: what is in it, and installing it
            let u = ClosureMenuItem(title: String(format: L.t("updMenu"), v), key: "") { UpdateWindow.show(activate: true) }
            u.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            menu.addItem(u)
            menu.addItem(.separator())
        }
        // the shortcuts in the system's own column, as key equivalents. They act only while the
        // menu is open, where the global shortcut may act too: a key press then does not clear
        // the guard against acting twice (a click does, so a click right after a shortcut works)
        for a in HotAction.active {
            let i = ClosureMenuItem(title: a.title, key: "") {
                if NSApp.currentEvent?.type != .keyDown { AppDelegate.last = nil }
                AppDelegate.run(a)
            }
            if let k = Prefs.shared.hotkey(a) {
                if let e = k.menuEquivalent {
                    i.keyEquivalent = e.key
                    i.keyEquivalentModifierMask = e.mods
                } else {
                    i.title = a.title + "  " + k.display
                }
            }
            menu.addItem(i)
            if a == .togglePins { menu.addItem(.separator()) }
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: L.t("settings"), key: ",") { SettingsWindow.show() })
        // only while something Fastsnip needs is not allowed: marked, with what is missing
        // (Settings › Permissions shows them all the time)
        if !Permission.allRequiredGranted {
            let perm = ClosureMenuItem(title: L.t("permissions") + "…", key: "") { PermissionsWindow.show() }
            perm.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [.systemOrange]))
            let missing = Permission.allCases.filter { $0.required && !$0.granted }.map(\.name)
            if #available(macOS 14.4, *) {
                perm.subtitle = String(format: L.t("permMissing"), missing.joined(separator: L.t("listSep")))
            } else {
                perm.toolTip = String(format: L.t("permMissing"), missing.joined(separator: L.t("listSep")))
            }
            menu.addItem(perm)
        }
        menu.addItem(ClosureMenuItem(title: L.t("about"), key: "") { SettingsWindow.show(tab: SettingsWindow.aboutTab) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: L.t("quit"), key: "q") { NSApp.terminate(nil) })
    }

    static func askForPermission() { PermissionsWindow.show() }

    /// Closes the menu bar menu if it is open (its tracking would keep the mouse).
    static func closeMenu() {
        (NSApp.delegate as? AppDelegate)?.status?.menu?.cancelTrackingWithoutAnimation()
    }

    /// A quick capture was saved: the menu bar icon focuses and flashes,
    /// frame by frame (MenuBarIcon.snapFrame), then rests again.
    private static var snapTimer: Timer?
    static func snip() {
        guard let b = (NSApp.delegate as? AppDelegate)?.status.button else { return }
        snapTimer?.invalidate()
        var i = 0
        snapTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { t in
            if i >= MenuBarIcon.snapFrameCount {
                t.invalidate(); snapTimer = nil
                b.image = MenuBarIcon.image()
                return
            }
            b.image = MenuBarIcon.snapFrame(i)
            i += 1
        }
    }

    /// Current process physical memory footprint in bytes (the same metric Activity Monitor shows).
    static func physFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }

    static let idleRefreshThresholdBytes: UInt64 = 30 * 1024 * 1024

    @MainActor
    static func canRefreshMemory(footprintBytes: UInt64, uptime: TimeInterval) -> Bool {
        guard uptime >= 60,
              footprintBytes > idleRefreshThresholdBytes,
              CaptureSession.current == nil,
              !ScrollCapture.isActive,
              PinWindow.count == 0,
              OCRPanel.count == 0,
              Work.count == 0,
              SettingsWindow.shared == nil,
              !SettingsHelper.isOpen,
              PermissionsWindow.shared == nil,
              UpdateWindow.shared == nil,
              Updater.shared.isIdleForRefresh else { return false }
        return true
    }

    /// Silently relaunches with a fresh PID via LaunchServices (`open -g`) only while the display is
    /// asleep/locked and completely idle, clearing accumulated AppKit/TextInput frameworks and malloc
    /// fragmentation with zero visible menu-bar flicker, zero F1 latency penalty, and a fresh MenuBarAgent
    /// registration so the status bar icon always reappears cleanly.
    @MainActor
    private func refreshMemoryWhileLocked() {
        guard !relaunching, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let fp = Self.physFootprintBytes()
        let uptime = ProcessInfo.processInfo.systemUptime - launchedAt
        guard Self.canRefreshMemory(footprintBytes: fp, uptime: uptime) else { return }
        relaunching = true
        Log.write(String(format: "sleep/lock refresh: footprint %.1f MB -> relaunch", Double(fp) / (1024 * 1024)))
        Log.flush()
        Self.relaunch(background: true)
        relaunching = false                    // still here: it could not, the next time it may
    }

    /// Starts a new Fastsnip and quits this one (a new Screen Recording permission needs it). The
    /// new one opens once this one is gone: earlier, `open` would only bring this one forward.
    static func relaunch(background: Bool = false) {
        let flag = background ? "-g " : ""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null && [ \"$n\" -lt 150 ]; do sleep 0.2; n=$((n+1)); done; /usr/bin/open \(flag)\"$0\"",
                       Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)]
        // nothing to open the new one: this one stays
        do { try p.run() } catch { Log.write("relaunch failed: \(error)"); return }
        NSApp.terminate(nil)
    }
}
