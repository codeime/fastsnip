import AppKit
import ServiceManagement

/// The settings, kept in UserDefaults (~/Library/Preferences/<bundle id>.plist).
final class Prefs {
    static let shared = Prefs()
    private let d = UserDefaults.standard

    private init() {
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: d, queue: nil) { [weak self] _ in
            self?.invalidateCaches()
        }
    }

    func invalidateCaches() {
        lineStyles.removeAll()
        hotkeys.removeAll()
    }

    var language: String {
        get { d.string(forKey: "language") ?? "system" }
        set { d.set(newValue, forKey: "language") }
    }
    var pinOnTop: Bool {
        get { d.object(forKey: "pinOnTop") as? Bool ?? true }
        set { d.set(newValue, forKey: "pinOnTop") }
    }
    /// The F1–F12 shortcuts on Mac keyboards (an event tap; needs the Accessibility permission).
    var topRowKeys: Bool { true }   // always: F1 should just work, as on Windows
    /// Text recognition: its buttons, menu items and F4 / ⇧F4. Off until turned on.
    var ocrEnabled: Bool {
        get { d.object(forKey: "ocrEnabled") as? Bool ?? false }
        set { d.set(newValue, forKey: "ocrEnabled") }
    }
    /// The scrolling capture's button on the capture toolbar. Without it, ⌘L, the menu and the
    /// shortcut still start one.
    var longButton: Bool {
        get { d.object(forKey: "longButton") as? Bool ?? true }
        set { d.set(newValue, forKey: "longButton") }
    }
    /// The color all tools shared before 1.0.16 (before 1.0.14, a place in the palette): each
    /// tool's color until it has one of its own.
    var color: NSColor {
        get {
            if let h = d.string(forKey: "color"), let v = UInt32(h, radix: 16) { return Palette.color(v) }
            let i = d.object(forKey: "colorIndex") as? Int ?? 0
            return Palette.color(Palette.legacyHex[min(max(i, 0), Palette.legacyHex.count - 1)])
        }
        set { d.set(String(newValue.hexString.dropFirst()), forKey: "color") }
    }
    /// Each tool's color (opaque; its opacity is apart), remembered between captures: one of the
    /// palette's or any other picked.
    func color(for t: Tool) -> NSColor {
        if let h = d.string(forKey: "color.\(t)"), let v = UInt32(h, radix: 16) { return Palette.color(v) }
        return color
    }
    func setColor(_ c: NSColor, for t: Tool) { d.set(String(c.hexString.dropFirst()), forKey: "color.\(t)") }
    /// Where ⇧F1 (quick capture) saves: the Desktop unless chosen.
    var quickFolder: URL {
        get {
            if let p = d.string(forKey: "quickFolder") { return URL(fileURLWithPath: p, isDirectory: true) }
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory())
        }
        set { d.set(newValue.path, forKey: "quickFolder") }
    }
    /// Asks GitHub once a day whether there is a newer version (only its number comes back).
    var autoCheckUpdates: Bool {
        get { d.object(forKey: "autoCheckUpdates") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoCheckUpdates") }
    }
    /// How often: "daily", "weekly" or "monthly" (no longer, so fixes still arrive).
    var updateInterval: String {
        get { d.string(forKey: "updateInterval") ?? "daily" }
        set { d.set(newValue, forKey: "updateInterval") }
    }
    /// The time between automatic checks, a little short of the period so a check a few hours
    /// early still counts.
    var updateIntervalSeconds: TimeInterval {
        switch updateInterval {
        case "weekly": return 6.5 * 86400
        case "monthly": return 29 * 86400
        default: return 20 * 3600
        }
    }
    var lastUpdateCheck: Date {
        get { d.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast }
        set { d.set(newValue, forKey: "lastUpdateCheck") }
    }
    /// ⇧F1 quick capture (and its menu item): off until turned on.
    var quickEnabled: Bool {
        get { d.object(forKey: "quickEnabled") as? Bool ?? false }
        set { d.set(newValue, forKey: "quickEnabled") }
    }
    /// Which notices show. All but the quick capture's, until turned off: after one the menu bar
    /// icon flashes anyway. (Its switch is older than the others: kept under its own name.)
    private func key(_ k: Notice.Kind) -> String { k == .quick ? "quickNotice" : "notice.\(k.rawValue)" }
    func shows(_ k: Notice.Kind) -> Bool { d.object(forKey: key(k)) as? Bool ?? (k != .quick) }
    func setShows(_ k: Notice.Kind, _ on: Bool) { d.set(on, forKey: key(k)) }
    /// Where they show: "topRight", "bottomRight", "topCenter" or "center".
    var noticePosition: String {
        get { d.string(forKey: "noticePosition") ?? "topRight" }
        set { d.set(newValue, forKey: "noticePosition") }
    }
    /// Hidden (no switch in Settings), for reporting problems with the capture screen:
    /// `defaults write io.github.codeime.fastsnip captureCaptureScreen -bool true`. Then the capture
    /// shortcut, pressed while the capture screen is open, saves the screen as it looks.
    var captureCaptureScreen: Bool { d.bool(forKey: "captureCaptureScreen") }
    /// The version the user chose to skip: not offered by itself.
    var skippedVersion: String? {
        get { d.string(forKey: "skippedVersion") }
        set { d.set(newValue, forKey: "skippedVersion") }
    }
    /// How much of the screen shows through the capture toolbar: 0 (solid) to 0.35. Beyond that
    /// its icons are hard to see over a colorful screen (under 4.5:1 at worst). Solid where macOS
    /// is told to reduce transparency.
    static let glassRange: ClosedRange<Double> = 0...0.35
    static var reduceTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    var toolbarGlass: Double {
        get {
            Self.reduceTransparency() ? 0 : storedGlass
        }
        set { d.set(min(max(newValue, Self.glassRange.lowerBound), Self.glassRange.upperBound), forKey: "toolbarGlass") }
    }
    /// As chosen, whatever macOS says.
    var storedGlass: Double {
        min(max(d.object(forKey: "toolbarGlass") as? Double ?? 0.2, Self.glassRange.lowerBound), Self.glassRange.upperBound)
    }
    /// How Fastsnip looks, all of it: "system" (follows macOS), "light" or "dark". (Until 1.0.8 it
    /// was the capture toolbar's alone; kept under that name, so the choice made then stays.)
    var theme: String {
        get { d.string(forKey: "toolbarTheme") ?? "system" }
        set { d.set(newValue, forKey: "toolbarTheme"); applyTheme() }
    }
    /// Every window, panel and menu of Fastsnip inherits it, at once.
    func applyTheme() {
        switch theme {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    /// Each tool has its own size, remembered between captures; one does not change another.
    /// The defaults are on the small side: lines 3 px, text about 17 pt, numbers about 19 pt across.
    static let defaultWidths: [Tool: CGFloat] = [.rect: 3, .ellipse: 3, .line: 3, .arrow: 3, .pen: 3,
                                                  .marker: 3, .mosaic: 4, .text: 3, .number: 3]
    private var widths: [Tool: CGFloat] = [:]

    func width(for t: Tool) -> CGFloat {
        if let w = widths[t] { return w }
        let w = (d.object(forKey: "width.\(t)") as? Double).map { CGFloat($0) } ?? Self.defaultWidths[t] ?? 3
        widths[t] = w
        return w
    }

    /// Each tool's opacity too (1 = opaque), remembered between captures.
    private var opacities: [Tool: CGFloat] = [:]
    func opacity(for t: Tool) -> CGFloat {
        if let o = opacities[t] { return o }
        let o = (d.object(forKey: "opacity.\(t)") as? Double).map { CGFloat($0) } ?? 1
        opacities[t] = o
        return o
    }
    func setOpacity(_ o: CGFloat, for t: Tool) {
        opacities[t] = o
        d.set(Double(o), forKey: "opacity.\(t)")
    }

    private var lineStyles: [Tool: LineStyle] = [:]
    private var hotkeys: [HotAction: HotKey?] = [:]

    /// Each tool's line style too (shapes and the pen), remembered between captures.
    func lineStyle(for t: Tool) -> LineStyle {
        if let s = lineStyles[t] { return s }
        let s = LineStyle(rawValue: d.string(forKey: "lineStyle.\(t)") ?? "") ?? .solid
        lineStyles[t] = s
        return s
    }
    func setLineStyle(_ s: LineStyle, for t: Tool) {
        lineStyles[t] = s
        d.set(s.rawValue, forKey: "lineStyle.\(t)")
    }

    /// Remembered corner radius for rectangles (0 = sharp corners).
    var rectRadius: CGFloat {
        get { min(Annotation.maxCornerRadius, max(0, CGFloat(d.double(forKey: "rectRadius")))) }
        set { d.set(Double(min(Annotation.maxCornerRadius, max(0, newValue))), forKey: "rectRadius") }
    }

    func setWidth(_ w: CGFloat, for t: Tool) {
        widths[t] = w
        d.set(Double(w), forKey: "width.\(t)")
    }
    var mosaicMode: MosaicMode {
        get { MosaicMode(rawValue: d.string(forKey: "mosaicMode") ?? "") ?? .rect }   // "fill" from before: a box
        set { d.set(newValue.rawValue, forKey: "mosaicMode") }
    }
    /// The hide tool covers with the color instead of mosaic.
    var mosaicSolid: Bool {
        get { d.bool(forKey: "mosaicSolid") }
        set { d.set(newValue, forKey: "mosaicSolid") }
    }

    /// nil: no shortcut for that action.
    func hotkey(_ a: HotAction) -> HotKey? {
        if let cached = hotkeys[a] { return cached }
        let key = "hotkey." + a.rawValue
        let resolved: HotKey?
        if let data = d.data(forKey: key) {
            resolved = data.isEmpty ? nil : ((try? JSONDecoder().decode(HotKey.self, from: data)) ?? a.defaultKey)
        } else {
            resolved = a.defaultKey
        }
        hotkeys[a] = resolved
        return resolved
    }
    func setHotkey(_ a: HotAction, _ k: HotKey?) {
        hotkeys[a] = k
        let key = "hotkey." + a.rawValue
        if let k, let data = try? JSONEncoder().encode(k) { d.set(data, forKey: key) } else { d.set(Data(), forKey: key) }
    }
}

/// A field that records a shortcut: click it, then press the keys. Delete or Backspace clears it.
/// With the mouse on its row, a button at its end puts the default back (none, for some), once
/// confirmed; not there while it is the default already. While it records, Cancel (or Esc, or a
/// click anywhere else, or the window no longer in front) keeps the old one.
final class HotKeyField: NSButton, NSPopoverDelegate {
    var hotkey: HotKey? { didSet { refresh() } }
    var onChange: ((HotKey?) -> Void)?
    private var recording = false {
        didSet { refresh(); HotKeyField.active = recording ? self : nil; watchClicks(recording) }
    }

    /// The field recording now: the event tap hands it the F keys (it would run their shortcuts
    /// otherwise, since on a Mac keyboard F1 without fn never reaches a key-down here).
    static weak var active: HotKeyField?

    /// An F key seen by the event tap while recording.
    func takeFKey(_ code: Int, mods: UInt32) {
        guard recording, let label = HotKey.fKeys[code] else { return }
        hotkey = HotKey(keyCode: UInt32(code), mods: mods, label: label)
        onChange?(hotkey)
        window?.makeFirstResponder(nil)
    }

    private let defaultKey: HotKey?

    init(_ k: HotKey?, default def: HotKey? = nil) {
        hotkey = k
        defaultKey = def
        super.init(frame: .zero)
        bezelStyle = .push
        controlSize = .small
        setButtonType(.momentaryPushIn)
        target = self; action = #selector(start)
        widthAnchor.constraint(equalToConstant: Self.fieldWidth).isActive = true
        resetButton.isBordered = false
        resetButton.setButtonType(.momentaryChange)
        resetButton.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: L.t("hkReset"))?
            .withSymbolConfiguration(.init(pointSize: 10.5, weight: .semibold))
        resetButton.imagePosition = .imageOnly
        resetButton.contentTintColor = .secondaryLabelColor
        resetButton.toolTip = L.t("hkReset")
        resetButton.target = self; resetButton.action = #selector(askReset)
        resetButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(resetButton)
        cancelButton.isBordered = false
        cancelButton.setButtonType(.momentaryChange)
        cancelButton.attributedTitle = NSAttributedString(string: L.t("hkCancel"), attributes: [.font: NSFont.systemFont(ofSize: 9.5),
                                                                                           .foregroundColor: NSColor.linkColor])
        cancelButton.toolTip = L.t("hkCancelTip")
        cancelButton.target = self; cancelButton.action = #selector(cancelRecording)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(cancelButton)
        NSLayoutConstraint.activate([
            cancelButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            cancelButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            resetButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            resetButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            resetButton.widthAnchor.constraint(equalToConstant: 16), resetButton.heightAnchor.constraint(equalToConstant: 16),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let c = clicks { NSEvent.removeMonitor(c) }
        if let l = leaving { NotificationCenter.default.removeObserver(l) }
    }

    let resetButton = NSButton(), cancelButton = NSButton()
    private var clicks: Any?
    private var leaving: NSObjectProtocol?

    @objc private func cancelRecording() { if recording { window?.makeFirstResponder(nil) } }

    /// While recording, every shortcut is off: a click outside the field ends it (a click on an
    /// empty part of the window would not, by itself).
    private func watchClicks(_ on: Bool) {
        if let c = clicks { NSEvent.removeMonitor(c); clicks = nil }
        if let l = leaving { NotificationCenter.default.removeObserver(l); leaving = nil }
        guard on else { return }
        // another app or window has the keyboard now (⌘Tab): the keys pressed there are not for here
        leaving = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelRecording() }
        }
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            if let self, e.window !== self.window || !self.bounds.contains(self.convert(e.locationInWindow, from: nil)) { self.cancelRecording() }
            return e
        }
    }
    private(set) var confirm: NSPopover?
    private var rowArea: NSTrackingArea?
    /// The mouse is on the field's row.
    private(set) var rowHover = false { didSet { refresh() } }

    /// The row whose hover shows the reset button.
    func follow(_ row: NSView) {
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        row.addTrackingArea(t)
        rowArea = t
    }
    override func mouseEntered(with e: NSEvent) {
        if let t = rowArea, e.trackingArea === t { rowHover = true } else { super.mouseEntered(with: e) }
    }
    override func mouseExited(with e: NSEvent) {
        if let t = rowArea, e.trackingArea === t { rowHover = false } else { super.mouseExited(with: e) }
    }

    /// Asks first, in a popover at the button.
    @objc private func askReset() {
        guard confirm == nil else { return }
        let p = NSPopover()
        p.behavior = .transient
        p.delegate = self
        p.contentViewController = NSViewController()
        p.contentViewController?.view = confirmView()
        confirm = p
        p.show(relativeTo: resetButton.bounds, of: resetButton, preferredEdge: .maxY)
    }

    func confirmView() -> NSView {
        let q = NSTextField(labelWithString: defaultKey.map { String(format: L.t("hkResetAsk"), $0.display) }
                            ?? String(format: L.t("hkClearAsk"), hotkey?.display ?? ""))
        q.font = .systemFont(ofSize: 12)
        let no = NSButton(title: L.t("updCancel"), target: self, action: #selector(closeConfirm))
        no.keyEquivalent = "\u{1b}"
        let yes = NSButton(title: L.t(defaultKey == nil ? "hkClearYes" : "hkResetYes"), target: self, action: #selector(reset))
        yes.keyEquivalent = "\r"
        for b in [no, yes] { b.controlSize = .small; b.bezelStyle = .push }
        let v = NSView()
        for c in [q, no, yes] { c.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(c) }
        NSLayoutConstraint.activate([
            q.topAnchor.constraint(equalTo: v.topAnchor, constant: 12),
            q.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14),
            q.trailingAnchor.constraint(lessThanOrEqualTo: v.trailingAnchor, constant: -14),
            yes.topAnchor.constraint(equalTo: q.bottomAnchor, constant: 10),
            yes.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -14),
            yes.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -12),
            no.centerYAnchor.constraint(equalTo: yes.centerYAnchor),
            no.trailingAnchor.constraint(equalTo: yes.leadingAnchor, constant: -8),
            no.leadingAnchor.constraint(greaterThanOrEqualTo: v.leadingAnchor, constant: 14),
            v.widthAnchor.constraint(greaterThanOrEqualToConstant: 170),
        ])
        v.setFrameSize(v.fittingSize)
        return v
    }

    @objc private func closeConfirm() { confirm?.close() }

    @objc func reset() {
        confirm?.close()
        hotkey = defaultKey
        onChange?(hotkey)
    }

    func popoverDidClose(_ n: Notification) { confirm = nil; refresh() }

    private func refresh() {
        // it stays while its question is open, wherever the mouse goes
        resetButton.isHidden = recording || hotkey == defaultKey || !(rowHover || confirm != nil)
        cancelButton.isHidden = !recording
        let st = NSMutableParagraphStyle()
        st.alignment = recording ? .left : .center             // left: room for Cancel
        let t = NSMutableAttributedString(attributedString: recording ? Self.text(L.t("recordHint"), 11)
                                          : hotkey.map { Self.keys($0, fitting: Self.fieldWidth - 48) } ?? Self.text(L.t("none"), 12))
        t.addAttribute(.paragraphStyle, value: st, range: NSRange(location: 0, length: t.length))
        alignment = st.alignment
        attributedTitle = t
    }

    static let fieldWidth: CGFloat = 140

    private static func text(_ s: String, _ size: CGFloat, _ c: NSColor = .labelColor) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: c])
    }

    /// A quieter + for keys of this size, raised to the middle of their height.
    private static func plus(_ size: CGFloat) -> NSAttributedString {
        let t = NSMutableAttributedString(attributedString: text("\u{2009}+\u{2009}", size - 1.5, .secondaryLabelColor))
        let f = NSFont.systemFont(ofSize: size - 1.5) as CTFont
        var c: UniChar = 0x2B, g = CGGlyph()
        CTFontGetGlyphsForCharacters(f, &c, &g, 1)
        let middle = CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, nil, 1).midY
        t.addAttribute(.baselineOffset, value: NSFont.systemFont(ofSize: size).capHeight / 2 - middle, range: NSRange(location: 0, length: t.length))
        return t
    }

    /// The keys with a quiet + between them. In the system's font, as in menus: the monospaced one
    /// squeezes ⇧ ⌥ ⌘ into a letter's width. Smaller when there are many, so that they stay clear
    /// of the reset button at the field's end.
    static func keys(_ k: HotKey, fitting w: CGFloat) -> NSAttributedString {
        var t = NSMutableAttributedString()
        for size in [12, 11, 10, 9] as [CGFloat] {
            t = NSMutableAttributedString()
            for (i, p) in k.parts.enumerated() {
                if i > 0 { t.append(plus(size)) }
                t.append(text(p, size))
            }
            if t.size().width <= w { break }
        }
        return t
    }

    @objc private func start() {
        recording = true
        SettingsHelper.pauseHotkeys()   // so the old shortcut can be pressed again
        window?.makeFirstResponder(self)
    }

    override var acceptsFirstResponder: Bool { true }
    override func resignFirstResponder() -> Bool {
        if recording { recording = false; SettingsHelper.reloadHotkeys() }
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if recording { keyDown(with: e); return true }
        return super.performKeyEquivalent(with: e)
    }

    override func keyDown(with e: NSEvent) {
        guard recording else { super.keyDown(with: e); return }
        let code = Int(e.keyCode)
        if code == 0x35 { window?.makeFirstResponder(nil); return }                // Esc: keep the old one
        // no ⌘⌥⌃⇧: Caps Lock and fn (fn-Delete is Forward Delete) are flags too, and do not count
        if (code == 0x33 || code == 0x75) && HotKey.carbonMods(e.modifierFlags) == 0 {
            hotkey = nil                                                           // Backspace / Delete
        } else {
            guard let label = HotKey.label(for: e) else { return }
            let mods = HotKey.carbonMods(e.modifierFlags)
            let isF = HotKey.fKeys[code] != nil
            if mods == 0 && !isF { NSSound.beep(); return }   // a plain letter would block typing everywhere
            hotkey = HotKey(keyCode: UInt32(code), mods: mods, label: label)
        }
        onChange?(hotkey)
        window?.makeFirstResponder(nil)
    }
}

/// Hosts SettingsWindow in a short-lived `--settings` subprocess so macOS 27's SwiftUI / CoreSVG
/// toolbar frameworks and ~20 MB of malloc fragmentation are 100% returned to the OS on close.
@MainActor
enum SettingsHelper {
    static let isChildProcess = CommandLine.arguments.contains("--settings")

    private static let prefix = "io.github.codeime.fastsnip.settings."
    static let focusNote = NSNotification.Name(prefix + "focus")
    static let hotkeysPauseNote = NSNotification.Name(prefix + "hotkeysPause")
    static let hotkeysReloadNote = NSNotification.Name(prefix + "hotkeysReload")
    /// The answer to a reload: "<its number>|<the actions whose shortcut could not be registered>".
    static let hotkeysLoadedNote = NSNotification.Name(prefix + "hotkeysLoaded")
    /// An F key pressed while a field records, seen by the main process's event tap: "<key code>,<modifiers>".
    static let fKeyNote = NSNotification.Name(prefix + "fKey")
    static let themeApplyNote = NSNotification.Name(prefix + "themeApply")
    static let pinsApplyLevelNote = NSNotification.Name(prefix + "pinsApplyLevel")
    static let pinsCountNote = NSNotification.Name(prefix + "pinsCount")
    /// The main process could not put the handed over update in place: why, as the window says it.
    static let updateFailedNote = NSNotification.Name(prefix + "updateFailed")
    static let permissionsShowNote = NSNotification.Name(prefix + "permissionsShow")

    private static var child: Process?
    private static var mainObservers: [NSObjectProtocol] = []
    private static var childObservers: [NSObjectProtocol] = []
    private static var reloads = 0
    private static var awaited: (id: Int, done: ([HotAction]) -> Void)?
    private static var parentWatch: Timer?

    static var isOpen: Bool { child?.isRunning == true }

    private static func post(_ name: NSNotification.Name, object: String? = nil) {
        DistributedNotificationCenter.default().postNotificationName(name, object: object, userInfo: nil, deliverImmediately: true)
    }

    static func pauseHotkeys() {
        if isChildProcess { post(hotkeysPauseNote) } else { HotKeyCenter.shared.unregisterAll() }
    }

    /// Registers the shortcuts as they are set now; `done` gets the actions that failed (another
    /// app has the shortcut), from the main process a moment later.
    static func reloadHotkeys(_ done: (([HotAction]) -> Void)? = nil) {
        guard isChildProcess else {
            let failed = HotKeyCenter.shared.registerAll()
            done?(failed)
            return
        }
        reloads += 1
        if let done { awaited = (reloads, done) }
        UserDefaults.standard.synchronize()      // written before the main process reads it
        post(hotkeysReloadNote, object: String(reloads))
    }

    static func loadedAnswer(_ id: String, _ failed: [HotAction]) -> String {
        id + "|" + failed.map(\.rawValue).joined(separator: ",")
    }
    static func readLoaded(_ s: String) -> (id: Int, failed: [HotAction])? {
        let p = s.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard p.count == 2, let id = Int(p[0]) else { return nil }
        return (id, p[1].split(separator: ",").compactMap { HotAction(rawValue: String($0)) })
    }

    /// The event tap is the main process's, the field that records is here: it sends the key over.
    static func sendFKey(_ code: Int, mods: UInt32) { post(fKeyNote, object: "\(code),\(mods)") }
    static func readFKey(_ s: String) -> (code: Int, mods: UInt32)? {
        let p = s.split(separator: ",")
        guard p.count == 2, let code = Int(p[0]), let mods = UInt32(p[1]) else { return nil }
        return (code, mods)
    }

    /// How many pins are up, for the update window (they close with the main process): told to the
    /// settings process as it starts, then as it changes.
    static var pinCount: Int { isChildProcess ? pinsThere : PinWindow.count }
    private static let pinsKey = "FASTSNIP_PINS"
    private static var pinsThere = ProcessInfo.processInfo.environment[pinsKey].flatMap(Int.init) ?? 0
    static func pinsChanged() { if isOpen { post(pinsCountNote, object: String(PinWindow.count)) } }

    // MARK: an update found and unpacked in the settings process

    /// The main process is the one to be replaced: it is told where the new app is, over the pipe
    /// that is this process's standard output (a notification could come from any program), and
    /// swaps the apps when it is free to quit.
    nonisolated private static let updateReady = "update-ready ", updateCancelled = "update-cancelled"
    static func handOverUpdate(_ new: URL) { tell(updateReady + new.path) }
    static func cancelUpdate() { tell(updateCancelled) }
    static func updateFailed(_ why: String) { post(updateFailedNote, object: why) }
    private static func tell(_ line: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data((line + "\n").utf8))
    }

    enum Told: Equatable { case updateReady(URL), updateCancelled }
    /// Takes the whole lines off `buffer`; anything else a library may print is passed over.
    nonisolated static func read(_ buffer: inout Data) -> [Told] {
        var out: [Told] = []
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
            buffer = Data(buffer[buffer.index(after: end)...])
            if line == updateCancelled { out.append(.updateCancelled) }
            else if line.hasPrefix(updateReady + "/") { out.append(.updateReady(URL(fileURLWithPath: String(line.dropFirst(updateReady.count))))) }
        }
        return out
    }

    private static func listen(to pipe: Pipe) {
        final class Buffer: @unchecked Sendable { var data = Data() }
        let buffer = Buffer()                    // used by the handler alone, one call at a time
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            buffer.data.append(d)
            for t in read(&buffer.data) {
                DispatchQueue.main.async {
                    switch t {
                    case .updateReady(let new): Updater.shared.adopt(new)
                    case .updateCancelled: Updater.shared.dropAdopted()
                    }
                }
            }
        }
    }

    static func syncPins() {
        if isChildProcess { post(pinsApplyLevelNote) } else { PinWindow.applyLevelToAll() }
    }

    static func syncTheme() {
        Prefs.shared.applyTheme()
        if isChildProcess { post(themeApplyNote) }
    }

    static func openPermissions() {
        if isChildProcess { post(permissionsShowNote) } else { PermissionsWindow.show() }
    }

    static func registerMainObservers() {
        guard mainObservers.isEmpty else { return }
        let dc = DistributedNotificationCenter.default()
        mainObservers.append(dc.addObserver(forName: hotkeysPauseNote, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard isOpen else { return }     // its end puts the shortcuts back: none, nothing would
                HotKeyCenter.shared.unregisterAll()
                TopRowKeys.shared.recordingInSettings = true
            }
        })
        mainObservers.append(dc.addObserver(forName: hotkeysReloadNote, object: nil, queue: .main) { n in
            let id = n.object as? String ?? ""
            MainActor.assumeIsolated {
                TopRowKeys.shared.recordingInSettings = false
                UserDefaults.standard.synchronize()
                Prefs.shared.invalidateCaches()
                post(hotkeysLoadedNote, object: loadedAnswer(id, HotKeyCenter.shared.registerAll()))
                TopRowKeys.shared.update(prompt: false)
            }
        })
        mainObservers.append(dc.addObserver(forName: themeApplyNote, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Prefs.shared.applyTheme() }
        })
        mainObservers.append(dc.addObserver(forName: pinsApplyLevelNote, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PinWindow.applyLevelToAll() }
        })
        mainObservers.append(dc.addObserver(forName: permissionsShowNote, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PermissionsWindow.show() }
        })
    }

    static func launch(tab: Int?) {
        if let p = child, p.isRunning {
            post(focusNote, object: tab.map(String.init))
            return
        }
        guard let exe = Bundle.main.executableURL else {
            SettingsWindow.showInProcess(tab: tab)
            return
        }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--settings"] + (tab.map { [String($0)] } ?? [])
        p.environment = ProcessInfo.processInfo.environment.merging([pinsKey: String(PinWindow.count)]) { $1 }
        let pipe = Pipe()
        p.standardOutput = pipe
        listen(to: pipe)
        p.terminationHandler = { _ in
            DispatchQueue.main.async {
                if child === p { child = nil }
                TopRowKeys.shared.recordingInSettings = false
                Prefs.shared.invalidateCaches()
                HotKeyCenter.shared.registerAll()
                Prefs.shared.applyTheme()
                PinWindow.applyLevelToAll()
            }
        }
        do {
            try p.run()
            child = p
        } catch {
            Log.write("settings subprocess failed: \(error)")
            SettingsWindow.showInProcess(tab: tab)
        }
    }

    static func terminateChild() {
        guard let p = child, p.isRunning else { return }
        p.terminate()
        child = nil
    }

    static func runChild(tab: Int?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Prefs.shared.applyTheme()
        let parentPID = getppid()
        parentWatch = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            if parentPID <= 1 || (kill(parentPID, 0) != 0 && errno == ESRCH) { NSApp.terminate(nil) }
        }
        Updater.shared.onChange[ObjectIdentifier(SettingsHelper.self)] = { _ in
            if SettingsWindow.shared == nil && UpdateWindow.shared == nil && Updater.shared.isIdleForRefresh {
                NSApp.terminate(nil)
            }
        }
        let dc = DistributedNotificationCenter.default()
        childObservers.append(dc.addObserver(forName: focusNote, object: nil, queue: .main) { n in
            let nextTab = (n.object as? String).flatMap(Int.init)
            MainActor.assumeIsolated { SettingsWindow.showInProcess(tab: nextTab) }
        })
        childObservers.append(dc.addObserver(forName: hotkeysLoadedNote, object: nil, queue: .main) { n in
            let answer = n.object as? String ?? ""
            MainActor.assumeIsolated {
                guard let (id, failed) = readLoaded(answer), let a = awaited, a.id == id else { return }
                awaited = nil
                a.done(failed)
            }
        })
        childObservers.append(dc.addObserver(forName: pinsCountNote, object: nil, queue: .main) { n in
            let count = (n.object as? String).flatMap(Int.init) ?? 0
            MainActor.assumeIsolated {
                pinsThere = count
                UpdateWindow.shared?.refresh()
            }
        })
        childObservers.append(dc.addObserver(forName: updateFailedNote, object: nil, queue: .main) { n in
            let why = n.object as? String ?? ""
            MainActor.assumeIsolated { Updater.shared.handOverFailed(why) }
        })
        childObservers.append(dc.addObserver(forName: fKeyNote, object: nil, queue: .main) { n in
            let key = n.object as? String ?? ""
            MainActor.assumeIsolated {
                if let (code, mods) = readFKey(key) { HotKeyField.active?.takeFKey(code, mods: mods) }
            }
        })
        SettingsWindow.showInProcess(tab: tab)
        app.run()
    }
}

/// Settings, in the style of System Settings: grouped cards, a switch at the end of each row.
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    static var shared: SettingsWindow?

    /// `tab`: the page to open on.
    static let captureTab = 2, updatesTab = 5, aboutTab = 6
    static func show(tab: Int? = nil) {
        if !SettingsHelper.isChildProcess && Bundle.main.bundleURL.pathExtension == "app" {
            SettingsHelper.launch(tab: tab)
            return
        }
        showInProcess(tab: tab)
    }

    static func showInProcess(tab: Int? = nil) {
        if shared == nil { shared = SettingsWindow() }
        if let tab { shared?.tabsController?.selectedTabViewItemIndex = tab }
        NSApp.activate(ignoringOtherApps: true)
        shared?.window?.center()
        shared?.showWindow(nil)
        shared?.window?.makeKeyAndOrderFront(nil)
        shared?.refreshPermissions()
    }

    private let width: CGFloat = 500

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 600),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]   // opens on the current desktop
        w.title = L.t("settings").replacingOccurrences(of: "…", with: "")
        w.isReleasedWhenClosed = false
        super.init(window: w)
        w.delegate = self
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: building blocks

    /// A row: a colored icon, the title (and a smaller line under it), then the control at the end.
    private func row(_ icon: (String, NSColor)?, _ title: String, _ detail: String? = nil, _ control: NSView) -> NSStackView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13)
        var texts: [NSView] = [t]
        if let detail {
            let d = NSTextField(wrappingLabelWithString: detail)
            d.font = .systemFont(ofSize: 11)
            d.textColor = .secondaryLabelColor
            d.preferredMaxLayoutWidth = 280
            d.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
            // a window's fitting size counts a wrapped label as one line: say how tall it is
            d.heightAnchor.constraint(greaterThanOrEqualToConstant: wrappedHeight(d, width: 278)).isActive = true
            texts.append(d)
        }
        let text = NSStackView(views: texts)
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        text.setHuggingPriority(.defaultHigh, for: .vertical)     // as tall as its lines, so it stays centered
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        var views: [NSView] = [text, spacer, control]
        if let (symbol, color) = icon { views.insert(IconTile(symbol, color), at: 0) }
        let r = NSStackView(views: views)
        r.alignment = .centerY
        r.spacing = 10
        r.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        r.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        r.heightAnchor.constraint(greaterThanOrEqualTo: text.heightAnchor, constant: 16).isActive = true   // never clip the text
        return r
    }

    /// Rows in one card, with hairlines between them that start under the text, as in System Settings.
    private func group(_ rows: [NSView]) -> NSView {
        var views: [NSView] = []
        for (i, r) in rows.enumerated() {
            if i > 0 {
                let line = NSBox()
                line.boxType = .separator
                let inset = NSStackView(views: [line])
                inset.edgeInsets = NSEdgeInsets(top: 0, left: 46, bottom: 0, right: 12)
                views.append(inset)
            }
            views.append(r)
        }
        let st = NSStackView(views: views)
        st.orientation = .vertical
        st.spacing = 0
        for v in views { v.widthAnchor.constraint(equalTo: st.widthAnchor).isActive = true }
        return card(st, inset: 0, soft: true)
    }

    /// A small grey line under a card.
    private func note(_ s: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: 11)
        l.textColor = .secondaryLabelColor
        l.preferredMaxLayoutWidth = width - 64
        return l
    }

    /// A card with a heading above it and a note under it.
    private func section(_ title: String?, _ rows: [NSView], _ foot: NSView? = nil) -> NSView {
        var views: [NSView] = []
        if let title {
            let l = NSTextField(labelWithString: title)
            l.font = .systemFont(ofSize: 12, weight: .semibold)
            l.textColor = .secondaryLabelColor
            let h = NSStackView(views: [l])
            h.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 0)
            views.append(h)
        }
        let g = group(rows)
        views.append(g)
        if let foot {
            let f = NSStackView(views: [foot])
            f.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
            views.append(f)
        }
        let st = NSStackView(views: views)
        st.orientation = .vertical
        st.alignment = .leading
        st.spacing = 6
        for v in views { v.widthAnchor.constraint(equalTo: st.widthAnchor).isActive = true }
        return st
    }

    private func toggle(_ on: Bool, _ action: Selector) -> NSSwitch {
        let s = NSSwitch()
        s.controlSize = .small
        s.state = on ? .on : .off
        s.target = self
        s.action = action
        return s
    }

    private func popup(_ items: [(String, String)], _ current: String, _ action: Selector) -> NSPopUpButton {
        let p = NSPopUpButton()
        p.controlSize = .small
        for (code, title) in items {
            p.addItem(withTitle: title); p.lastItem?.representedObject = code
            if current == code { p.select(p.lastItem) }
        }
        p.target = self; p.action = action
        return p
    }

    /// Rows that only matter while another setting is on stay visible, quieter and out of reach.
    private func setActive(_ v: NSView?, _ on: Bool) {
        guard let v else { return }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; v.animator().alphaValue = on ? 1 : 0.4 }
        func walk(_ v: NSView) { (v as? NSControl)?.isEnabled = on; v.subviews.forEach(walk) }
        walk(v)
    }

    // MARK: the pages

    private var keyRows: [HotAction: NSStackView] = [:]
    private var keyLinks: [HotAction: LinkButton] = [:]
    private weak var tabsController: NSTabViewController?
    private var folderRow: NSView?
    private var ocrRow, quickRow: NSStackView?

    /// What the shortcuts are now (they can be changed, or cleared).
    private static func keyed(_ key: String, _ actions: [HotAction]) -> String {
        let keys = actions.compactMap { Prefs.shared.hotkey($0)?.display }.joined(separator: " / ")
        return keys.isEmpty ? L.t(key + "0") : String(format: L.t(key), keys)
    }
    private static var ocrDetail: String { keyed("ocrDetail", [.ocr, .ocrCopy]) }
    private static var quickDetail: String { keyed("quickDetail", [.quickCapture]) }

    /// A shortcut was changed on this page's neighbor: the texts that name it follow.
    private func showKeys() {
        for (r, s) in [(ocrRow, Self.ocrDetail), (quickRow, Self.quickDetail)] {
            let text = r?.arrangedSubviews.compactMap { $0 as? NSStackView }.first
            (text?.arrangedSubviews.last as? NSTextField)?.stringValue = s
        }
    }
    private let keyNote = NSTextField(wrappingLabelWithString: "")
    private let generalNote = NSTextField(wrappingLabelWithString: "")
    private var permRights: [Permission: NSStackView] = [:]
    private var pages: [NSViewController] = []

    private func build() {
        // shortcuts
        let keyIcons: [HotAction: (String, NSColor)] = [
            .capture: ("viewfinder", .systemBlue), .longCapture: (ToolButton.longIconName, .systemPurple), .quickCapture: ("camera.fill", .systemIndigo),
            .pinClipboard: ("pin.fill", .systemOrange), .togglePins: ("eye.slash.fill", .systemTeal),
            .ocr: ("text.viewfinder", .systemGreen), .ocrCopy: ("list.clipboard.fill", .systemMint)]
        var rows: [NSView] = []
        for a in HotAction.allCases {
            let f = HotKeyField(Prefs.shared.hotkey(a), default: a.defaultKey)
            f.onChange = { [weak self, weak f] k in
                // one of Fastsnip's own already, its feature on or off: said which, the old one kept
                if let k, let other = HotAction.using(k, but: a) {
                    f?.hotkey = Prefs.shared.hotkey(a)
                    SettingsHelper.reloadHotkeys()
                    NSSound.beep()
                    self?.say(String(format: L.t("hkTaken"), k.display, other.title), in: self?.keyNote, error: true)
                    return
                }
                Prefs.shared.setHotkey(a, k)
                self?.showKeys()
                self?.say(L.t("hkFoot"), in: self?.keyNote)
                SettingsHelper.reloadHotkeys { [weak self] failed in
                    if failed.contains(a) { self?.say(L.t("hkConflict"), in: self?.keyNote, error: true) }
                }
            }
            let r = row(keyIcons[a], a.title, nil, f)
            f.follow(r)
            keyRows[a] = r
            // a shortcut whose feature is off says so, with the way to its switch
            if a == .quickCapture || a == .ocr || a == .ocrCopy, let text = r.arrangedSubviews.dropFirst().first as? NSStackView {
                let link = LinkButton(L.t("offState"), L.t("goTurnOn")) { [weak self] in self?.tabsController?.selectedTabViewItemIndex = Self.captureTab }
                text.addArrangedSubview(link)
                keyLinks[a] = link
            }
            rows.append(r)
        }
        for l in [keyNote, generalNote] {
            l.font = .systemFont(ofSize: 11)
            l.textColor = .secondaryLabelColor
            l.preferredMaxLayoutWidth = width - 64
        }
        keyNote.stringValue = L.t("hkFoot")
        let shortcuts = section(nil, rows, keyNote)

        // general
        let general = stack([
            // how Fastsnip looks: the preview under them shows both
            section(L.t("secLook"), [
                row(("circle.lefthalf.filled", .systemGray), L.t("theme"), nil,
                    popup([("system", L.t("themeSystem")), ("light", L.t("themeLight")), ("dark", L.t("themeDark"))],
                          Prefs.shared.theme, #selector(pickTheme(_:)))),
                glassRow(),
                glassPreviewRow(),
            ]),
            section(L.t("secApp"), [
                row(("power", .systemPink), L.t("launchAtLogin"), nil, toggle(SMAppService.mainApp.status == .enabled, #selector(toggleLogin(_:)))),
                row(("globe", .systemBlue), L.t("language"), nil,
                    popup([(L.Lang.system.rawValue, L.t("langSystem")), (L.Lang.en.rawValue, "English"),
                           (L.Lang.zhHans.rawValue, "简体中文"), (L.Lang.zhHant.rawValue, "繁體中文")],
                          Prefs.shared.language, #selector(pickLang(_:)))),
            ], generalNote),
        ])

        generalNote.superview?.isHidden = generalNote.stringValue.isEmpty

        // capture: capturing, quick capture, pins
        folderButton.controlSize = .small
        folderButton.bezelStyle = .push
        folderButton.target = self
        folderButton.action = #selector(chooseFolder)
        folderButton.title = folderTitle()
        folderButton.lineBreakMode = .byTruncatingMiddle
        folderButton.widthAnchor.constraint(lessThanOrEqualToConstant: 190).isActive = true
        let fr = row(("folder.fill", .systemCyan), L.t("quickFolder"), nil, folderButton)
        folderRow = fr
        ocrRow = row(("text.viewfinder", .systemGreen), L.t("ocrTitle2"), Self.ocrDetail, toggle(Prefs.shared.ocrEnabled, #selector(toggleOCR(_:))))
        quickRow = row(("camera.fill", .systemIndigo), L.t("quickEnable"), Self.quickDetail, toggle(Prefs.shared.quickEnabled, #selector(toggleQuick(_:))))
        let capture = stack([
            section(nil, [
                row((ToolButton.longIconName, .systemPurple), L.t("longButton"), nil,
                    toggle(Prefs.shared.longButton, #selector(toggleLongButton(_:)))),
                ocrRow!,
            ]),
            section(L.t("quickTab"), [
                quickRow!,
                fr,
            ]),
            section(L.t("secPins"), [
                row(("pin.fill", .systemOrange), L.t("pinTop"), nil, toggle(Prefs.shared.pinOnTop, #selector(togglePinTop(_:)))),
            ]),
        ])

        // notices: which ones show, and one place for all of them
        let noticeRows: [NSView] = Notice.Kind.allCases.map { k in
            let s = toggle(Prefs.shared.shows(k), #selector(toggleNotice(_:)))
            s.identifier = NSUserInterfaceItemIdentifier(k.rawValue)
            switch k {
            case .image: return row(("photo.fill", .systemBlue), L.t("noticeImage"), nil, s)
            case .text: return row(("list.clipboard.fill", .systemMint), L.t("noticeText"), nil, s)
            case .color: return row(("eyedropper", .systemOrange), L.t("noticeColor"), nil, s)
            case .ocr: return row(("text.viewfinder", .systemGreen), L.t("ocrTitle2"), L.t("noticeOcrDetail"), s)
            case .quick: return row(("camera.fill", .systemIndigo), L.t("quickTab"), L.t("quickNoticeDetail"), s)
            }
        }
        let notices = stack([
            section(L.t("noticeWhen"), noticeRows),
            section(nil, [
                row(("macwindow", .systemRed), L.t("noticePosition"), L.t("noticePositionDetail"),
                    popup([("topRight", L.t("posTopRight")), ("bottomRight", L.t("posBottomRight")),
                           ("topCenter", L.t("posTopCenter")), ("center", L.t("posCenter"))],
                          Prefs.shared.noticePosition, #selector(pickNoticePlace(_:)))),
            ]),
        ])

        // permissions: each one, its state, and the way to allow it
        var permRows: [NSView] = []
        for p in Permission.allCases {
            let right = NSStackView()
            right.spacing = 5
            right.alignment = .centerY
            permRights[p] = right
            permRows.append(row(p == .screenRecording ? ("record.circle", .systemPurple) : ("accessibility", .systemBlue),
                                p.name, p.purpose, right))
        }
        let perms = section(nil, permRows, note(L.t("permFoot")))

        // the pages in a macOS settings toolbar: icons above names, the window as tall as each page
        let about = buildAbout()
        let updatesView = updatesPage ?? NSView()

        let pageList: [(String, String, NSView)] = [("keyboard", L.t("hotkeys"), shortcuts),
                                                  ("gearshape", L.t("general"), general),
                                                  ("camera.viewfinder", L.t("secCapture"), capture),
                                                  ("bell", L.t("secNotice"), notices),
                                                  ("lock.shield", L.t("permissions"), perms),
                                                  ("arrow.down.circle", L.t("secUpdate"), updatesView),
                                                  ("info.circle", L.t("aboutTab"), about)]
        let tabs = SettingsTabs()
        tabsController = tabs
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = [.allowUserInteraction]   // no crossfade: two pages on top of each other look messy
        for (symbol, name, page) in pageList {
            let host = NSView()
            page.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(page)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 24),
                page.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -24),
                page.topAnchor.constraint(equalTo: host.topAnchor, constant: 18),
                // pinned to the top only: while the window grows or shrinks to the next page,
                // the spare height stays below the content instead of stretching it apart
                page.bottomAnchor.constraint(lessThanOrEqualTo: host.bottomAnchor, constant: -24),
                host.widthAnchor.constraint(equalToConstant: width),
            ])
            let vc = NSViewController()
            vc.view = host
            vc.title = name
            pages.append(vc)
            let item = NSTabViewItem(viewController: vc)
            item.label = name
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            tabs.addTabViewItem(item)
        }
        refit()
        window?.toolbarStyle = .preference
        window?.contentViewController = tabs
        window?.title = pageList[0].1
        quickChanged()
        refreshPermissions()
    }

    // MARK: the Updates and About pages

    private let updateDetail = NSTextField(labelWithString: "")
    private let updateButton = NSButton(title: "", target: nil, action: nil)

    private func buildAbout() -> NSView {
        // the app: its icon, then its name over its version
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let name = NSTextField(labelWithString: "Fastsnip")
        name.font = .systemFont(ofSize: 17, weight: .bold)
        let version = NSTextField(labelWithString: "Fastsnip for Mac · " + String(format: L.t("versionFmt"), Updater.current))
        version.font = .systemFont(ofSize: 12)
        version.textColor = .secondaryLabelColor
        version.isSelectable = true
        let names = NSStackView(views: [name, version])
        names.orientation = .vertical
        names.alignment = .leading
        names.spacing = 2
        let head = NSStackView(views: [icon, names])
        head.alignment = .centerY
        head.spacing = 10
        head.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 0)

        // updates
        updateDetail.font = .systemFont(ofSize: 11)
        updateDetail.textColor = .secondaryLabelColor
        updateDetail.lineBreakMode = .byTruncatingTail
        updateButton.controlSize = .small
        updateButton.bezelStyle = .push
        updateButton.target = self
        updateButton.action = #selector(updateClicked)
        let updateRow = row(("arrow.down.circle.fill", .systemBlue), L.t("softwareUpdate"), nil, updateButton)
        (updateRow.arrangedSubviews.dropFirst().first as? NSStackView)?.addArrangedSubview(updateDetail)
        let interval = row(("calendar", .systemOrange), L.t("checkEvery"), nil,
                           popup([("daily", L.t("everyDay")), ("weekly", L.t("everyWeek")), ("monthly", L.t("everyMonth"))],
                                 Prefs.shared.updateInterval, #selector(pickInterval(_:))))
        intervalRow = interval
        let updates = section(nil, [
            updateRow,
            row(("clock.arrow.circlepath", .systemGreen), L.t("autoCheck"), L.t("autoCheckDetail"),
                toggle(Prefs.shared.autoCheckUpdates, #selector(toggleAutoCheck(_:)))),
            interval,
        ], note(String(format: L.t("currentVersion"), Updater.current)))
        if !Prefs.shared.autoCheckUpdates { interval.alphaValue = 0.4; (interval.arrangedSubviews.last as? NSControl)?.isEnabled = false }
        Updater.shared.onChange[ObjectIdentifier(self)] = { [weak self] st in self?.showUpdate(st) }
        showUpdate(Updater.shared.state)
        updatesPage = updates

        // links
        func open(_ url: String) -> () -> Void { { if let u = URL(string: url) { NSWorkspace.shared.open(u) } } }
        let repo = "https://github.com/\(Updater.repo)"
        let license = NSTextField(labelWithString: "MIT")
        license.font = .systemFont(ofSize: 12)
        license.textColor = .secondaryLabelColor
        let links = section(L.t("secLinks"), [
            row(("house.fill", .systemBlue), L.t("homepage"), nil, LinkButton("", "\(Updater.repo) ›", open(repo))),
            row(("exclamationmark.bubble.fill", .systemOrange), L.t("feedback"), nil, LinkButton("", "Issues ›", open(repo + "/issues"))),
            row(("pc", .systemTeal), L.t("originalWin"), nil, LinkButton("", "MrTangLuyao/sniplite ›", open("https://github.com/MrTangLuyao/sniplite"))),
            row(("doc.text.fill", .systemGray), L.t("license"), nil, license),
        ], note(L.t("aboutFoot")))
        return stack([head, links])
    }

    /// The Updates page, made with the About page (they share the update state).
    private var updatesPage: NSView?

    private func showUpdate(_ st: Updater.State) {
        updateButton.isEnabled = true
        updateDetail.textColor = .secondaryLabelColor
        switch st {
        case .idle:
            updateDetail.stringValue = Prefs.shared.lastUpdateCheck == .distantPast ? L.t("updNever")
                : String(format: L.t("updLastChecked"), Self.dateText(Prefs.shared.lastUpdateCheck))
            updateButton.title = L.t("checkUpdates")
        case .checking:
            updateDetail.stringValue = L.t("updChecking")
            updateButton.title = L.t("checkUpdates"); updateButton.isEnabled = false
        case .upToDate:
            updateDetail.stringValue = L.t("updUpToDate")
            updateButton.title = L.t("checkUpdates")
        case .available(let v):
            updateDetail.stringValue = String(format: L.t("updAvailable"), v)
            updateDetail.textColor = .controlAccentColor
            updateButton.title = L.t("updSee")
        case .downloading(let f):
            updateDetail.stringValue = String(format: L.t("updDownloading"), Int(f * 100))
            updateButton.title = L.t("updSee")
        case .installing:
            updateDetail.stringValue = L.t("updInstalling")
            updateButton.title = L.t("updSee")
        case .waiting:
            updateDetail.stringValue = L.t("updWaiting")
            updateButton.title = L.t("updSee")
        case .failed(let m):
            updateDetail.stringValue = m
            updateDetail.textColor = .systemRed
            updateButton.title = Updater.shared.latest.map { Updater.newer($0.version, than: Updater.current) } == true ? L.t("updSee") : L.t("checkUpdates")
        }
        updateDetail.toolTip = updateDetail.stringValue
        // the update is the thing to do: the button in the accent color
        if case .available = st { updateButton.keyEquivalent = "\r" } else { updateButton.keyEquivalent = "" }
    }

    /// A date in Fastsnip's own language (not the system's region format).
    private static func dateText(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: L.current == .en ? "en" : L.current.rawValue)
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }

    @objc private func updateClicked() {
        switch Updater.shared.state {
        case .idle, .checking, .upToDate: break
        case .failed where Updater.shared.latest.map({ Updater.newer($0.version, than: Updater.current) }) != true: break   // the check failed
        default: UpdateWindow.show(activate: true); return
        }
        Updater.shared.check()
    }

    private var intervalRow: NSView?

    @objc private func toggleAutoCheck(_ b: NSSwitch) {
        Prefs.shared.autoCheckUpdates = b.state == .on
        setActive(intervalRow, b.state == .on)          // the frequency matters only while it is on
    }

    @objc private func pickInterval(_ p: NSPopUpButton) {
        Prefs.shared.updateInterval = p.selectedItem?.representedObject as? String ?? "daily"
    }

    private func stack(_ views: [NSView]) -> NSView {
        let st = NSStackView(views: views)
        st.orientation = .vertical
        st.alignment = .leading
        st.spacing = 20
        for v in views { v.widthAnchor.constraint(equalTo: st.widthAnchor).isActive = true }
        return st
    }

    /// Each page as tall as what it holds; the window follows when its page grows.
    private func refit() {
        for vc in pages {
            // measured at its real width: a card's content follows the card's frame
            if vc.view.frame.width != width { vc.view.setFrameSize(NSSize(width: width, height: 600)) }
            vc.view.layoutSubtreeIfNeeded()
            vc.preferredContentSize = vc.view.fittingSize
            // the page on show: grow or shrink the window from its top edge
            if let w = window, vc.view.window === w {
                let old = w.frame
                let content = w.frameRect(forContentRect: NSRect(origin: .zero, size: vc.preferredContentSize))
                guard abs(content.height - old.height) > 0.5 else { continue }
                w.setFrame(NSRect(x: old.minX, y: old.maxY - content.height, width: old.width, height: content.height),
                           display: true, animate: true)
            }
        }
    }

    private func say(_ s: String, in l: NSTextField?, error: Bool = false) {
        guard let l else { return }
        l.stringValue = s
        l.textColor = error ? .systemRed : .secondaryLabelColor
        l.superview?.isHidden = s.isEmpty        // no blank line under the card when there is nothing to say
        refit()
    }

    private func quickChanged() {
        let q = Prefs.shared.quickEnabled
        for (a, on) in [(HotAction.quickCapture, q), (.ocr, Prefs.shared.ocrEnabled), (.ocrCopy, Prefs.shared.ocrEnabled)] {
            guard let r = keyRows[a] else { continue }
            // the row is quieter, all but its link
            for v in r.arrangedSubviews {
                if let text = v as? NSStackView { text.arrangedSubviews.forEach { if !($0 is LinkButton) { $0.alphaValue = on ? 1 : 0.4 } } }
                else { v.alphaValue = on ? 1 : 0.4 }
            }
            // out of the row when on (not just hidden), so the name sits in the middle again
            if let link = keyLinks[a], let text = r.arrangedSubviews.dropFirst().first as? NSStackView {
                if on, link.superview != nil { text.removeArrangedSubview(link); link.removeFromSuperview() }
                if !on, link.superview == nil { text.addArrangedSubview(link) }
            }
        }
        refit()
        setActive(folderRow, q)
    }

    private func refreshPermissions() {
        for (p, right) in permRights {
            right.arrangedSubviews.forEach { $0.removeFromSuperview() }
            if p.granted {
                let i = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) ?? NSImage())
                i.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
                i.contentTintColor = .systemGreen
                let t = NSTextField(labelWithString: L.t("granted"))
                t.font = .systemFont(ofSize: 12)
                t.textColor = .secondaryLabelColor
                right.addArrangedSubview(i)
                right.addArrangedSubview(t)
            } else {
                let b = NSButton(title: L.t("grant"), target: self, action: #selector(openPermissions))
                b.controlSize = .small
                b.bezelStyle = .push
                b.keyEquivalent = (p == Permission.allCases.first { !$0.granted }) ? "\r" : ""
                right.addArrangedSubview(b)
            }
        }
        refit()
    }

    // MARK: actions

    @objc private func toggleLogin(_ b: NSSwitch) {
        do {
            if b.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            say(error.localizedDescription, in: generalNote, error: true)
            b.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    @objc private func toggleOCR(_ b: NSSwitch) {
        Prefs.shared.ocrEnabled = b.state == .on
        SettingsHelper.reloadHotkeys()
        quickChanged()
    }

    @objc private func toggleLongButton(_ b: NSSwitch) { Prefs.shared.longButton = b.state == .on }

    @objc private func togglePinTop(_ b: NSSwitch) {
        Prefs.shared.pinOnTop = b.state == .on
        SettingsHelper.syncPins()
    }

    @objc private func pickLang(_ p: NSPopUpButton) {
        Prefs.shared.language = p.selectedItem?.representedObject as? String ?? "system"
        say(L.t("langRestart"), in: generalNote)
    }

    @objc private func openPermissions() { SettingsHelper.openPermissions() }

    private let folderButton = NSButton(title: "", target: nil, action: nil)

    /// The folder's name; the Desktop in Fastsnip's own language (the system names it in its own).
    private func folderTitle() -> String {
        let folder = Prefs.shared.quickFolder.standardizedFileURL
        if folder == FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.standardizedFileURL {
            return L.t("desktopName")
        }
        return FileManager.default.displayName(atPath: folder.path)
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = Prefs.shared.quickFolder
        panel.prompt = L.t("chooseFolder")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Prefs.shared.quickFolder = url
        folderButton.title = folderTitle()
    }

    @objc private func toggleQuick(_ b: NSSwitch) {
        Prefs.shared.quickEnabled = b.state == .on
        SettingsHelper.reloadHotkeys()
        quickChanged()
    }

    @objc private func toggleNotice(_ b: NSSwitch) {
        guard let k = b.identifier.flatMap({ Notice.Kind(rawValue: $0.rawValue) }) else { return }
        Prefs.shared.setShows(k, b.state == .on)
    }

    @objc private func pickNoticePlace(_ p: NSPopUpButton) {
        Prefs.shared.noticePosition = p.selectedItem?.representedObject as? String ?? "topRight"
        Notice.show(nil, .symbol("checkmark.circle.fill", .systemGreen), L.t("noticePosition"), p.titleOfSelectedItem, on: window?.screen)   // there it is
    }

    // MARK: the toolbar's transparency

    private let glassValue = NSTextField(labelWithString: "")
    private let glassPreview = GlassPreview()

    private func glassRow() -> NSView {
        let r = Prefs.glassRange
        let s = NSSlider(value: Prefs.shared.storedGlass, minValue: r.lowerBound, maxValue: r.upperBound, target: self, action: #selector(pickGlass(_:)))
        s.controlSize = .small
        s.isContinuous = true
        s.setAccessibilityLabel(L.t("toolbarGlass"))
        s.widthAnchor.constraint(equalToConstant: 130).isActive = true
        glassValue.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        glassValue.textColor = .secondaryLabelColor
        glassValue.alignment = .right
        glassValue.widthAnchor.constraint(equalToConstant: 34).isActive = true
        showGlass()
        let c = NSStackView(views: [s, glassValue])
        c.spacing = 8
        // macOS reduces transparency: the toolbar is solid whatever is chosen here
        let off = Prefs.reduceTransparency()
        s.isEnabled = !off
        return row(("drop.halffull", .systemCyan), L.t("toolbarGlass"), off ? L.t("glassReduced") : nil, c)
    }

    private func glassPreviewRow() -> NSView {
        let r = NSStackView(views: [glassPreview])
        r.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        glassPreview.heightAnchor.constraint(equalToConstant: 60).isActive = true
        return r
    }

    private func showGlass() { glassValue.stringValue = "\(Int((Prefs.shared.storedGlass * 100).rounded()))%" }

    @objc private func pickGlass(_ s: NSSlider) {
        Prefs.shared.toolbarGlass = (s.doubleValue * 20).rounded() / 20          // steps of 5 %
        s.doubleValue = Prefs.shared.storedGlass
        showGlass()
        glassPreview.refresh()
    }

    @objc private func pickTheme(_ p: NSPopUpButton) {
        Prefs.shared.theme = p.selectedItem?.representedObject as? String ?? "system"
        SettingsHelper.syncTheme()
    }

    func windowDidBecomeKey(_ notification: Notification) { refreshPermissions() }

    /// Another app or window is used while a shortcut field records: it ends, or every shortcut
    /// would stay off.
    func windowDidResignKey(_ notification: Notification) {
        if HotKeyField.active?.window === window { window?.makeFirstResponder(nil) }
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        Updater.shared.onChange[ObjectIdentifier(self)] = nil
        // all of it goes (about 25 MB of pages and controls): the next opening builds it again, in a few ms
        DispatchQueue.main.async {
            self.window?.contentViewController = nil
            if SettingsWindow.shared === self { SettingsWindow.shared = nil }
            if SettingsHelper.isChildProcess && UpdateWindow.shared == nil && Updater.shared.isIdleForRefresh {
                NSApp.terminate(nil)
                return
            }
            CaptureSession.releaseMemory()
        }
    }
}

/// The settings toolbar; the window is named after the page it shows.
private final class SettingsTabs: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        if let item { view.window?.title = item.label }
    }
}

/// A rounded square of color with a white symbol, as beside each row of System Settings.
private final class IconTile: NSView {
    private let color: NSColor
    init(_ symbol: String, _ color: NSColor) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        var icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        if symbol == ToolButton.longIconName {
            icon = ToolButton.longIcon(line: 1.4)
            icon?.size = NSSize(width: 15, height: 15)
        }
        let img = NSImageView(image: icon ?? NSImage())
        img.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        img.contentTintColor = .white
        img.translatesAutoresizingMaskIntoConstraints = false
        addSubview(img)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 24), heightAnchor.constraint(equalToConstant: 24),
            img.centerXAnchor.constraint(equalTo: centerXAnchor), img.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        NSGradient(starting: color.blended(withFraction: 0.22, of: .white) ?? color, ending: color)?.draw(in: path, angle: -90)
    }
}

/// A small link in a row: "Off  Turn on ›".
final class LinkButton: NSButton {
    private let run: () -> Void
    /// `state` in grey, then `title` in the link color; the whole line is one click target.
    init(_ state: String, _ title: String, _ action: @escaping () -> Void) {
        run = action
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        let t = NSMutableAttributedString(string: state.isEmpty ? "" : state + "  ", attributes: [.font: NSFont.systemFont(ofSize: 11),
                                                                              .foregroundColor: NSColor.secondaryLabelColor])
        t.append(NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                                                                .foregroundColor: NSColor.linkColor]))
        attributedTitle = t
        target = self
        self.action = #selector(fire)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// The capture toolbar as it will look, over a colorful screen (as the Dock): the same glass and
/// tint as the real one.
private final class GlassPreview: NSView {
    private let screen = CALayer(), around = CALayer(), glass = CALayer(), dim = CALayer(), tint = CALayer()
    private let bar = NSView()
    private var buttons: [ToolButton] = []
    private var made: CGSize = .zero
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.addSublayer(screen)
        around.backgroundColor = CGColor(gray: 0, alpha: 0.4)                // dimmed, as round a capture area
        layer?.addSublayer(around)
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 8
        bar.layer?.masksToBounds = true
        bar.layer?.borderWidth = 0.5
        for l in [glass, dim, tint] { bar.layer?.addSublayer(l) }
        dim.backgroundColor = CGColor(gray: 0, alpha: 0.4)
        addSubview(bar)
        for n in ["rectangle", "circle", "arrow.up.right", "scribble", ToolButton.markerIconName, "textformat", "1.circle", "pin", "square.and.arrow.down", "xmark", "square.on.square"] {
            let b = ToolButton(.symbol(n), tip: nil, size: 32)
            b.prominent = n == "square.on.square"
            b.inert = true
            buttons.append(b)
            bar.addSubview(b)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }                  // only a picture
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }

    override func layout() {
        super.layout()
        guard bounds.width > 1 else { return }
        let w = CGFloat(buttons.count) * 32 + 8
        bar.frame = NSRect(x: (bounds.width - w) / 2, y: (bounds.height - 36) / 2, width: w, height: 36)
        for (i, b) in buttons.enumerated() { b.frame.origin = CGPoint(x: 4 + CGFloat(i) * 32, y: 2) }
        if made != bounds.size, let img = Self.sample(bounds.size) {
            made = bounds.size
            let soft = OverlayView.frosted(img)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            screen.contents = img
            if let soft {
                let k = CGFloat(soft.width) / bounds.width
                glass.contents = soft.cropping(to: CGRect(x: bar.frame.minX * k, y: bar.frame.minY * k, width: bar.frame.width * k, height: bar.frame.height * k).integral)
            }
            CATransaction.commit()
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        screen.frame = bounds
        around.frame = bounds
        for l in [glass, dim, tint] { l.frame = bar.bounds }
        CATransaction.commit()
        refresh()
    }

    func refresh() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        CATransaction.begin(); CATransaction.setDisableActions(true)
        tint.backgroundColor = Toolbar.tint(dark: dark)
        bar.layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.12)).cgColor
        CATransaction.commit()
        buttons.forEach { $0.needsDisplay = true }
    }

    /// App icons in a row on a dusk sky, as the Dock has them.
    private static func sample(_ size: CGSize) -> CGImage? {
        let k: CGFloat = 2
        guard let c = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: k, y: k)
        let sky = CGGradient(colorsSpace: nil, colors: [CGColor(srgbRed: 0.16, green: 0.20, blue: 0.42, alpha: 1), CGColor(srgbRed: 0.45, green: 0.22, blue: 0.40, alpha: 1)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(sky, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
        let colors: [NSColor] = [.systemBlue, .systemYellow, .white, .systemRed, .black, .systemGreen, .systemOrange, .systemPurple, .systemTeal, .systemPink]
        let side = size.height - 18, gap: CGFloat = 9
        var x: CGFloat = 8, i = 0
        while x < size.width {
            c.setFillColor(colors[i % colors.count].cgColor)
            c.addPath(CGPath(roundedRect: CGRect(x: x, y: 9, width: side, height: side), cornerWidth: 10, cornerHeight: 10, transform: nil))
            c.fillPath()
            x += side + gap; i += 1
        }
        return c.makeImage()
    }
}
