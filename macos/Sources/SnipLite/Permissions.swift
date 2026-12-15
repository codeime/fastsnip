import AppKit
import ScreenCaptureKit

/// The permissions Fastsnip asks for, granted by dragging Fastsnip into the list in System Settings
/// (for Accessibility from macOS 27.3: macOS's own prompt, then switching Fastsnip on in the list).
/// The approach (a floating panel under the System Settings window holding the app to drag) follows
/// PermissionFlow by jaywcjlove (MIT, https://github.com/jaywcjlove/PermissionFlow), rewritten in
/// AppKit so the app builds with the Command Line Tools alone.
enum Permission: CaseIterable {
    case screenRecording, accessibility

    var granted: Bool {
        switch self {
        case .screenRecording: return Self.screenRecordingGranted
        case .accessibility: return AXIsProcessTrusted()
        }
    }

    /// Only Screen Recording is needed to capture; Accessibility is for the F1–F12 shortcuts and the parts of windows.
    var required: Bool { self == .screenRecording || Prefs.shared.topRowKeys }

    var name: String {
        switch self {
        case .screenRecording: return L.t("screenRecording")
        case .accessibility:
            let v = ProcessInfo.processInfo.operatingSystemVersion
            return L.t(Self.accessibilityNameKey(major: v.majorVersion, minor: v.minorVersion))
        }
    }

    /// Whether System Settings takes Fastsnip dragged into the Accessibility list. From macOS 27.3
    /// that list (renamed System & App Protection Override) refuses dropped apps: Fastsnip then asks
    /// macOS to put itself in the list (`promptForAccessibility`) and the user switches it on.
    /// Every page that talks about the Accessibility permission goes by this.
    static func supportsDrag(major: Int, minor: Int) -> Bool { major < 27 || (major == 27 && minor < 3) }

    /// The name of the Accessibility page: Accessibility before macOS 27, Device Control and Data
    /// Access in 27.0–27.2, System & App Protection Override from 27.3. Its address stays the same.
    static func accessibilityNameKey(major: Int, minor: Int) -> String {
        if major < 27 { return "accessibility" }
        return supportsDrag(major: major, minor: minor) ? "deviceControl" : "appProtection"
    }

    /// On this Mac: whether the guide for this permission drags Fastsnip into the list.
    /// Screen Recording keeps its drag; only the Accessibility list changed in 27.3.
    var usesDrag: Bool {
        guard self == .accessibility else { return true }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return Self.supportsDrag(major: v.majorVersion, minor: v.minorVersion)
    }

    /// The footer of the permissions page, and its icon: how the lists are filled on this Mac.
    static func footerKey(drag: Bool) -> String { drag ? "permDrag" : "permPrompt" }

    /// Asks macOS to show its own Accessibility prompt, which also puts Fastsnip in the list.
    ///
    /// Only ever called when the user clicks an "Allow…" button (or "Ask again" on the guide) for
    /// Accessibility, and only on macOS 27.3 or later. Never at start-up, after an install or an
    /// update, from the menu bar, or when Fastsnip notices the permission was taken back: there,
    /// Fastsnip shows its own permissions page and waits for the user.
    static func promptForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let trusted = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        Log.write("accessibility prompt, trusted \(trusted)")
    }

    var purpose: String { L.t(self == .screenRecording ? "whyScreen" : "whyAX") }

    var settingsURL: URL {
        let anchor = self == .screenRecording ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        // the address of System Settings since macOS 13; the older com.apple.preference.security one
        // does not always switch pages when Settings is already open
        return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")!
    }

    /// The system's answer. It can stay false until a restart after the permission is switched on;
    /// the guide notices that moment itself (see `liveScreenGrant`) and Fastsnip then restarts.
    static var screenRecordingGranted: Bool { CGPreflightScreenCaptureAccess() || liveScreenGrant }

    /// Set by the guide when Screen Recording was switched on while Fastsnip runs.
    static var liveScreenGrant = false

    /// How many windows of other apps show their titles. Without Screen Recording only a few
    /// system windows do; switching it on makes the titles of all windows visible at once, so a
    /// jump from the count when the guide opened means it was just allowed. (A plain "any title
    /// visible" test is wrong: some system windows always show theirs.)
    static func visibleWindowTitles() -> Int {
        let me = getpid()
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return 0 }
        return info.filter { w in
            (w[kCGWindowOwnerPID as String] as? Int32) != me
                && (w[kCGWindowLayer as String] as? Int) == 0
                && !((w[kCGWindowName as String] as? String) ?? "").isEmpty
        }.count
    }

    /// The TCC service of this permission, for tccutil.
    var tccService: String { self == .screenRecording ? "ScreenCapture" : "Accessibility" }

    /// Removes Fastsnip's own entry for this permission. After a rebuild with another signature
    /// the old entry stays in the list, switched on, yet no longer applies to this Fastsnip, and
    /// a new one cannot be added beside it; without it the user just drags Fastsnip in again.
    /// Run when the user starts the guide, never at start-up (a permission can read as off for a
    /// moment there, and resetting it would throw a good entry away), and only with Fastsnip's own
    /// id from a real app bundle (a bare `swift run` binary has none, or another one).
    func resetStaleEntry() {
        guard let id = Bundle.main.bundleIdentifier, id == Self.bundleID,
              Bundle.main.bundleURL.pathExtension == "app" else { return }
        resetEntry(for: id)
    }

    /// Fastsnip's app id (build.sh writes it into Info.plist).
    static let bundleID = "io.github.codeime.fastsnip"

    /// Removes this permission's entry for an app id (this one, or the id Fastsnip had before).
    func resetEntry(for id: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", tccService, id]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        Log.write("tccutil reset \(tccService) \(id): \(p.terminationStatus)")
    }

    static var allRequiredGranted: Bool { allCases.allSatisfy { !$0.required || $0.granted } }
}

// MARK: - the permissions window

extension Permission {
    var symbol: String { self == .screenRecording ? "rectangle.dashed.badge.record" : "hand.point.up.left.fill" }
    var tint: NSColor { self == .screenRecording ? .systemBlue : .systemPurple }
}

/// A rounded card whose colors follow light / dark mode.
/// `soft`: a faint tint instead of white, for cards on a white window (Settings).
func card(_ content: NSView, inset: CGFloat = 16, soft: Bool = false) -> NSBox {
    let b = NSBox()
    b.boxType = .custom
    b.cornerRadius = soft ? 10 : 12
    b.borderWidth = 1
    b.borderColor = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor.white.withAlphaComponent(soft ? 0.06 : 0.08) : NSColor.black.withAlphaComponent(soft ? 0.05 : 0.07) }
    b.fillColor = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor.white.withAlphaComponent(soft ? 0.04 : 0.05)
        : (soft ? NSColor.black.withAlphaComponent(0.025) : NSColor.white.withAlphaComponent(0.85)) }
    b.contentViewMargins = NSSize(width: inset, height: inset)
    content.translatesAutoresizingMaskIntoConstraints = false
    b.contentView?.addSubview(content)
    if let cv = b.contentView {
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            content.topAnchor.constraint(equalTo: cv.topAnchor),
            content.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
        ])
    }
    return b
}

/// A quiet capsule beside a name: "Required" on a soft fill, "Optional" as an outline only.
private final class Tag: NSView {
    private let label: NSTextField
    private let filled: Bool

    init(_ text: String, filled: Bool) {
        label = NSTextField(labelWithString: text)
        self.filled = filled
        super.init(frame: .zero)
        wantsLayer = true
        label.font = .systemFont(ofSize: 10.5, weight: .medium)
        label.textColor = filled ? .secondaryLabelColor : .tertiaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 0.5),
            heightAnchor.constraint(equalToConstant: 17),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 8.5
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if filled {
                layer.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.06)).cgColor
                layer.borderWidth = 0
            } else {
                layer.backgroundColor = NSColor.clear.cgColor
                layer.borderWidth = 1
                layer.borderColor = (dark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.13)).cgColor
            }
        }
    }
}

/// A small colored label with rounded ends ("Allowed").
private final class Pill: NSView {
    private let label = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        icon.symbolConfiguration = .init(pointSize: 10, weight: .bold)
        let st = NSStackView(views: [icon, label])
        st.spacing = 3
        st.edgeInsets = NSEdgeInsets(top: 2, left: 7, bottom: 2, right: 8)
        st.translatesAutoresizingMaskIntoConstraints = false
        addSubview(st)
        NSLayoutConstraint.activate([
            st.leadingAnchor.constraint(equalTo: leadingAnchor), st.trailingAnchor.constraint(equalTo: trailingAnchor),
            st.topAnchor.constraint(equalTo: topAnchor), st.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 18),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ text: String, _ color: NSColor, symbol: String? = nil) {
        label.stringValue = text
        label.textColor = color
        icon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        icon.contentTintColor = color
        icon.isHidden = symbol == nil
        layer?.backgroundColor = color.withAlphaComponent(0.14).cgColor
    }
}

/// The permissions page: what Fastsnip needs, why, and a button for each that opens System
/// Settings with the drag panel. Closes by itself once everything needed is allowed.
final class PermissionsWindow: NSWindowController, NSWindowDelegate {
    static var shared: PermissionsWindow?

    private struct Row { let badge: Tag; let status: Pill; let button: NSButton }
    private var rows: [Permission: Row] = [:]
    private var timer: Timer?
    private let footer = NSTextField(wrappingLabelWithString: "")
    private let footerIcon = NSImageView()
    private let doneButton = NSButton(title: "", target: nil, action: nil)
    private let screenAtStart = Permission.screenRecording.granted
    private var finishing = false
    private var countdown = 6                  // seconds until the page closes by itself, once all is allowed
    private var countdownTimer: Timer?
    private let countdownLabel = NSTextField(labelWithString: "")   // "closes in 6s", quiet, beside Done

    static func show() {
        if shared == nil { shared = PermissionsWindow() }
        // opened from the menu: it comes to the desktop in use
        shared?.window?.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        NSApp.activate(ignoringOtherApps: true)
        shared?.window?.center()
        shared?.showWindow(nil)
        shared?.window?.makeKeyAndOrderFront(nil)
        shared?.refresh()
    }

    /// At start-up: only when something needed is missing.
    static func showIfNeeded() {
        if !Permission.allRequiredGranted { show() }
    }

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.title = "Fastsnip " + L.t("permissions")
        // Fastsnip has no Dock icon, so macOS does not switch desktops to bring this page back:
        // the page comes to the desktop the user is on instead (System Settings may be on another)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        super.init(window: w)
        w.delegate = self
        build()
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in self?.refresh() }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        let bg = NSVisualEffectView()
        bg.material = .underWindowBackground
        bg.blendingMode = .behindWindow
        bg.state = .active

        // header: icon, title, one line of why
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 72).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let title = NSTextField(labelWithString: L.t("permTitle2"))
        title.font = .systemFont(ofSize: 22, weight: .bold)
        let sub = NSTextField(wrappingLabelWithString: (Prefs.shared.hotkey(.capture).map { String(format: L.t("permSubtitle"), $0.display) } ?? L.t("permSubtitle0")))
        sub.font = .systemFont(ofSize: 13)
        sub.textColor = .secondaryLabelColor
        sub.alignment = .center
        sub.preferredMaxLayoutWidth = 420
        sub.heightAnchor.constraint(greaterThanOrEqualToConstant: wrappedHeight(sub, width: 420)).isActive = true
        let header = NSStackView(views: [icon, title, sub])
        header.orientation = .vertical
        header.alignment = .centerX
        header.spacing = 6
        header.setCustomSpacing(12, after: icon)

        // one card per permission
        var cards: [NSView] = []
        for (i, p) in Permission.allCases.enumerated() {
            let tile = NSView()
            tile.wantsLayer = true
            tile.layer?.cornerRadius = 10
            tile.layer?.backgroundColor = p.tint.cgColor
            let sym = NSImageView(image: NSImage(systemSymbolName: p.symbol, accessibilityDescription: nil)!)
            sym.symbolConfiguration = .init(pointSize: 19, weight: .semibold)
            sym.contentTintColor = .white
            sym.translatesAutoresizingMaskIntoConstraints = false
            tile.addSubview(sym)
            tile.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                tile.widthAnchor.constraint(equalToConstant: 40), tile.heightAnchor.constraint(equalToConstant: 40),
                sym.centerXAnchor.constraint(equalTo: tile.centerXAnchor), sym.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            ])

            let name = NSTextField(labelWithString: "\(i + 1). " + p.name)
            name.font = .systemFont(ofSize: 14, weight: .semibold)
            let badge = Tag(p.required ? L.t("required") : L.t("optional"), filled: p.required)
            let line = NSStackView(views: [name, badge])
            line.spacing = 7
            line.alignment = .centerY
            let why = NSTextField(wrappingLabelWithString: p.purpose)
            why.font = .systemFont(ofSize: 12)
            why.textColor = .secondaryLabelColor
            why.preferredMaxLayoutWidth = 270
            why.heightAnchor.constraint(greaterThanOrEqualToConstant: wrappedHeight(why, width: 270)).isActive = true
            let text = NSStackView(views: [line, why])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 4

            let button = NSButton(title: L.t("openPane"), target: self, action: #selector(open(_:)))
            button.tag = i
            button.bezelStyle = .push
            button.controlSize = .large
            button.bezelColor = .controlAccentColor
            let status = Pill()

            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            let row = NSStackView(views: [tile, text, spacer, status, button])
            row.spacing = 14
            row.alignment = .centerY
            text.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            row.heightAnchor.constraint(greaterThanOrEqualTo: text.heightAnchor).isActive = true   // never squeezed under its text
            cards.append(card(row))
            rows[p] = Row(badge: badge, status: status, button: button)
        }

        // footer: how the drag works, and the button that closes
        footerIcon.contentTintColor = .secondaryLabelColor
        footer.font = .systemFont(ofSize: 11.5)
        footer.textColor = .secondaryLabelColor
        footer.preferredMaxLayoutWidth = 360
        footerHeight = footer.heightAnchor.constraint(greaterThanOrEqualToConstant: 14)
        footerHeight?.isActive = true
        doneButton.target = self
        doneButton.action = #selector(finish)
        doneButton.bezelStyle = .push
        doneButton.controlSize = .large
        let fspacer = NSView()
        fspacer.setContentHuggingPriority(.init(1), for: .horizontal)
        countdownLabel.font = .systemFont(ofSize: 11)
        countdownLabel.textColor = .tertiaryLabelColor
        countdownLabel.isHidden = true
        let foot = NSStackView(views: [footerIcon, footer, fspacer, countdownLabel, doneButton])
        foot.setCustomSpacing(10, after: countdownLabel)
        foot.spacing = 8
        foot.alignment = .centerY

        let stack = NSStackView(views: [header] + cards + [foot])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(26, after: header)
        stack.setCustomSpacing(22, after: cards.last!)
        stack.edgeInsets = NSEdgeInsets(top: 44, left: 32, bottom: 26, right: 32)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for v in cards + [foot] { v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -64).isActive = true }

        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: 560),
        ])
        window?.contentView = bg
    }

    func refresh() {
        let firstMissing = Permission.allCases.first { !$0.granted }
        for (p, r) in rows {
            let ok = p.granted
            r.button.keyEquivalent = p == firstMissing ? "\r" : ""
            r.status.set(L.t("granted"), .systemGreen, symbol: "checkmark")
            r.status.isHidden = !ok
            r.button.isHidden = ok
        }
        // the page stays until everything needed is allowed: no close button, no "later"
        let done = Permission.allRequiredGranted
        doneButton.title = L.t("done")
        doneButton.keyEquivalent = done ? "\r" : ""
        doneButton.bezelColor = .controlAccentColor
        doneButton.isHidden = !done
        window?.standardWindowButton(.closeButton)?.isEnabled = done
        if done {
            footerIcon.image = NSImage(systemSymbolName: "checkmark.seal.fill", accessibilityDescription: nil)
            footerIcon.contentTintColor = .systemGreen
            footer.stringValue = screenAtStart ? L.t("permDone") : L.t("permRestart")
            if !finishing {
                // the button counts down ("Done 6s"), then the page closes; a click closes it now
                finishing = true
                timer?.invalidate(); timer = nil
                countdownLabel.stringValue = String(format: L.t("autoCloseIn"), countdown)
                countdownLabel.isHidden = false
                countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
                    guard let self else { t.invalidate(); return }
                    self.countdown -= 1
                    if self.countdown <= 0 { t.invalidate(); self.finish(); return }
                    self.countdownLabel.stringValue = String(format: L.t("autoCloseIn"), self.countdown)
                }
            }
        } else {
            // the way of the next permission to allow: on macOS 27.3 Screen Recording is still
            // dragged in, Accessibility is switched on in the list
            let drag = firstMissing?.usesDrag ?? true
            footerIcon.image = NSImage(systemSymbolName: drag ? "hand.draw" : "switch.2", accessibilityDescription: nil)
            footerIcon.contentTintColor = .secondaryLabelColor
            footer.stringValue = L.t(Permission.footerKey(drag: drag))
        }
        fitToContent()
    }

    /// The window as tall as what it shows (the footer is two lines before, one after), its top
    /// edge staying where it is.
    private var footerHeight: NSLayoutConstraint?

    private func fitToContent() {
        footerHeight?.constant = wrappedHeight(footer, width: 360)    // its text changes with the state
        guard let w = window, let cv = w.contentView else { return }
        cv.layoutSubtreeIfNeeded()
        let height = ceil(cv.fittingSize.height)
        let current = w.contentRect(forFrameRect: w.frame).height
        guard height > 0, abs(height - current) >= 1 else { return }
        var f = w.frame
        let target = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: w.contentRect(forFrameRect: f).width, height: height))
        f.origin.y += f.height - target.height
        f.size.height = target.height
        w.setFrame(f, display: true, animate: w.isVisible)
    }

    @objc private func open(_ b: NSButton) {
        let p = Permission.allCases[b.tag]
        // the panel flies out of this button to its place beside System Settings
        let from = b.window.map { $0.convertPoint(toScreen: b.convert(CGPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil)) }
        // while System Settings is out (perhaps on another desktop) this page stays on its own desktop,
        // so coming back to it brings the user back there
        window?.collectionBehavior = [.fullScreenAuxiliary]
        PermissionGuide.start(p, from: from) { [weak self] in
            // System Settings has just closed: back to this page, on its desktop, for the next permission
            self?.refresh()
            NSApp.activate(ignoringOtherApps: true)
            self?.window?.makeKeyAndOrderFront(nil)
        }
    }

    /// Done (restarting when Screen Recording is new, which ScreenCaptureKit needs) or later.
    @objc private func finish() {
        countdownTimer?.invalidate(); countdownTimer = nil
        if Permission.allRequiredGranted && !screenAtStart && Permission.screenRecording.granted {
            AppDelegate.relaunch()
        } else {
            close()
        }
    }

    /// ⌘W, Esc and the close button do nothing until everything needed is allowed.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if Permission.allRequiredGranted { finish(); return false }
        NSSound.beep()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate(); timer = nil
        countdownTimer?.invalidate(); countdownTimer = nil
        PermissionGuide.stop(closeSettings: false)
        PermissionsWindow.shared = nil
    }
}

// MARK: - the panel beside System Settings

/// Opens a privacy page of System Settings and keeps a small panel under its window: Fastsnip's
/// icon to drag into the list, or (Accessibility from macOS 27.3) the steps to switch it on. When
/// the permission is granted, the panel and System Settings close and Fastsnip comes back to the
/// front; while System Settings is on another desktop, the panel hides.
final class PermissionGuide {
    private static var current: PermissionGuide?

    private let permission: Permission
    private let onGranted: () -> Void
    private let panel: NSPanel
    private var timer: Timer?
    private var sawSettings = false
    private let started = Date()
    /// System Settings' window as last seen, since when it has stayed there, and when it was last seen.
    private var settingsFrame: CGRect?
    private var settledSince = Date()
    private var lastSeen = Date()
    /// Where the panel is going (it may still be gliding there).
    private var target: CGRect?
    /// Where it sets out from, and whether it has made that first trip.
    private let origin: CGPoint?
    private var arrived = false
    private let view: DragPanelView
    /// The width of System Settings' sidebar, read off its window once (nil: unknown).
    private var sidebarWidth: CGFloat?
    private var measuring = false
    private var measured = false
    private let titlesAtStart = Permission.visibleWindowTitles()

    /// `from`: where the panel sets out (the button that was clicked, in screen coordinates);
    /// without it, the middle of the screen.
    /// Called only from the user's click on "Allow…". On macOS 27.3+ for Accessibility, where the
    /// list takes no dragged app, macOS's own prompt comes first (it puts Fastsnip in the list),
    /// then System Settings opens at the page.
    static func start(_ p: Permission, from: CGPoint? = nil, onGranted: @escaping () -> Void) {
        stop(closeSettings: false)
        if !p.granted {
            p.resetStaleEntry()
            if !p.usesDrag { Permission.promptForAccessibility() }
        }
        let g = PermissionGuide(p, from: from, onGranted: onGranted)
        current = g
        // an open System Settings does not always follow the link to another page: quit it first
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
        running.forEach { $0.terminate() }
        func openWhenClosed(_ tries: Int) {
            guard current === g else { return }
            if tries > 0 && running.contains(where: { !$0.isTerminated }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { openWhenClosed(tries - 1) }
                return
            }
            NSWorkspace.shared.open(p.settingsURL)
            g.timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in g.tick() }
        }
        openWhenClosed(20)
    }

    static func stop(closeSettings: Bool) {
        guard let g = current else { return }
        current = nil
        g.timer?.invalidate()
        g.panel.orderOut(nil)
        if closeSettings {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").forEach { $0.terminate() }
        }
    }

    private init(_ p: Permission, from: CGPoint?, onGranted: @escaping () -> Void) {
        permission = p
        origin = from
        view = DragPanelView(permission: p)
        self.onGranted = onGranted
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: PermissionGuide.size.width, height: PermissionGuide.size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // the panel's view in a clear holder, so it can grow on its way in
        let holder = NSView(frame: NSRect(origin: .zero, size: PermissionGuide.size))
        holder.wantsLayer = true
        view.frame = holder.bounds
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        holder.addSubview(view)
        panel.contentView = holder
    }

    private func tick() {
        if permission == .screenRecording && !Permission.liveScreenGrant
            && Permission.visibleWindowTitles() >= titlesAtStart + 2 {
            Permission.liveScreenGrant = true
        }
        if permission.granted {
            Log.write("granted \(permission)")
            PermissionGuide.stop(closeSettings: true)
            onGranted()
            return
        }
        // System Settings open on another desktop: its window is there but not on screen. The guide
        // waits (hidden) and shows on that desktop once it is on screen (the panel joins every desktop).
        if let away = settingsWindowAway(), away {
            lastSeen = Date(); settledSince = Date(); hide(); return
        }
        guard let (f, title) = settingsWindow() else {
            settingsFrame = nil
            let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").isEmpty
            if sawSettings {
                // its window can drop out of the list for a moment (a page loading): step aside, and
                // stop only when System Settings has quit or its window stays away
                if !running || Date().timeIntervalSince(lastSeen) > 2 { PermissionGuide.stop(closeSettings: false); return }
                if Date().timeIntervalSince(lastSeen) > 0.3 { hide() }
            } else if Date().timeIntervalSince(started) > 8 {
                PermissionGuide.stop(closeSettings: false)      // it never opened
            }
            return
        }
        lastSeen = Date()
        // on another page of System Settings the guide steps aside, and comes back with the page
        // (titles can be read once Screen Recording is allowed; before that, every page counts)
        if let title, let page = pageTitle, title != page { hide(); return }
        if f != settingsFrame { settingsFrame = f; settledSince = Date() }
        // the panel comes after System Settings: once its window has finished opening and stays put
        if !panel.isVisible && Date().timeIntervalSince(settledSince) < 0.35 { return }
        if !measured { measureSidebar(f); return }          // before the panel can cover it
        sawSettings = true
        if pageTitle == nil, let title { pageTitle = title }   // the page that was opened
        place(below: f)
    }

    /// The title of the System Settings page the guide is for (nil: not known).
    private var pageTitle: String?

    private var hiding = false

    /// Fades out once (it is asked every tick while System Settings is away), then leaves the screen.
    private func hide() {
        guard panel.isVisible, !hiding, panel.alphaValue > 0 else { return }
        hiding = true
        target = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in
            guard let self else { return }
            self.hiding = false
            if self.panel.alphaValue == 0 { self.panel.orderOut(nil) }   // unless it came back meanwhile
        })
    }

    static let size = CGSize(width: 420, height: 176)

    /// Under the content side of the System Settings window; with no room there, beside it (right,
    /// then left) level with the bottom of its list; only then over its bottom edge.
    private func place(below f: CGRect) {
        let sidebar = sidebarWidth ?? min(232, f.width * 0.35)
        let size = PermissionGuide.size
        let vis = (NSScreen.screens.first { $0.frame.intersects(f) } ?? NSScreen.main)?.visibleFrame ?? f
        let gap: CGFloat = 10
        let candidates = [
            CGRect(x: f.minX + sidebar + (f.width - sidebar - size.width) / 2, y: f.minY - size.height - gap,
                   width: size.width, height: size.height),
            CGRect(x: f.maxX + gap, y: f.minY + 40, width: size.width, height: size.height),
            // on the left, its right edge on the edge of the content: it lies over the sidebar, not the list
            CGRect(x: f.minX + sidebar - size.width, y: f.minY + 40, width: size.width, height: size.height),
        ]
        let i = candidates.firstIndex { vis.contains($0) }
        var r = i.map { candidates[$0] }
            ?? CGRect(x: f.minX + sidebar + (f.width - sidebar - size.width) / 2, y: f.minY + 18,
                      width: size.width, height: size.height)
        // the arrow points at the list: up from below, left from the right side, right from the left.
        // With no room around the window, the panel lies over the bottom of its content: the list is
        // still above it (kept on screen, it moves up but stays inside the content), so "up" holds.
        let direction: DragPanelView.Direction = i == 1 ? .left : (i == 2 ? .right : .up)
        view.direction = direction
        r.origin.x = min(max(vis.minX + 8, r.minX), vis.maxX - r.width - 8)
        r.origin.y = min(max(vis.minY + 4, r.minY), vis.maxY - r.height - 4)
        if !arrived {
            arrived = true
            flyIn(to: r, vis: vis)
        } else if !panel.isVisible || panel.alphaValue == 0 {
            // back again: it fades in while gliding a little toward System Settings
            var from = r
            switch direction {
            case .up: from.origin.y -= 14
            case .left: from.origin.x += 14
            case .right: from.origin.x -= 14
            }
            panel.setFrame(from, display: false)
            panel.alphaValue = 0
            panel.invalidateShadow()
            panel.orderFrontRegardless()
            target = r
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.32
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)   // eases out, softly
                panel.animator().alphaValue = 1
                panel.animator().setFrame(r, display: true)
            }
        } else if r != target {
            target = r
            panel.setFrame(r, display: true)                      // following System Settings as it moves
        }
    }

    /// Reads the sidebar's width off one picture of System Settings' window: the thin line between
    /// the sidebar and the content, a column a little darker than its neighbors all the way down.
    /// Needs Screen Recording and macOS 15.2 (the area capture); without them, a usual width is used.
    private func measureSidebar(_ f: CGRect) {
        guard !measuring else { return }
        guard #available(macOS 15.2, *), Permission.screenRecording.granted else { measured = true; return }
        measuring = true
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let area = CGRect(x: f.minX, y: primaryH - f.maxY, width: f.width, height: f.height)
        Task { @MainActor [weak self] in
            let img = await SCK.image(in: area)
            guard let self else { return }
            if let img, let x = PermissionGuide.sidebarEdge(img) { self.sidebarWidth = x / (CGFloat(img.width) / area.width) }
            Log.write("System Settings sidebar \(self.sidebarWidth.map { String(format: "%.1f pt", $0) } ?? "unknown")")
            self.measuring = false
            self.measured = true
        }
    }

    /// The x (pixels) of the sidebar's dividing line: between 15% and 50% of the width, the column
    /// darker than the ones 3 pixels to each side in most rows of the lower half.
    static func sidebarEdge(_ img: CGImage) -> CGFloat? {
        let w = img.width, h = img.height
        guard w > 100, h > 100, let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        func lum(_ x: Int, _ y: Int) -> Int { let p = px + (y * w + x) * 4; return Int(p[0]) + Int(p[1]) + Int(p[2]) }
        // the first row in memory is the top: the lower half, under the search field
        let rows = Array(stride(from: h * 55 / 100, to: h * 95 / 100, by: 3))
        var best = 0, bestCount = 0
        for x in max(3, w * 15 / 100)..<min(w - 3, w / 2) {
            var n = 0
            for y in rows where lum(x, y) + 6 < lum(x - 3, y) && lum(x, y) + 6 < lum(x + 3, y) { n += 1 }
            if n > bestCount { bestCount = n; best = x }
        }
        // a line, not text or icons: it must run through most of those rows
        return bestCount >= rows.count * 6 / 10 ? CGFloat(best) + 0.5 : nil
    }

    /// The first appearance: from the button (or the middle of the screen) the panel travels to its
    /// place, growing from small and fading in, on one soft ease-out.
    private func flyIn(to r: CGRect, vis: CGRect) {
        let start = origin ?? CGPoint(x: vis.midX, y: vis.midY)
        let from = CGRect(x: start.x - r.width / 2, y: start.y - r.height / 2, width: r.width, height: r.height)
        let curve = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        let duration = 0.6
        panel.hasShadow = false                       // a shadow would keep the full size while the content grows
        panel.setFrame(from, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        target = r
        if let layer = view.layer {
            // grow about the middle, wherever the layer's own anchor point is
            let c = CGPoint(x: (0.5 - layer.anchorPoint.x) * layer.bounds.width,
                            y: (0.5 - layer.anchorPoint.y) * layer.bounds.height)
            var small = CATransform3DMakeTranslation(c.x, c.y, 0)
            small = CATransform3DScale(small, 0.4, 0.4, 1)
            small = CATransform3DTranslate(small, -c.x, -c.y, 0)
            let grow = CABasicAnimation(keyPath: "transform")
            grow.fromValue = small
            grow.toValue = CATransform3DIdentity
            grow.duration = duration
            grow.timingFunction = curve
            layer.add(grow, forKey: "grow")
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = curve
            panel.animator().alphaValue = 1
            panel.animator().setFrame(r, display: true)
        }, completionHandler: { [panel] in
            panel.hasShadow = true
            panel.invalidateShadow()
        })
    }

    /// The main window of System Settings in Cocoa screen coordinates.
    /// Its main window in Cocoa screen coordinates, and its title (the page shown), when that can
    /// be read.
    /// Whether System Settings has a main window only on another desktop (nil: no window at all).
    private func settingsWindowAway() -> Bool? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first,
              let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let mains = all.filter { w in
            guard (w[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.width > 200, r.height > 200 else { return false }
            return true
        }
        if mains.isEmpty { return nil }
        return !mains.contains { ($0[kCGWindowIsOnscreen as String] as? Bool) == true }
    }

    private func settingsWindow() -> (CGRect, String?)? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let wins = info.compactMap { w -> (CGRect, String?)? in
            guard (w[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.width > 200, r.height > 200 else { return nil }
            let title = (w[kCGWindowName as String] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return (CGRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height), title)
        }
        return wins.max { $0.0.width * $0.0.height < $1.0.width * $1.0.height }
    }
}

/// The panel beside System Settings: a title, three numbered steps, and Fastsnip as a row like the
/// ones in the list, glowing. Where the list takes a dragged app, a hand keeps dragging the row
/// toward it; where it does not (Accessibility from macOS 27.3), the row holds Fastsnip's name and a
/// button that asks macOS for its prompt again, and the steps say to find Fastsnip and switch it on.
private final class DragPanelView: NSVisualEffectView {
    enum Direction { case up, left, right }
    private let drag: Bool
    private let step2 = NSTextField(labelWithString: "")
    private let arrow = NSImageView()
    private let hand = NSImageView()
    private let row: NSView
    var direction: Direction = .up { didSet { if direction != oldValue { applyDirection() } } }

    private func label(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    /// A numbered step: an accent circle with the number, then the text.
    private func step(_ n: Int, _ text: NSTextField) -> NSView {
        let dot = NSTextField(labelWithString: "\(n)")
        dot.font = .systemFont(ofSize: 10, weight: .bold)
        dot.textColor = .white
        dot.alignment = .center
        let circle = NSView()
        circle.wantsLayer = true
        circle.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        circle.layer?.cornerRadius = 8
        dot.translatesAutoresizingMaskIntoConstraints = false
        circle.addSubview(dot)
        circle.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            circle.widthAnchor.constraint(equalToConstant: 16), circle.heightAnchor.constraint(equalToConstant: 16),
            dot.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
            dot.centerYAnchor.constraint(equalTo: circle.centerYAnchor, constant: 0.5),
        ])
        text.font = .systemFont(ofSize: 11.5, weight: .medium)
        text.textColor = .secondaryLabelColor
        // as wide as its words: a label that may stretch takes all the spare room in the row
        text.setContentHuggingPriority(.required, for: .horizontal)
        let st = NSStackView(views: [circle, text])
        st.spacing = 5
        st.alignment = .centerY
        st.setHuggingPriority(.required, for: .horizontal)
        return st
    }

    private func chevron() -> NSImageView {
        let v = NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)!)
        v.symbolConfiguration = .init(pointSize: 9, weight: .semibold)
        v.contentTintColor = .tertiaryLabelColor
        return v
    }

    private func applyDirection() {
        let (symbol, key): (String, String) = {
            switch direction {
            case .up: return ("arrow.up", "stepUp")
            case .left: return ("arrow.left", "stepLeft")
            case .right: return ("arrow.right", "stepRight")
            }
        }()
        arrow.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        guard drag else { return }
        step2.stringValue = L.t(key)
        animateHand()
    }

    /// The hand presses on the row and slides toward the list, fading out, again and again.
    private func animateHand() {
        guard let layer = hand.layer else { return }
        layer.removeAllAnimations()
        let dist: CGFloat = 34
        let (key, to): (String, CGFloat) = {
            switch direction {
            case .up: return ("transform.translation.y", dist)      // the panel is not flipped: up is +y
            case .left: return ("transform.translation.x", -dist)
            case .right: return ("transform.translation.x", dist)
            }
        }()
        let move = CAKeyframeAnimation(keyPath: key)
        move.values = [0, 0, to, to]
        move.keyTimes = [0, 0.25, 0.8, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.15, 0.7, 0.95]
        let press = CAKeyframeAnimation(keyPath: "transform.scale")
        press.values = [1.15, 0.9, 0.9, 0.9]
        press.keyTimes = [0, 0.25, 0.8, 1]
        let g = CAAnimationGroup()
        g.animations = [move, fade, press]
        g.duration = 1.8
        g.repeatCount = .infinity
        g.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(g, forKey: "drag")
    }

    init(permission p: Permission) {
        drag = p.usesDrag
        row = drag ? AppDragRow() : AppPromptRow()
        let size = PermissionGuide.size
        super.init(frame: NSRect(origin: .zero, size: size))
        material = .popover
        blendingMode = .behindWindow
        state = .active
        // a rounded mask: behind-window blur ignores the layer's corner radius, and the window
        // shadow follows the mask, so both corners and shadow come out round
        let r: CGFloat = 18
        let mask = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        mask.resizingMode = .stretch
        maskImage = mask

        // title: an accent badge with a hand, and what to do
        let badge = NSView()
        badge.wantsLayer = true
        badge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        badge.layer?.cornerRadius = 8
        let badgeIcon = NSImageView(image: NSImage(systemSymbolName: drag ? "hand.draw.fill" : "switch.2", accessibilityDescription: nil)!)
        badgeIcon.symbolConfiguration = .init(pointSize: 14, weight: .semibold)
        badgeIcon.contentTintColor = .white
        badgeIcon.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(badgeIcon)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 28), badge.heightAnchor.constraint(equalToConstant: 28),
            badgeIcon.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            badgeIcon.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
        ])
        let title = label(L.t(drag ? "dragBig" : "promptBig"), size: 14, weight: .semibold)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        arrow.symbolConfiguration = .init(pointSize: 13, weight: .bold)
        arrow.contentTintColor = .controlAccentColor
        let head = NSStackView(views: [badge, title, arrow])
        head.spacing = 9
        head.alignment = .centerY

        // the steps
        if !drag { step2.stringValue = L.t("promptStep2") }
        let steps = NSStackView(views: [step(1, label(L.t(drag ? "step1" : "promptStep1"), size: 11.5)), chevron(),
                                        step(2, step2), chevron(),
                                        step(3, label(L.t(drag ? "step3" : "promptStep3"), size: 11.5))])
        steps.spacing = 7
        steps.alignment = .centerY
        steps.setHuggingPriority(.required, for: .horizontal)
        for v in steps.arrangedSubviews { v.setContentHuggingPriority(.required, for: .horizontal) }

        // the row to drag, glowing
        row.wantsLayer = true
        row.layer?.shadowColor = NSColor.controlAccentColor.cgColor
        row.layer?.shadowOffset = .zero
        row.layer?.shadowRadius = 9
        row.layer?.shadowOpacity = 0

        let stack = NSStackView(views: [head, steps, row])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(14, after: steps)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            row.widthAnchor.constraint(equalTo: stack.widthAnchor),
            row.heightAnchor.constraint(equalToConstant: 50),
            head.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor, constant: -22),
        ])

        // the hand that shows the drag, over the row's icon
        hand.image = NSImage(systemSymbolName: "hand.point.up.left.fill", accessibilityDescription: nil)
        hand.symbolConfiguration = .init(pointSize: 26, weight: .regular)
        hand.contentTintColor = .controlAccentColor
        hand.wantsLayer = true
        hand.shadow = NSShadow()
        hand.layer?.shadowOpacity = 0.35
        hand.layer?.shadowRadius = 2
        hand.layer?.shadowOffset = CGSize(width: 0, height: -1)
        hand.translatesAutoresizingMaskIntoConstraints = false
        hand.isHidden = !drag
        addSubview(hand)
        NSLayoutConstraint.activate([
            hand.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 118),
            hand.topAnchor.constraint(equalTo: row.centerYAnchor, constant: -4),
        ])

        let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: L.t("close.pin"))!,
                             target: PermissionGuideCloser.shared, action: #selector(PermissionGuideCloser.close))
        close.isBordered = false
        close.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
        close.contentTintColor = .tertiaryLabelColor
        close.translatesAutoresizingMaskIntoConstraints = false
        addSubview(close)
        NSLayoutConstraint.activate([
            close.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
        ])

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyDirection()
            let glow = CABasicAnimation(keyPath: "shadowOpacity")
            glow.fromValue = 0.15; glow.toValue = 0.9
            glow.duration = 0.9; glow.autoreverses = true; glow.repeatCount = .infinity
            self.row.layer?.add(glow, forKey: "glow")
        }
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Fastsnip as a list row (icon, name, handle), dragged as the .app file into System Settings.
final class AppDragRow: NSView, NSDraggingSource {
    private let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    private var hover = false { didSet { needsDisplay = true } }
    private var dragging = false { didSet { needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = Bundle.main.bundlePath
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: dragging ? .closedHand : .openHand) }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9)
        (isDark ? NSColor.white.withAlphaComponent(hover ? 0.12 : 0.08)
                : NSColor.white.withAlphaComponent(hover ? 1 : 0.92)).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(hover ? 1 : 0.75).setStroke()
        path.lineWidth = 1.5
        path.stroke()

        icon.draw(in: NSRect(x: 10, y: (bounds.height - 28) / 2, width: 28, height: 28))
        let name = NSAttributedString(string: "Fastsnip", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor])
        let nh = name.size().height
        name.draw(at: NSPoint(x: 46, y: (bounds.height - nh) / 2))

        if let grip = NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium)) {
            let tinted = NSImage(size: grip.size, flipped: false) { rect in
                grip.draw(in: rect); NSColor.tertiaryLabelColor.set(); rect.fill(using: .sourceIn); return true
            }
            tinted.draw(in: NSRect(x: bounds.width - grip.size.width - 12, y: (bounds.height - grip.size.height) / 2,
                                   width: grip.size.width, height: grip.size.height))
        }
    }

    override func mouseDragged(with e: NSEvent) {
        guard !dragging else { return }
        // the drag image is the row itself
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            image.addRepresentation(rep)
        }
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        dragging = true
        beginDraggingSession(with: [item], event: e, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        window?.invalidateCursorRects(for: self)
    }
}

/// Fastsnip as a list row (icon, name) with a button that asks macOS for its Accessibility prompt
/// again, for the lists that take no dragged app (macOS 27.3 and later).
final class AppPromptRow: NSView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let name = NSTextField(labelWithString: "Fastsnip")
        name.font = .systemFont(ofSize: 13, weight: .medium)
        let again = NSButton(title: L.t("promptAgain"), target: self, action: #selector(askAgain))
        again.bezelStyle = .push
        again.controlSize = .small
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let st = NSStackView(views: [icon, name, spacer, again])
        st.spacing = 8
        st.alignment = .centerY
        st.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        st.translatesAutoresizingMaskIntoConstraints = false
        addSubview(st)
        NSLayoutConstraint.activate([
            st.leadingAnchor.constraint(equalTo: leadingAnchor), st.trailingAnchor.constraint(equalTo: trailingAnchor),
            st.topAnchor.constraint(equalTo: topAnchor), st.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The user's click: the one other time Fastsnip asks for macOS's prompt. macOS shows it only
    /// for an app not in the list yet, and the first prompt has put Fastsnip there: its entry is
    /// removed first (the guide is up only while the permission is not granted).
    @objc private func askAgain() {
        guard !Permission.accessibility.granted else { return }
        Permission.accessibility.resetStaleEntry()
        Permission.promptForAccessibility()
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.white.withAlphaComponent(0.92)).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.75).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

private final class PermissionGuideCloser: NSObject {
    static let shared = PermissionGuideCloser()
    @objc func close() { PermissionGuide.stop(closeSettings: false) }
}

/// How tall a wrapping label is at a width: a window's fitting size counts it as one line, so the
/// layout is told.
func wrappedHeight(_ l: NSTextField, width: CGFloat) -> CGFloat {
    ceil(l.attributedStringValue.boundingRect(with: NSSize(width: width - 4, height: 2000),
                                              options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
}
