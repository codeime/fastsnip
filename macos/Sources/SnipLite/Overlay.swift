import Accelerate
import AppKit

/// One capture: an overlay window on every screen, from the hotkey until copy / save / pin / cancel.
final class CaptureSession {
    /// `editPin`: the capture screen opens on a pin, to draw on it; ✓ puts the result back in it.
    /// `long`: the area chosen goes straight to the scrolling capture.
    enum Mode: Equatable { case normal, long, ocr, ocrCopy, editPin(PinWindow) }
    /// The watchdog looks after the main thread while a capture is open (see Watchdog).
    static var current: CaptureSession? { didSet { if (current == nil) != (oldValue == nil) { Watchdog.shared.watch(current != nil) } } }

    private(set) var mode: Mode
    private(set) var windows: [OverlayWindow] = []

    init(mode: Mode) { self.mode = mode }

    /// A capture that macOS has not answered for this long gives way to a new one. It is not ended
    /// by itself: macOS may be asking the user about Screen Recording.
    static let patience: CFTimeInterval = 5
    private let began = CACurrentMediaTime()
    func isStuck(at now: CFTimeInterval) -> Bool { windows.isEmpty && now - began > Self.patience }

    static func start(_ mode: Mode = .normal) {
        // a scrolling capture going on: as with the capture screen open, it goes on; the hidden
        // switch takes the screen as it looks, the scrolling capture with it
        if ScrollCapture.isActive {
            if mode == .normal, Prefs.shared.captureCaptureScreen { grabCaptureScreen() }
            return
        }
        // a question of Fastsnip's own is open: the capture screens would cover it and get no clicks
        if let w = NSApp.modalWindow { NSSound.beep(); w.orderFrontRegardless(); return }
        if let s = current, s.suspended { Saver.focus(); return }      // its save panel is open
        if let s = current, s.isStuck(at: CACurrentMediaTime()) { Log.write("capture: no answer, starting over"); current = nil }
        if mode == .long, let s = current { s.goLong(); return }
        guard current == nil else {
            if mode == .normal, Prefs.shared.captureCaptureScreen { grabCaptureScreen() }
            return
        }
        // without the permission ScreenCaptureKit would show the system's own dialog: show ours
        guard Permission.screenRecording.granted else { PermissionsWindow.show(); return }
        Notice.hide()                                  // not in the picture
        let s = CaptureSession(mode: mode)
        current = s
        let t0 = CACurrentMediaTime()
        Task { @MainActor in
            do {
                let shots = try await Capture.captureAll()
                guard current === s else { return }
                let t1 = CACurrentMediaTime()
                s.show(shots)
                // how long a capture takes to appear, for anyone checking speed later
                Log.write(String(format: "capture %d display(s): grab %.0f ms, show %.0f ms",
                                 shots.count, (t1 - t0) * 1000, (CACurrentMediaTime() - t1) * 1000))
            } catch CaptureError.noPermission {
                guard current === s else { return }
                current = nil
                AppDelegate.askForPermission()
            } catch {
                guard current === s else { return }        // a later one took its place
                current = nil
                NSSound.beep()
                Log.write("capture failed: \(error)")
            }
        }
    }

    /// The hidden switch (Prefs.captureCaptureScreen): the screen under the mouse with the capture
    /// screen on it, as it looks, to the Desktop and the clipboard; a notice says so.
    private static func grabCaptureScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        Notice.hide()                                      // the last one's: not in this picture
        Task { @MainActor in
            guard let target = screen ?? NSScreen.screens.first else { NSSound.beep(); return }
            ScrollCapture.current?.inPictures(true)        // the screen as it looks: a scrolling capture too
            let taken = try? await Capture.captureAll(only: target).first
            ScrollCapture.current?.inPictures(false)
            guard let shot = taken else { NSSound.beep(); return }
            let s = target
            let image = shot.image, size = s.frame.size
            Clipboard.copy(image, size: size)
            guard let desk = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { NSSound.beep(); return }
            let url = desk.appendingPathComponent("Fastsnip_capture_screen_\(FileName.stamp()).png")
            do {
                Work.begin()
                defer { Work.end() }
                try await Task.detached(priority: .userInitiated) { try Saver.write(image, size: size, to: url) }.value
                Log.write("capture screen saved: \(url.lastPathComponent)")
                // no click: Finder would open behind the capture screen
                Notice.show(nil, .picture(image), L.t("quickSaved"), QuickCapture.place(of: url), on: s)
            } catch {
                Log.write("capture screen not saved: \(error)")
                NSSound.beep()
            }
        }
    }

    @MainActor
    private func show(_ shots: [DisplayShot]) {
        let mouse = NSEvent.mouseLocation
        // Fastsnip's own menu, open when the shortcut was pressed: it is in the picture already;
        // closed, so the capture screen gets the mouse
        AppDelegate.closeMenu()
        Notice.hide()                                  // one that came up meanwhile: they are above this
        for shot in shots {
            let w = OverlayWindow(shot: shot, session: self)
            windows.append(w)
            w.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)
        if case .editPin(let pin) = mode {
            pinZoom = pin.zoom
            // the screen with the pin: its area is selected, with the toolbar under it
            let c = CGPoint(x: pin.frame.midX, y: pin.frame.midY)
            if let w = windows.first(where: { NSMouseInRect(c, $0.frame, false) }) ?? windows.first {
                w.makeKeyAndOrderFront(nil)
                let f = w.frame
                w.overlay.editPin(pin.image, at: CGRect(x: pin.frame.minX - f.minX, y: f.maxY - pin.frame.maxY,
                                                        width: pin.frame.width, height: pin.frame.height),
                                  pixels: pin.showsPixels)
            }
            return
        }
        let key = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        key?.makeKeyAndOrderFront(nil)
        key?.overlay.mouseAt(key?.overlay.localMouse() ?? .zero)
    }

    /// The scrolling capture's shortcut with the capture screen open: the area chosen goes to it,
    /// or the one chosen next. Not from text recognition or a pin, which are for something else.
    private func goLong() {
        guard mode == .normal else { return }
        if let o = windows.map(\.overlay).first(where: { $0.isEditing }) { o.startLong(); return }
        mode = .long
        for w in windows { w.overlay.needsDisplay = true }
    }

    /// One overlay began editing: the others go quiet.
    func editing(on view: OverlayView) {
        for w in windows where w.overlay !== view { w.overlay.goIdle() }
    }

    /// While the save panel is open the capture screens are away, with all that was drawn: they
    /// come back if nothing was saved. No watchdog meanwhile: nothing covers the screen.
    private(set) var suspended = false
    /// The pin's zoom when its editing began: the pin can be zoomed while the save panel is open.
    private(set) var pinZoom: CGFloat = 1
    func suspend() {
        suspended = true
        Toolbar.closeFloating()
        Watchdog.shared.watch(false)
        for w in windows { w.orderOut(nil) }
    }
    /// `img`, `size`: what `view` holds. If its screen is gone or has another size now, it cannot
    /// go on there: the picture becomes a pin, to save, copy or draw on.
    func resume(_ view: OverlayView, holding img: CGImage, size: CGSize) {
        guard CaptureSession.current === self else { return }
        for w in windows {
            if let s = NSScreen.screens.first(where: { w.belongs(on: Capture.displayID($0), size: $0.frame.size) }) {
                w.overlay.shot.screen = s
                w.setFrame(s.frame, display: false)        // it may be on another side of the others now
            } else if w.overlay === view {
                finish()
                let vis = NSScreen.main?.visibleFrame ?? .zero
                PinWindow.show(img, frame: Self.fitted(size, in: vis))
                return
            } else {
                w.teardown(); w.close()
                windows.removeAll { $0 === w }
            }
        }
        suspended = false
        Watchdog.shared.watch(true)
        for w in windows { w.orderFrontRegardless() }
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
    }

    /// In the middle of `r`, smaller if it has to be.
    static func fitted(_ size: CGSize, in r: CGRect) -> CGRect {
        let k = min(1, r.width / max(size.width, 1), r.height / max(size.height, 1))
        let w = size.width * k, h = size.height * k
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    func finish() {
        Toolbar.closeFloating()                            // the color picker
        for w in windows { w.teardown(); w.orderOut(nil); w.close() }
        windows.removeAll()
        if CaptureSession.current === self { CaptureSession.current = nil }
        CATransaction.flush()
        CaptureSession.releaseMemory()
    }

    /// A capture frees its screen images (tens of MB), which malloc may keep cached for reuse;
    /// Activity Monitor counts that against Fastsnip. Info.plist turns the large-block cache off
    /// (LSEnvironment MallocLargeCache=0); this also hands back what other caches keep.
    static func releaseMemory() {
        for delay in [0.6, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard CaptureSession.current == nil else { return }
                autoreleasepool { CATransaction.flush() }
                malloc_zone_pressure_relief(nil, 0)
            }
        }
    }
}

/// A panel that takes the keyboard without making Fastsnip the active app, so it works the
/// same from a hotkey (when another app is active) as from the menu.
final class OverlayWindow: NSPanel {
    let overlay: OverlayView
    private weak var bgLayer: CALayer?
    private let display: CGDirectDisplayID, size: CGSize
    /// Whether a screen is the one this was made for, as large as it was.
    func belongs(on id: CGDirectDisplayID, size s: CGSize) -> Bool { id == display && s == size }
    /// While choosing an area: above open menus too (theirs is the pop-up menu level), so a menu
    /// open at the shortcut stays in the picture and the live one goes under the capture screen.
    static let selectLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
    /// While editing: just above the menu bar.
    static let editLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    init(shot: DisplayShot, session: CaptureSession) {
        overlay = OverlayView(shot: shot, session: session)
        display = Capture.displayID(shot.screen)
        size = shot.screen.frame.size
        super.init(contentRect: shot.screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        setFrame(shot.screen.frame, display: false)
        level = Self.selectLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none

        let root = NSView(frame: NSRect(origin: .zero, size: shot.screen.frame.size))
        let bg = NSView(frame: root.bounds)
        bg.wantsLayer = true
        bg.layer?.contents = shot.image
        bg.layer?.contentsGravity = .resize
        bg.layer?.magnificationFilter = .nearest
        bgLayer = bg.layer
        bg.autoresizingMask = [.width, .height]
        overlay.frame = root.bounds
        overlay.autoresizingMask = [.width, .height]
        root.addSubview(bg)
        root.addSubview(overlay)
        contentView = root
        makeFirstResponder(overlay)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Releases all screen-sized images, layers, and buffers immediately on close.
    func teardown() {
        overlay.teardown()
        bgLayer?.contents = nil
        makeFirstResponder(nil)
        contentView = nil
    }
}

/// The drawing surface of an overlay: dimming, selection, annotations, magnifier, toolbar.
final class OverlayView: NSView, NSTextViewDelegate {
    enum Phase { case select, edit, idle }
    enum Drag {
        case none, newSelection, move(CGPoint, CGRect), resize(Int, CGRect), draw
        case moveAnnotation(Int, CGPoint, Annotation)     // index, where the drag began, as it was
        case dragHandle(Int, Int, Annotation)             // index, handle, as it was
        case dragRadius(Int, CGPoint, Annotation)          // rect index, drag start, as it was
        case scaleTextBox(Int, CGPoint, CGFloat, CGFloat) // corner, the fixed corner, start height, start width
        case moveTextBox(CGPoint, CGPoint)                // where the drag began, the box's origin then
    }

    static let edgeL = 1, edgeT = 2, edgeR = 4, edgeB = 8

    var shot: DisplayShot
    weak var session: CaptureSession?
    private var phase: Phase = .select {
        // Choosing an area, the capture screen is above open menus (they are in the picture).
        // Once an area is chosen they have closed: every screen (the one editing and the quiet
        // ones) goes down to just above the menu bar, so what Fastsnip opens over them while
        // editing (a question, tooltips, the input method's candidates) shows above them.
        didSet {
            window?.level = phase == .select ? OverlayWindow.selectLevel : OverlayWindow.editLevel
            // the cursor of the old phase goes: the new one's own until the mouse says more
            cursorShown = nil
            window?.invalidateCursorRects(for: self)
        }
    }
    private var drag: Drag = .none
    private var mouse: CGPoint = .zero
    private var downAt: CGPoint = .zero
    private var dragged = false

    private var chain: [CGRect] = []     // windows under the mouse, smallest first, then the screen
    private var chainIndex = 0
    private var hover: CGRect? { chain.isEmpty ? nil : chain[min(chainIndex, chain.count - 1)] }

    private(set) var selection: CGRect = .zero
    /// Any change shows at once, as it happens (a color, an opacity or a size picked while dragging).
    private(set) var annotations: [Annotation] = [] { didSet { needsDisplay = true; refreshLong() } }
    /// Undo and redo keep whole states, so moving, reshaping, recoloring and resizing undo too.
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var pendingUndo: [Annotation]?        // taken on mouse down, kept only if something changes
    private var lastScrollEdit = Date.distantPast
    private var lastNudge = Date.distantPast
    /// The annotation being edited (drawn last, or clicked): it shows handles, the wheel sizes it,
    /// a color recolors it, Delete removes it.
    private var selected: Int? { didSet { if selected != oldValue { marksFaded = false; needsDisplay = true } } }
    private var current: Annotation?
    private var tool: Tool?
    /// The tool whose size is shown and changed: the text being typed, the selected drawing's
    /// tool, or the tool in hand.
    private var widthTool: Tool {
        if textView != nil { return .text }
        if let i = selected, i < annotations.count { return annotations[i].tool }
        return tool ?? .rect
    }
    /// That tool's own opacity, and the color drawn with: the chosen color at that opacity.
    private var opacity: CGFloat {
        get { Prefs.shared.opacity(for: widthTool) }
        set { Prefs.shared.setOpacity(newValue, for: widthTool) }
    }
    /// That tool's own color (opaque; its opacity is added).
    private var baseColor: NSColor {
        get { Prefs.shared.color(for: widthTool) }
        set { Prefs.shared.setColor(newValue, for: widthTool) }
    }
    private var drawColor: NSColor { baseColor.withAlphaComponent(opacity) }

    /// That tool's own size (each tool keeps its own).
    private var width: CGFloat {
        get { Prefs.shared.width(for: widthTool) }
        set { Prefs.shared.setWidth(newValue, for: widthTool) }
    }
    private var mosaicMode = Prefs.shared.mosaicMode
    private var mosaicSolid = Prefs.shared.mosaicSolid
    private var wheel = WheelSteps()             // the wheel, or two fingers on a trackpad, in steps
    private var sizeHUDUntil = Date.distantPast  // the width preview at the mouse
    private var _toolbar: Toolbar?
    /// Created lazily on the screen that actually enters `.edit`, avoiding double AppKit/CoreUI
    /// allocations on multi-display setups and zero toolbar churn when a capture is cancelled.
    var toolbar: Toolbar {
        if let tb = _toolbar { return tb }
        let tb = Toolbar()
        tb.isHidden = true
        addSubview(tb)
        tb.onTool = { [weak self] t in self?.setTool(t) }
        tb.onColor = { [weak self] c, live in self?.pickColor(c, live: live) }
        tb.onWidth = { [weak self] w in self?.pickSize(w) }
        tb.onOpacity = { [weak self] o in self?.pickOpacity(o) }
        tb.onMosaicMode = { [weak self] m in self?.pickMosaicMode(m) }
        tb.onMosaicSolid = { [weak self] on in self?.pickMosaicSolid(on) }
        tb.onLineStyle = { [weak self] s in self?.pickLineStyle(s) }
        tb.onCornerRadius = { [weak self] r in self?.pickCornerRadius(r) }
        tb.onResize = { [weak self] in self?.placeToolbar() }
        tb.onCommand = { [weak self] c in self?.command(c) }
        _toolbar = tb
        return tb
    }
    private var textView: NSTextView?
    private var mosaicCache: [Int: CGImage] = [:]

    /// A pin being edited: its own picture, where it is on this screen, and whether it is zoomed in
    /// far enough to show its pixels. It is drawn on, not the screen's copy of it, which has the
    /// pin's edge, what shows through it or lies over it, and only the screen's pixels.
    private struct PinBase { let image: CGImage, frame: CGRect, pixels: Bool }
    private var pinBase: PinBase?
    private lazy var pinView = DrawView { [weak self] ctx in
        guard let p = self?.pinBase else { return }
        ctx.interpolationQuality = p.pixels ? .none : .high
        ctx.drawFlipped(p.image, in: p.frame)
    }
    /// What is drawn on, and where it is: the screen, or the pin.
    private var baseImage: CGImage { pinBase?.image ?? shot.image }
    private var baseRect: CGRect { pinBase?.frame ?? bounds }
    private var baseScale: CGFloat { pinBase.map { CGFloat($0.image.width) / max(1, $0.frame.width) } ?? shot.scale }

    /// The blocky copy of the screen (or the pin) for squares of `block` points, made once per size.
    private func mosaicImage(_ block: CGFloat) -> CGImage? {
        let px = max(2, Int((block * baseScale).rounded()))
        if let m = mosaicCache[px] { return m }
        let m = baseImage.pixelated(block: px)
        mosaicCache[px] = m
        return m
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(shot: DisplayShot, session: CaptureSession) {
        self.shot = shot
        self.session = session
        super.init(frame: NSRect(origin: .zero, size: shot.screen.frame.size))
        installLayers()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    func localMouse() -> CGPoint {
        guard let w = window else { return .zero }
        return convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    }

    // MARK: highlight animation

    /// The highlight as drawn: it glides to the next window or element instead of jumping.
    private var holeShown: CGRect?
    private var holeFrom = CGRect.zero, holeTo = CGRect.zero
    private var holeStart: CFTimeInterval = 0
    private var holeLink: CADisplayLink?
    private static let holeDuration: CFTimeInterval = 0.14

    private func animateHole(to r: CGRect?) {
        guard let r else { holeShown = nil; stopHoleAnimation(); return }
        guard let cur = holeShown else { holeShown = r; return }     // the first one appears at once
        if r == (holeLink != nil ? holeTo : cur) { return }
        holeFrom = cur
        holeTo = r
        holeStart = CACurrentMediaTime()
        if holeLink == nil {
            // frames only while it moves: about 8 of them, then the link stops
            let link = displayLink(target: self, selector: #selector(stepHole(_:)))
            link.add(to: .main, forMode: .common)
            holeLink = link
        }
    }

    @objc private func stepHole(_ link: CADisplayLink) {
        let t = min(1, (CACurrentMediaTime() - holeStart) / Self.holeDuration)
        let e = 1 - pow(1 - t, 3)                                   // ease out
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * e }
        holeShown = CGRect(x: mix(holeFrom.minX, holeTo.minX), y: mix(holeFrom.minY, holeTo.minY),
                           width: mix(holeFrom.width, holeTo.width), height: mix(holeFrom.height, holeTo.height))
        needsDisplay = true
        if t >= 1 { holeShown = holeTo; stopHoleAnimation() }
    }

    private func stopHoleAnimation() {
        holeLink?.invalidate()
        holeLink = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopHoleAnimation() }   // the link holds the view: let it go with the window
        super.viewWillMove(toWindow: newWindow)
    }

    func goIdle() {
        stopHoleAnimation(); holeShown = nil
        commitText()
        phase = .idle; chain = []; _toolbar?.isHidden = true
        needsDisplay = true
    }

    func teardown() {
        goIdle()
        selected = nil
        _toolbar?.teardown()
        _toolbar = nil
        magnifier.clear()
        shot.releaseSampler()
        mosaicCache.removeAll()
        annotations.removeAll()
        undoStack.removeAll()
        redoStack.removeAll()
        shownAnnotations.removeAll()
        current = nil
        pinBase = nil
    }

    private var screenBounds: CGRect { bounds }

    // MARK: window snapping

    private var elements: [CGRect] = []          // parts of the top window under the mouse, smallest first
    private var lastLookup: CGPoint = CGPoint(x: -1000, y: -1000)

    /// Where the chain was last worked out: a click elsewhere works it out again first.
    private var chainPoint = CGPoint(x: -1, y: -1)
    /// Whether the chain is not for `p` (a click or the wheel right after the mouse came from
    /// another screen, before any move here).
    private func chainStale(at p: CGPoint) -> Bool {
        chain.isEmpty || hypot(p.x - chainPoint.x, p.y - chainPoint.y) > 2
    }

    /// Nothing under the mouse here (it went to another screen): all dimmed, and the parts of a
    /// window looked up again wherever it comes back.
    private func forgetChain() {
        chain = []; elements = []; animateHole(to: nil)
        lastLookup = CGPoint(x: -1000, y: -1000)
    }

    /// What the wheel steps through: the element under the mouse and the elements holding it,
    /// then the window, bigger windows behind it, and the screen.
    private func computeChain(_ p: CGPoint, lookUp: Bool = true) {
        chainPoint = p
        let under = shot.windows.filter { $0.rect.contains(p) }
        var list: [CGRect] = []
        if let top = under.first {
            let tr = top.rect
            let area = tr.width * tr.height
            list += elements.filter { $0.contains(p) && tr.insetBy(dx: -1, dy: -1).contains($0) && $0.width * $0.height < area * 0.97 }
            list.append(tr)
            let bigger = under.dropFirst().map(\.rect).filter { $0.width * $0.height > area && !list.contains($0) }
            list += bigger.sorted { $0.width * $0.height < $1.width * $1.height }
            if lookUp && hypot(p.x - lastLookup.x, p.y - lastLookup.y) >= 2 {
                lastLookup = p
                let o = shot.globalOffset
                ElementFinder.shared.find(at: CGPoint(x: p.x + o.x, y: p.y + o.y), pid: top.pid) { [weak self] rects in
                    // late, the mouse gone to another screen: nothing to light up here
                    guard let self, self.phase == .select, self.mouseIsHere else { return }
                    self.elements = rects.map { $0.offsetBy(dx: -o.x, dy: -o.y) }
                    self.computeChain(self.mouse, lookUp: false)
                    self.needsDisplay = true
                }
            }
        } else {
            elements = []
        }
        if !list.contains(screenBounds) { list.append(screenBounds) }
        if list != chain { chain = list; chainIndex = 0; animateHole(to: hover) }
    }

    func mouseAt(_ p: CGPoint) {
        // Mouse moves go to the key window: just after the mouse went to another screen, until
        // that one's capture screen is key, they still come here, from outside. Not ours.
        guard bounds.contains(p) else {
            if phase == .select, case .none = drag { forgetChain() }
            hasMouse = false
            needsDisplay = true
            return
        }
        mouse = p
        hasMouse = true
        if phase == .select { computeChain(p); needsDisplay = true }   // the highlight and the magnifier follow
        else if Date() < sizeHUDUntil { needsDisplay = true }           // the size preview follows
    }

    // MARK: mouse

    override func mouseEntered(with event: NSEvent) {
        if phase == .idle { return }
        // not while a selection is being dragged on another screen (it keeps the mouse till let go)
        let busy = session?.windows.contains { $0.overlay !== self && !$0.overlay.drag.isIdle } ?? false
        if window?.isKeyWindow == false, drag.isIdle, !busy { window?.makeKey(); window?.makeFirstResponder(self) }
        needsDisplay = true
        // the screen the mouse came from redraws too (dimmed), even if its own exit was missed
        for w in session?.windows ?? [] where w.overlay !== self { w.overlay.needsDisplay = true }
    }

    /// Off to another screen: the magnifier goes (it comes back on the screen the mouse is on),
    /// and while choosing an area nothing here is under the mouse any more: all of it dimmed.
    override func mouseExited(with event: NSEvent) {
        if phase == .select, case .none = drag { forgetChain() }
        if drag.isIdle { hasMouse = false }
        needsDisplay = true
    }

    /// `mouse` is where the mouse is on this screen: it moved here since it came. Until then (and
    /// while another screen drags a selection, keeping the mouse moves) there is no magnifier.
    private var hasMouse = false

    /// Whether the mouse is on this screen.
    private var mouseIsHere: Bool {
        guard let w = window else { return false }
        return NSMouseInRect(NSEvent.mouseLocation, w.frame, false)
    }

    /// Away from the selected drawing or the text being typed, their marks fade: the screen is
    /// calmer, yet they stay selected / being typed, so the toolbar (color, size), Delete and the
    /// arrow keys still act on them. Over the toolbar the marks stay full, as what it will change.
    private var marksFaded = false

    private func fadeMarks(for p: CGPoint) {
        guard phase == .edit, drag.isIdle else { return }
        func distance(_ r: CGRect) -> CGFloat {
            hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
        }
        let target = textView?.frame ?? selected.flatMap { $0 < annotations.count ? annotations[$0].bounds : nil }
        let overToolbar = _toolbar.map { !$0.isHidden && $0.frame.insetBy(dx: -8, dy: -8).contains(p) } ?? false
        let away = target.map { distance($0) > 24 } ?? false && !overToolbar
        guard away != marksFaded else { return }
        marksFaded = away
        (textView as? TextBox)?.setFaded(away)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        fadeMarks(for: p)
        if window?.isKeyWindow == false && phase != .idle { window?.makeKey() }
        mouseAt(p)
        updateCursor(p)
    }

    /// The cursor for `p`, held by a cursor rect over the whole capture screen: moving views (the
    /// magnifier, the size preview) make macOS redo cursor rects, and with none of our own it put
    /// the arrow back between two mouse moves, so the cursor flickered.
    private func updateCursor(_ p: CGPoint) {
        let c = cursor(at: p)
        c.set()
        if c !== cursorShown {
            cursorShown = c
            window?.invalidateCursorRects(for: self)
        }
    }
    private var cursorShown: NSCursor?

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: cursorShown ?? (phase == .select ? Cursors.cross : .arrow))
    }

    private func cursor(at p: CGPoint) -> NSCursor {
        switch phase {
        case .select: return Cursors.cross
        case .idle: return .arrow
        case .edit:
            if let tb = _toolbar, !tb.isHidden, tb.frame.contains(p) { return .arrow }
            let handle = annotationHandle(at: p)
            let e = handle == nil ? edges(at: p) : 0
            if let tv = textView as? TextBox, let c = tv.corner(near: p) {
                return c % 2 == 0 ? Cursors.resizeNWSE : Cursors.resizeNESW
            } else if let tv = textView as? TextBox, tv.onEdge(p) {
                return Cursors.move
            } else if radiusHandleAt(p) != nil {
                return Cursors.resizeNESW
            } else if let (i, h) = handle {
                // the ends of a line move freely; a box corner resizes along its diagonal
                let a = annotations[i]
                if a.tool == .line || a.tool == .arrow { return Cursors.move }
                return h % 2 == 0 ? Cursors.resizeNWSE : Cursors.resizeNESW
            } else if e != 0 {
                if e == Self.edgeL || e == Self.edgeR { return .resizeLeftRight }
                if e == Self.edgeT || e == Self.edgeB { return .resizeUpDown }
                if e == Self.edgeL | Self.edgeT || e == Self.edgeR | Self.edgeB { return Cursors.resizeNWSE }
                return Cursors.resizeNESW
            } else if annotationIndex(at: p) != nil {
                return Cursors.move                        // a drawing: drag to move it
            } else if let t = tool {
                return t == .text ? .iBeam : Cursors.cross
            } else if selection.contains(p) {
                return Cursors.move                        // the capture area: drag to move it
            }
            return .arrow
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = clamp(convert(event.locationInWindow, from: nil))
        downAt = p; dragged = false; mouse = p; hasMouse = true
        switch phase {
        case .idle: return
        case .select:
            // just come from another screen, no move seen here yet: what is under the mouse first
            if chainStale(at: p) { computeChain(p, lookUp: false) }
            drag = .newSelection
        case .edit:
            if let tv = textView as? TextBox, let c = tv.corner(near: p) {
                let corners = TextBox.corners(tv.frame)
                drag = .scaleTextBox(c, corners[(c + 2) % 4], tv.frame.height, width)
                return
            }
            if let tv = textView as? TextBox, tv.onEdge(p) {
                drag = .moveTextBox(p, tv.frame.origin)
                return
            }
            if textView != nil { commitText(); if tool == .text { drag = .none; return } }
            pendingUndo = annotations
            if let i = radiusHandleAt(p) {
                drag = .dragRadius(i, p, annotations[i])
                return
            }
            if let (i, h) = annotationHandle(at: p) {
                drag = .dragHandle(i, h, annotations[i])
                return
            }
            if let i = annotationIndex(at: p) {
                if event.clickCount == 2 && annotations[i].tool == .text { editText(i); return }
                select(i)
                drag = .moveAnnotation(i, p, annotations[i])
                return
            }
            selected = nil
            let e = edges(at: p)
            if e != 0 {
                drag = .resize(e, selection); toolbar.isHidden = true
            } else if let t = tool, selection.insetBy(dx: -2, dy: -2).contains(p) {
                switch t {
                case .text:
                    beginText(at: p)
                    drag = .none
                case .number:
                    let n = (annotations.filter { $0.tool == .number }.map(\.number).max() ?? 0) + 1
                    push(Annotation(tool: .number, color: drawColor, width: width, points: [p], number: n))
                    drag = .none
                default:
                    current = Annotation(tool: t, color: drawColor, width: width, mosaicMode: mosaicMode, solid: mosaicSolid,
                                         lineStyle: t.hasLineStyle ? Prefs.shared.lineStyle(for: t) : .solid,
                                         cornerRadius: t == .rect ? Prefs.shared.rectRadius : 0, points: [p, p])
                    if current?.isStrokeLike == true { current?.points = [p] }
                    drag = .draw
                }
            } else if tool == nil && selection.contains(p) {
                if event.clickCount == 2 { command(.ok); return }
                drag = .move(p, selection); toolbar.isHidden = true
            } else {
                drag = .none
            }
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = clamp(convert(event.locationInWindow, from: nil))
        mouse = p
        if hypot(p.x - downAt.x, p.y - downAt.y) > 3 { dragged = true }
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case .newSelection:
            if dragged { selection = CGRect(downAt, p) }
        case .move(let start, let orig):
            let r = orig.offsetBy(dx: p.x - start.x, dy: p.y - start.y)
            selection = keepInBase(r)
        case .resize(let e, let orig):
            let p = clamp(p, to: baseRect)                 // a pin: a part of it, nothing beside it
            var x0 = orig.minX, y0 = orig.minY, x1 = orig.maxX, y1 = orig.maxY
            if e & Self.edgeL != 0 { x0 = p.x }
            if e & Self.edgeR != 0 { x1 = p.x }
            if e & Self.edgeT != 0 { y0 = p.y }
            if e & Self.edgeB != 0 { y1 = p.y }
            selection = CGRect(CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1))
        case .draw:
            guard var a = current else { break }
            let q = clamp(p, to: selection)
            if a.isStrokeLike {
                if let last = a.points.last, hypot(q.x - last.x, q.y - last.y) >= 1 { a.points.append(q) }
            } else {
                a.points[1] = shift ? constrain(a.points[0], q, a.tool) : q
            }
            current = a
        case .moveTextBox(let start, let origin):
            if let tv = textView {
                let f = CGRect(origin: origin, size: tv.frame.size)
                let x = min(max(origin.x + p.x - start.x, selection.minX), max(selection.minX, selection.maxX - f.width))
                let y = min(max(origin.y + p.y - start.y, selection.minY), max(selection.minY, selection.maxY - f.height))
                tv.setFrameOrigin(CGPoint(x: snap(x), y: snap(y)))
            }
        case .scaleTextBox(let c, let fixed, let h0, let w0):
            guard let tv = textView else { break }
            let inset = TextBox.inset.height * 2
            let scale = max(8, abs(p.y - fixed.y) - inset) / max(1, h0 - inset)
            let font = Annotation.fontSize(for: w0) * scale
            let w = min(max(((font - 9) / 2.6).rounded(), Palette.widthRange.lowerBound), Annotation.maxWidth(.text))
            if w != width { setWidth(w, preview: true) }       // restyles and resizes the box
            // keep the opposite corner where it was
            let f = tv.frame
            let x = (c == 1 || c == 2) ? fixed.x : fixed.x - f.width
            let y = (c == 2 || c == 3) ? fixed.y : fixed.y - f.height
            tv.setFrameOrigin(CGPoint(x: snap(x), y: snap(y)))
        case .moveAnnotation(let i, let start, let orig):
            guard i < annotations.count else { break }
            keepUndo()
            var a = orig
            let d = keepInside(orig.bounds, dx: p.x - start.x, dy: p.y - start.y)
            a.offset(d.dx, d.dy)
            annotations[i] = a
        case .dragHandle(let i, let h, let orig):
            guard i < annotations.count else { break }
            keepUndo()
            var a = orig
            let q = clamp(p, to: selection)
            let others = orig.handlePoints
            if orig.tool == .number {
                a.scaleNumber(corner: h, to: q, from: orig)  // a corner of a number scales it
                width = a.width
                toolbar.setWidth(a.width)
            } else if orig.isStrokeLike {
                a.scaleStroke(corner: h, to: q, from: orig)  // a corner of a freehand stroke scales it
            } else if orig.tool == .text {
                a.scaleText(corner: h, to: q, from: orig)   // a corner of a text scales it
                width = a.width
                toolbar.setWidth(a.width)
            } else if shift, others.count == 2 { a.moveHandle(h, to: constrain(others[1 - h], q, a.tool)) }
            else if orig.boxPad > 0 {
                let pad = orig.boxPad
                let right = h == 1 || h == 2, down = h == 2 || h == 3
                a.moveHandle(h, to: CGPoint(x: q.x - (right ? pad : -pad), y: q.y - (down ? pad : -pad)))
            }
            else { a.moveHandle(h, to: q) }
            annotations[i] = a
        case .dragRadius(let i, let start, let orig):
            guard i < annotations.count else { break }
            keepUndo()
            var a = orig
            a.adjustCornerRadius(from: orig, start: start, to: p)
            annotations[i] = a
            Prefs.shared.rectRadius = a.cornerRadius
            toolbar.setCornerRadius(a.cornerRadius, notify: false)
            showRadiusHUD()
        case .none: break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let d = drag
        drag = .none
        switch d {
        case .newSelection:
            if !dragged || selection.width < 2 || selection.height < 2 { selection = hover ?? bounds }
            selection = selection.integral.intersection(bounds)
            enterEdit()
        case .move, .resize:
            if selection.width < 2 || selection.height < 2 { selection = selection.insetBy(dx: -1, dy: -1) }
            placeToolbar()
        case .draw:
            if let a = current {
                let ok = a.isStrokeLike ? true : hypot(a.points[0].x - a.points[1].x, a.points[0].y - a.points[1].y) > 2
                if ok { push(a) }
            }
            current = nil
        case .scaleTextBox, .moveTextBox:
            window?.makeFirstResponder(textView)                // back to typing
        case .moveAnnotation, .dragHandle, .dragRadius, .none: break
        }
        pendingUndo = nil
        updateCursor(convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    /// One level back, as Esc and right-click do: end typing, let go of the selected drawing,
    /// put the tool down. False when there is nothing left to undo that way.
    private func stepBack() -> Bool {
        if textView != nil { commitText(); return true }
        if selected != nil { selected = nil; return true }
        if tool != nil { toolbar.select(nil); return true }
        return false
    }

    override func rightMouseDown(with event: NSEvent) {
        switch phase {
        case .edit:
            if stepBack() { return }
            if pinBase != nil { session?.finish(); return }     // a pin has no other area to choose
            // nothing selected, no tool: back to choosing an area; what was drawn is dropped
            commitText()
            annotations.removeAll(); undoStack.removeAll(); redoStack.removeAll(); current = nil; selected = nil
            phase = .select; toolbar.isHidden = true; toolbar.select(nil)
            holeShown = nil; chain = []
            mouseAt(convert(event.locationInWindow, from: nil))
        default:
            session?.finish()
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        if phase == .edit { command(.pin) }
        else if phase == .select {
            let p = convert(event.locationInWindow, from: nil)
            if chainStale(at: p) { mouseAt(p) }
            if let h = hover { selection = h; enterEdit(); command(.pin) }
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if phase == .edit, selected != nil || tool != nil {
            // ⌥ + wheel: opacity; ⇧ + wheel: rect corner radius; wheel: size
            if event.modifierFlags.contains(.option) { scrollOpacity(event) }
            else if event.modifierFlags.contains(.shift), (selected.map { annotations[$0].tool == .rect } ?? (tool == .rect)) {
                scrollCornerRadius(event)
            } else { scrollWidth(event) }
            return
        }
        guard phase == .select else { return }
        // the wheel right after coming here: the mouse taken as if it had moved (magnifier too)
        if mouseIsHere, chainStale(at: localMouse()) { mouseAt(localMouse()) }
        guard !chain.isEmpty else { return }
        // a wheel notch is one step; on a trackpad a step takes a deliberate swipe
        let steps = wheel.steps(event, every: 30)
        guard steps != 0 else { return }
        chainIndex = min(max(chainIndex + steps, 0), chain.count - 1)
        animateHole(to: hover)
        needsDisplay = true
    }

    /// With a tool, the wheel (or two fingers up / down on a trackpad) sets its width: border,
    /// line, arrow, text and number size, mosaic squares. Up makes it bigger, whichever way the
    /// system's scrolling direction is set.
    private func scrollWidth(_ e: NSEvent) {
        let steps = wheel.steps(e, every: 8)
        guard steps != 0 else { return }
        // the selected annotation, else the tool's next drawing
        let target: Annotation? = selected.map { annotations[$0] }
        if let a = target, !a.hasWidth { return }
        if target == nil, let t = tool, t == .mosaic && mosaicMode != .brush { return }
        let t = target?.tool ?? tool ?? .rect
        var w = target?.width ?? width
        for _ in 0..<abs(steps) {
            let step: CGFloat = w >= 10 ? 2 : 1          // finer when thin
            w += steps > 0 ? step : -step
        }
        w = min(max(w.rounded(), Palette.widthRange.lowerBound), Annotation.maxWidth(t))
        if let i = selected {
            // one undo step per gesture: a pause of half a second starts a new one
            if Date().timeIntervalSince(lastScrollEdit) > 0.5 { saveUndo() }
            lastScrollEdit = Date()
            annotations[i].width = w
        }
        setWidth(w, preview: true)
    }

    private func scrollOpacity(_ e: NSEvent) {
        let steps = wheel.steps(e, every: 8)
        guard steps != 0 else { return }
        if let k = selected, !annotations[k].hasColor { return }
        if selected == nil, tool == .mosaic, !mosaicSolid { return }
        let base = selected.map { annotations[$0].color.alphaComponent } ?? opacity
        let o = min(1, max(0.1, ((base + CGFloat(steps) * 0.05) * 20).rounded() / 20))
        pickOpacity(o)
        toolbar.setOpacity(o)
        hudOpacity = true
        hudRadius = false
        sizeHUDUntil = Date().addingTimeInterval(0.9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in self?.needsDisplay = true }
        needsDisplay = true
    }

    /// The preview shows the opacity (⌥ + wheel) or corner radius (⇧ + wheel) rather than the size.
    private var hudOpacity = false
    private var hudRadius = false

    private func showRadiusHUD() {
        hudOpacity = false
        hudRadius = true
        sizeHUDUntil = Date().addingTimeInterval(0.9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in self?.needsDisplay = true }
    }

    private func scrollCornerRadius(_ e: NSEvent) {
        let steps = wheel.steps(e, every: 8)
        guard steps != 0 else { return }
        let base = selected.map { annotations[$0].cornerRadius } ?? Prefs.shared.rectRadius
        var r = base
        for _ in 0..<abs(steps) {
            let step: CGFloat = r >= 12 ? 2 : 1
            r += steps > 0 ? step : -step
        }
        r = min(Annotation.maxCornerRadius, max(0, r.rounded()))
        pickCornerRadius(r)
        toolbar.setCornerRadius(r, notify: false)
        showRadiusHUD()
        needsDisplay = true
    }

    private func setWidth(_ w: CGFloat, preview: Bool) {
        hudOpacity = false
        hudRadius = false
        width = w
        toolbar.setWidth(w)
        restyleText()
        if preview {
            sizeHUDUntil = Date().addingTimeInterval(0.9)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in self?.needsDisplay = true }
        }
        needsDisplay = true
    }

    /// The width preview: what the tool will draw, at the mouse, with its size in pixels.
    private func drawSizeHUD(_ ctx: CGContext) {
        guard phase == .edit, Date() < sizeHUDUntil,
              let t = selected.map({ annotations[$0].tool }) ?? tool else { return }
        let c = selected.map { annotations[$0].color } ?? drawColor
        let d: CGFloat
        switch t {
        case .text: d = Annotation.fontSize(for: width)
        case .number: d = Annotation.numberRadius(width) * 2
        case .marker: d = width * 4
        case .mosaic: d = Annotation.brushWidth(width)
        default: d = width
        }
        if hudOpacity {
            let label = "\(Int(((selected.map { annotations[$0].color.alphaComponent } ?? opacity) * 100).rounded()))%"
            if let anchor = drawingBeingSized() { drawHUDLabel(label, below: anchor, centerX: anchor.midX) }
            else { drawHUDLabel(label, below: CGRect(x: mouse.x, y: mouse.y, width: 0, height: 0)) }
            return
        }
        if hudRadius {
            let r = selected.map { annotations[$0].cornerRadius } ?? Prefs.shared.rectRadius
            let label = "R \(Int(r.rounded()))"
            if let anchor = drawingBeingSized() { drawHUDLabel(label, below: anchor, centerX: anchor.midX) }
            else { drawHUDLabel(label, below: CGRect(x: mouse.x, y: mouse.y, width: 0, height: 0)) }
            return
        }
        // an existing drawing shows its new size itself: only the number, under it
        if let anchor = drawingBeingSized() {
            let label = t == .text ? "\(Int(d.rounded())) pt" : "\(Int(d.rounded())) px"
            drawHUDLabel(label, below: anchor, centerX: anchor.midX)
            return
        }
        let r = CGRect(x: mouse.x - d / 2, y: mouse.y - d / 2, width: d, height: d)
        if t == .text {
            // the text tool before typing: a sample at its size and color
            let sample = NSAttributedString(string: "Aa", attributes: Annotation.textAttributes(color: c, size: d))
            let sz = sample.size()
            let box = CGRect(x: mouse.x - sz.width / 2 - 6, y: mouse.y - sz.height / 2 - 2, width: sz.width + 12, height: sz.height + 4)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
            sample.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 2))
            drawHUDLabel("\(Int(d.rounded())) pt", below: box)
            return
        }
        ctx.saveGState()
        if t == .mosaic && !(selected.map { annotations[$0].solid } ?? mosaicSolid) {
            ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(1.5)
            ctx.setShadow(offset: .zero, blur: 2, color: NSColor.black.withAlphaComponent(0.6).cgColor)
            ctx.stroke(r)
        } else {
            ctx.setFillColor(c.cgColor)
            ctx.setShadow(offset: .zero, blur: 3, color: NSColor.black.withAlphaComponent(0.5).cgColor)
            ctx.fillEllipse(in: r)
        }
        ctx.restoreGState()
        drawHUDLabel("\(Int(width)) px", below: r)
    }

    /// The drawing whose size is changing: the text being typed, or the selected drawing.
    private func drawingBeingSized() -> CGRect? {
        if let tv = textView { return tv.frame }
        if let i = selected, i < annotations.count {
            return annotations[i].bounds.insetBy(dx: -Annotation.textPad, dy: -Annotation.textPad)
        }
        return nil
    }

    private func drawHUDLabel(_ label: String, below r: CGRect, centerX: CGFloat? = nil) {
        let str = NSAttributedString(string: label, attributes: Badge.attributes)
        let sz = str.size()
        let cx = centerX ?? mouse.x
        let box = CGRect(x: cx - sz.width / 2 - Badge.padX, y: r.maxY + 6,
                         width: sz.width + Badge.padX * 2, height: sz.height + Badge.padY * 2)
        Badge.background.setFill()
        NSBezierPath(roundedRect: box, xRadius: Badge.radius, yRadius: Badge.radius).fill()
        str.draw(at: CGPoint(x: box.minX + Badge.padX, y: box.minY + Badge.padY))
    }

    // MARK: keys

    override func keyDown(with e: NSEvent) {
        // Choosing an area, keys are for the screen with the mouse. Just after it went to another
        // screen this one may still be key: hand the key over (else the arrows would pull the
        // mouse back here, C copy a color from here, Return take what was lit here).
        if phase == .select, drag.isIdle, !mouseIsHere,
           let o = session?.windows.map(\.overlay).first(where: { $0 !== self && $0.mouseIsHere }), o.phase == .select {
            o.window?.makeKey(); o.window?.makeFirstResponder(o)
            o.mouseAt(o.localMouse())
            o.keyDown(with: e)
            return
        }
        // Not in the middle of a drag, but for Esc: with a drawing deleted (or an undo) under it, the
        // drag would go on with whichever drawing has that place now, and overwrite it.
        if phase == .edit, !drag.isIdle, e.keyCode != 0x35 { return }
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = f.contains(.command), shift = f.contains(.shift)
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch Int(e.keyCode) {
        case 0x35: // Esc: one level back (selection, then tool), then cancel
            if stepBack() { return }
            session?.finish()
            return
        case 0x33, 0x75: // Delete, Forward Delete: remove the selected annotation
            if let i = selected { saveUndo(); annotations.remove(at: i); selected = nil; needsDisplay = true }
            return
        case 0x24, 0x4C: // Return, Enter
            if phase == .select, let h = hover { selection = h; enterEdit(after: false) }
            if phase == .edit { command(session?.mode == .long ? .long : .ok) }
            return
        case 0x7B: nudge(-1, 0, shift); return
        case 0x7C: nudge(1, 0, shift); return
        case 0x7E: nudge(0, -1, shift); return
        case 0x7D: nudge(0, 1, shift); return
        default: break
        }
        if cmd {
            switch (Int(e.keyCode), chars) {
            case (0x06, _), (_, "z"): shift ? command(.redo) : command(.undo)
            case (0x01, _), (_, "s"): command(.save)
            case (0x11, _), (_, "t"): command(.pin)
            case (0x1F, _), (_, "o"): command(.ocr)
            case (0x08, _), (_, "c"): shift ? command(.ocrCopy) : command(.ok)
            case (0x25, _), (_, "l"): command(.long)
            case (0x0C, _), (0x0D, _), (_, "q"), (_, "w"): session?.finish()
            default: break
            }
            return
        }
        switch (Int(e.keyCode), chars) {
        case (0x0D, _), (_, "w"): nudge(0, -1, shift)
        case (0x00, _), (_, "a"): nudge(-1, 0, shift)
        case (0x01, _), (_, "s"): nudge(0, 1, shift)
        case (0x02, _), (_, "d"): nudge(1, 0, shift)
        case (0x08, _) where phase == .select, (_, "c") where phase == .select:
            if let c = pixelColor(at: mouse) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(c.hexString, forType: .string)
                Notice.show(.color, .color(c), L.t("colorCopied"), c.hexString, on: shot.screen)
            }
        default: break
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if textView != nil { return super.performKeyEquivalent(with: event) }
        if event.modifierFlags.contains(.command), window?.firstResponder === self { keyDown(with: event); return true }
        return super.performKeyEquivalent(with: event)
    }

    /// Arrow keys and W A S D: the cursor while choosing; while editing, the selected drawing,
    /// or else the capture area. Shift: ten pixels.
    private func nudge(_ dx: CGFloat, _ dy: CGFloat, _ ten: Bool) {
        let k: CGFloat = (ten ? 10 : 1) / shot.scale
        if phase == .select {
            let p = clamp(CGPoint(x: mouse.x + dx * k, y: mouse.y + dy * k))
            let f = shot.screen.frame
            let primaryH = NSScreen.screens.first?.frame.height ?? f.height
            CGWarpMouseCursorPosition(CGPoint(x: f.minX + p.x, y: primaryH - f.maxY + p.y))
            mouseAt(p)
        } else if phase == .edit, let i = selected, i < annotations.count {
            // the selected drawing moves; a burst of presses is one undo step
            if Date().timeIntervalSince(lastNudge) > 0.6 { saveUndo() }
            lastNudge = Date()
            let d = keepInside(annotations[i].bounds, dx: dx * k, dy: dy * k)
            annotations[i].offset(d.dx, d.dy)
            needsDisplay = true
        } else if phase == .edit {
            selection = keepInBase(selection.offsetBy(dx: dx * k, dy: dy * k))
            placeToolbar()
            needsDisplay = true
        }
    }

    // MARK: editing

    private func enterEdit(after act: Bool = true) {
        stopHoleAnimation()
        phase = .edit
        session?.editing(on: self)
        toolbar.isHidden = false
        toolbar.setEnabled(.undo, false); toolbar.setEnabled(.redo, false)
        refreshLong()
        placeToolbar()
        needsDisplay = true
        if mouseIsHere { updateCursor(localMouse()) }        // Return or a pin: no mouse move yet
        guard act, let mode = session?.mode else { return }
        if mode == .long { command(.long) } else if mode == .ocr { command(.ocr) } else if mode == .ocrCopy { command(.ocrCopy) }
    }

    private func setTool(_ t: Tool?) {
        commitText()
        if let i = selected, i >= annotations.count || annotations[i].tool != t { selected = nil }
        tool = t
        toolbar.setWidth(width)                       // this tool's own size
        toolbar.setOpacity(opacity)                   // and opacity
        toolbar.setColor(baseColor)                   // and color
        if let t, t.hasLineStyle { toolbar.setLineStyle(Prefs.shared.lineStyle(for: t), notify: false) }   // and line style
        if t == .rect { toolbar.setCornerRadius(Prefs.shared.rectRadius, notify: false) }
        placeToolbar()
        updateCursor(mouse)
    }

    /// Adds a new annotation and selects it, so the wheel or a color can still change it.
    private func push(_ a: Annotation) {
        saveUndo()
        annotations.append(a)
        selected = annotations.count - 1
    }

    private func saveUndo() {
        undoStack.append(annotations)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        refreshUndo()
    }

    /// The state from mouse down becomes an undo step at the first real change of a drag.
    private func keepUndo() {
        guard let s = pendingUndo else { return }
        pendingUndo = nil
        undoStack.append(s)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        refreshUndo()
    }

    /// The scrolling capture keeps no drawings (it is a new picture, made as the page scrolls):
    /// off while there are some, and when editing a pin, saying why.
    private func refreshLong() {
        guard let tb = _toolbar else { return }
        var pin = false
        if case .editPin = session?.mode { pin = true }
        let on = annotations.isEmpty && !pin
        tb.setEnabled(.long, on)
        tb.setTip(.long, L.t(pin ? "longNoPin" : annotations.isEmpty ? "long" : "longNoDrawings"))
    }

    private func refreshUndo() {
        guard let tb = _toolbar else { return }
        tb.setEnabled(.undo, !undoStack.isEmpty)
        tb.setEnabled(.redo, !redoStack.isEmpty)
    }

    /// Opens straight on a pin: its picture where it is, all of it selected, with the toolbar.
    func editPin(_ img: CGImage, at r: CGRect, pixels: Bool) {
        let f = snap(r)
        pinBase = PinBase(image: img, frame: f, pixels: pixels)
        selection = f
        pinView.frame = f.intersection(bounds)
        pinView.isHidden = false
        addSubview(pinView, positioned: .below, relativeTo: shapes)
        enterEdit(after: false)
    }

    /// The capture area moved: still on the screen, or on the pin.
    private func keepInBase(_ r: CGRect) -> CGRect {
        let b = baseRect
        return CGRect(x: min(max(b.minX, r.minX), b.maxX - r.width), y: min(max(b.minY, r.minY), b.maxY - r.height),
                      width: r.width, height: r.height)
    }

    /// A move limited so the drawing's middle stays in the capture area: outside it would be
    /// clipped away, out of reach and out of the result.
    private func keepInside(_ b: CGRect, dx: CGFloat, dy: CGFloat) -> CGVector {
        let cx = min(max(b.midX + dx, selection.minX), selection.maxX)
        let cy = min(max(b.midY + dy, selection.minY), selection.maxY)
        return CGVector(dx: cx - b.midX, dy: cy - b.midY)
    }

    // MARK: editing annotations

    /// The topmost drawing a click at `p` picks. With a tool, only drawings of that tool are
    /// picked (to adjust them); others are drawn over, so an arrow can start on a box.
    private func annotationIndex(at p: CGPoint) -> Int? {
        guard phase == .edit, drag.isIdle else { return nil }
        // a selected drawing moves from anywhere in its dashed box (a thin line or a border alone
        // is hard to catch), a tool in hand or not; something new starts outside the box.
        // Lines and arrows excepted: the box of a slanted line is mostly empty space.
        if let i = selected, i < annotations.count, annotations[i].tool != .line, annotations[i].tool != .arrow,
           annotations[i].bounds.insetBy(dx: -Annotation.textPad, dy: -Annotation.textPad).contains(p) {
            return i
        }
        return annotations.indices.reversed().first { (tool == nil || annotations[$0].tool == tool) && annotations[$0].hit(p) }
    }

    /// The inner top-right corner-radius handle of a selected rectangle under `p`.
    private func radiusHandleAt(_ p: CGPoint) -> Int? {
        guard phase == .edit, let i = selected, i < annotations.count,
              let rh = annotations[i].radiusHandle, hypot(rh.x - p.x, rh.y - p.y) <= 10 else { return nil }
        return i
    }

    /// An end or a corner of the selected annotation under `p`.
    private func annotationHandle(at p: CGPoint) -> (Int, Int)? {
        guard phase == .edit, let i = selected, i < annotations.count else { return nil }
        guard let h = grabPoints(annotations[i]).firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) <= 7 }) else { return nil }
        return (i, h)
    }

    /// What can be dragged on a selected annotation: the ends or corners of a shape, the corners of a text.
    private func grabPoints(_ a: Annotation) -> [CGPoint] {
        a.tool == .rect || a.tool == .ellipse ? a.boxHandles : a.scaleHandles.isEmpty ? a.handlePoints : a.scaleHandles
    }

    /// Selects annotation `i` and shows its settings: its tool, color, size and mosaic mode.
    private func select(_ i: Int) {
        let a = annotations[i]
        if toolbar.tool != a.tool { toolbar.select(a.tool) }
        selected = i
        width = a.width
        toolbar.setWidth(a.width)
        if a.tool == .mosaic {
            mosaicMode = a.mosaicMode
            mosaicSolid = a.solid
            toolbar.setMosaicMode(a.mosaicMode, notify: false)
            toolbar.setMosaicSolid(a.solid, notify: false)
        }
        if a.hasColor {
            baseColor = a.color.withAlphaComponent(1)
            toolbar.setColor(baseColor)
        }
        if a.tool.hasLineStyle { toolbar.setLineStyle(a.lineStyle, notify: false) }
        if a.tool == .rect { toolbar.setCornerRadius(a.cornerRadius, notify: false) }
        if a.hasColor {
            opacity = a.color.alphaComponent
            toolbar.setOpacity(a.color.alphaComponent)
        }
    }

    /// A color from the palette, or (`live`) from the color picker as it moves: one undo step for
    /// a pause of half a second.
    private func pickColor(_ c: NSColor, live: Bool = false) {
        baseColor = c
        // typing: the selected characters and what comes next, nothing else
        if textView != nil { restyleText(recolor: true); return }
        guard let k = selected else { return }
        var a = annotations[k]
        if a.tool == .mosaic { a.solid = true }              // a hide box or stroke: now in this color
        if !live || Date().timeIntervalSince(lastScrollEdit) > 0.5 { saveUndo() }
        if live { lastScrollEdit = Date() }
        a.color = c.withAlphaComponent(a.color.alphaComponent)
        a.colorRuns = []                                     // a selected text: all of it
        annotations[k] = a
    }

    /// The opacity slider: for the next drawing, the selected one (one drag, one undo step), or
    /// the selected characters / next text while typing.
    private func pickOpacity(_ o: CGFloat) {
        opacity = o
        if textView != nil { restyleText(realpha: true); return }
        guard let k = selected, annotations[k].hasColor else { return }
        if Date().timeIntervalSince(lastScrollEdit) > 0.5 { saveUndo() }
        lastScrollEdit = Date()
        annotations[k].color = annotations[k].color.withAlphaComponent(o)
        annotations[k].colorRuns = annotations[k].colorRuns.map {
            Annotation.ColorRun(location: $0.location, length: $0.length, color: $0.color.withAlphaComponent(o))
        }
    }

    /// The size slider: like the wheel, for the selected drawing too; one drag is one undo step.
    private func pickSize(_ w: CGFloat) {
        if let k = selected, annotations[k].hasWidth {
            let v = min(w, Annotation.maxWidth(annotations[k].tool))
            if annotations[k].width != v {
                if Date().timeIntervalSince(lastScrollEdit) > 0.5 { saveUndo() }
                lastScrollEdit = Date()
                annotations[k].width = v
            }
        }
        setWidth(w, preview: false)
    }

    /// A line style: for this tool's next drawings, and the selected one (one undo step).
    private func pickLineStyle(_ s: LineStyle) {
        Prefs.shared.setLineStyle(s, for: widthTool)
        guard let k = selected, annotations[k].tool.hasLineStyle, annotations[k].lineStyle != s else { return }
        saveUndo()
        annotations[k].lineStyle = s
    }

    /// Rectangle corner radius: remembered for next rectangles and applied to the selected one.
    private func pickCornerRadius(_ r: CGFloat) {
        Prefs.shared.rectRadius = r
        guard let k = selected, annotations[k].tool == .rect, annotations[k].cornerRadius != r else { return }
        if Date().timeIntervalSince(lastScrollEdit) > 0.5 { saveUndo() }
        lastScrollEdit = Date()
        annotations[k].cornerRadius = r
        needsDisplay = true
    }

    /// Box or brush, for the next hide (a drawn box cannot become a stroke): lets go of a selected one.
    private func pickMosaicMode(_ m: MosaicMode) {
        mosaicMode = m
        if let k = selected, annotations[k].tool == .mosaic, annotations[k].mosaicMode != m { selected = nil }
    }

    /// Mosaic or color: for the next hide, and for a selected one.
    private func pickMosaicSolid(_ on: Bool) {
        mosaicSolid = on
        guard let k = selected, annotations[k].tool == .mosaic, annotations[k].solid != on else { return }
        saveUndo()
        annotations[k].solid = on
        if on { annotations[k].color = drawColor }
    }

    /// The text being typed replaces one that was there (double-click): its undo step is
    /// taken already, so committing it adds none.
    private var reeditingText = false

    /// Double-click on a text: edit it again, where it is, with its color and size.
    private func editText(_ i: Int) {
        let a = annotations[i]
        saveUndo()
        reeditingText = true
        annotations.remove(at: i)
        selected = nil
        Prefs.shared.setColor(a.color.withAlphaComponent(1), for: .text)
        toolbar.setColor(a.color.withAlphaComponent(1))
        Prefs.shared.setOpacity(a.color.alphaComponent, for: .text)
        toolbar.setOpacity(a.color.alphaComponent)
        Prefs.shared.setWidth(a.width, for: .text)
        toolbar.setWidth(a.width)
        beginText(at: a.points[0], origin: a.points[0], text: a.text)
        // its colors back, part by part
        if let tv = textView, let storage = tv.textStorage {
            storage.setAttributedString(a.attributedText)
            tv.setSelectedRange(NSRange(location: storage.length, length: 0))
            restyleText()
        }
    }

    /// Handles and outline of the selected annotation.
    private func drawSelectionMarks(_ ctx: CGContext) {
        guard let i = selected, i < annotations.count, current == nil else { return }
        let a = annotations[i]
        let hs = grabPoints(a)
        ctx.saveGState()
        ctx.setAlpha(marksFaded ? 0.35 : 1)
        // Subtle translucent stroke-width band for selected non-solid annotations so the true border width is always visible while editing.
        if a.tool.hasLineStyle, a.lineStyle != .solid, let p0 = a.points.first {
            let p1 = a.points.last ?? p0
            ctx.saveGState()
            ctx.setStrokeColor(a.color.withAlphaComponent(0.14).cgColor)
            ctx.setLineWidth(a.width)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            switch a.tool {
            case .rect:
                let r = CGRect(p0, p1), cr = a.effectiveCornerRadius
                if cr > 0.5 { ctx.addPath(CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil)); ctx.strokePath() }
                else { ctx.stroke(r) }
            case .ellipse:
                ctx.strokeEllipse(in: CGRect(p0, p1))
            case .line:
                ctx.strokeLineSegments(between: [p0, p1])
            case .arrow:
                if let (shaftEnd, _) = Annotation.arrowHead(from: p0, to: p1, width: a.width) {
                    ctx.strokeLineSegments(between: [p0, shaftEnd])
                }
            case .pen:
                ctx.addPath(Annotation.smoothPath(a.points)); ctx.strokePath()
            default: break
            }
            ctx.restoreGState()
        }
        if hs.isEmpty || a.tool == .rect || a.tool == .ellipse || a.tool == .text || a.tool == .number || a.isStrokeLike {
            ctx.setStrokeColor(Palette.accent.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            let pad: CGFloat = a.tool == .rect || a.tool == .ellipse ? a.boxPad : Annotation.textPad
            ctx.stroke(a.bounds.insetBy(dx: -pad, dy: -pad))
            ctx.setLineDash(phase: 0, lengths: [])
        }
        for h in hs {
            let r = CGRect(x: snap(h.x) - Handle.radius, y: snap(h.y) - Handle.radius, width: Handle.radius * 2, height: Handle.radius * 2)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.setShadow(offset: .zero, blur: 2, color: NSColor.black.withAlphaComponent(0.4).cgColor)
            ctx.fillEllipse(in: r)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(Palette.accent.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: r.insetBy(dx: 0.75, dy: 0.75))
        }
        // Inner top-right concentric corner-radius handle (R_handle = cr - width/2 - gap)
        if let ch = a.concentricHandle {
            let arc = CGMutablePath()
            if ch.radius > 10 {
                // True concentric circular arc sharing the exact center of the rectangle's corner
                let halfSweep = min(.pi / 4, 8.0 / ch.radius)
                arc.addArc(center: ch.center, radius: ch.radius,
                           startAngle: -.pi / 4 - halfSweep, endAngle: -.pi / 4 + halfSweep, clockwise: false)
            } else {
                // Corner bracket anchored at constant gap inside the inner border; subtle 2.2pt curve at 0,
                // growing concentrically to match ch.radius up to 10pt
                let x1 = snap(ch.corner.x), y0 = snap(ch.corner.y)
                let arm: CGFloat = 11
                let cr = max(2.2, ch.radius)
                arc.move(to: CGPoint(x: x1 - arm, y: y0))
                arc.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y0 + arm), radius: cr)
                arc.addLine(to: CGPoint(x: x1, y: y0 + arm))
            }
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            // White halo + drop shadow so the handle stands out crisply on any light or dark background
            ctx.setShadow(offset: .zero, blur: 2.5, color: NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(4.5)
            ctx.addPath(arc)
            ctx.strokePath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(Palette.accent.cgColor)
            ctx.setLineWidth(2.2)
            ctx.addPath(arc)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// The capture, blurred, for the toolbar's frosted glass: downscaled to 1/4 and smoothed with
    /// two-pass Accelerate `vImageTentConvolve_ARGB8888` (~1–2 ms, zero CoreImage/Metal driver overhead).
    static func frosted(_ img: CGImage) -> CGImage? {
        let w = max(1, img.width / 4), h = max(1, img.height / 4)
        let rowBytes = w * 4
        let count = rowBytes * h
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var data = Data(count: count)
        var bufB = [UInt8](repeating: 0, count: count)
        let drew: Bool = data.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(data: ptr, width: w, height: h, bitsPerComponent: 8, bytesPerRow: rowBytes,
                                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return nil }
        // Two tent passes of width 25 give effective Gaussian sigma ≈ 7.2 (matching sigma = 8)
        let k: UInt32 = 25
        let ok: Bool = data.withUnsafeMutableBytes { aRaw in
            bufB.withUnsafeMutableBytes { bRaw in
                guard let aPtr = aRaw.baseAddress, let bPtr = bRaw.baseAddress else { return false }
                var a = vImage_Buffer(data: aPtr, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: rowBytes)
                var b = vImage_Buffer(data: bPtr, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: rowBytes)
                let flags = vImage_Flags(kvImageEdgeExtend)
                let tmpSize = max(
                    vImageTentConvolve_ARGB8888(&a, &b, nil, 0, 0, k, k, nil, flags | vImage_Flags(kvImageGetTempBufferSize)),
                    0
                )
                let tmp = tmpSize > 0 ? UnsafeMutableRawPointer.allocate(byteCount: tmpSize, alignment: 16) : nil
                defer { tmp?.deallocate() }
                guard vImageTentConvolve_ARGB8888(&a, &b, tmp, 0, 0, k, k, nil, flags) == kvImageNoError,
                      vImageTentConvolve_ARGB8888(&b, &a, tmp, 0, 0, k, k, nil, flags) == kvImageNoError else { return false }
                return true
            }
        }
        guard ok else { return nil }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                       space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func placeToolbar() {
        guard phase == .edit else { _toolbar?.isHidden = true; return }
        toolbar.isHidden = false
        if toolbar.backdrop == nil { toolbar.backdrop = Self.frosted(shot.image) }
        toolbar.undimmed = selection
        let w = toolbar.frame.width, h = toolbar.frame.height
        var x = selection.maxX - w
        x = min(max(4, x), max(4, bounds.width - w - 4))
        var y = selection.maxY + 8
        var above = false
        if y + h > bounds.height - 4 {
            y = selection.minY - 8 - h
            above = true
            if y < 4 {
                y = min(max(4, selection.maxY - h - 8), max(4, bounds.height - h - 4))
                above = false
            }
        }
        toolbar.setPaletteAbove(above)
        let origin = CGPoint(x: snap(x), y: snap(y))
        if toolbar.frame.origin != origin {
            toolbar.frame.origin = origin
        } else {
            toolbar.refreshGlass()
        }
        needsDisplay = true                  // the size label moves out of its way
    }

    private func edges(at p: CGPoint) -> Int {
        guard phase == .edit else { return 0 }
        let r = selection, m: CGFloat = 6
        guard r.insetBy(dx: -m, dy: -m).contains(p) else { return 0 }
        var e = 0
        if abs(p.x - r.minX) <= m { e |= Self.edgeL } else if abs(p.x - r.maxX) <= m { e |= Self.edgeR }
        if abs(p.y - r.minY) <= m { e |= Self.edgeT } else if abs(p.y - r.maxY) <= m { e |= Self.edgeB }
        // with a tool, only the corner and middle handles resize, so drawing near an edge still works
        if tool != nil && e != 0 {
            let hs = handles().contains { hypot($0.x - p.x, $0.y - p.y) <= m }
            if !hs { return 0 }
        }
        return e
    }

    private func handles() -> [CGPoint] {
        let r = selection
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY),
                CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
    }

    private func clamp(_ p: CGPoint, to r: CGRect? = nil) -> CGPoint {
        let b = r ?? bounds
        return CGPoint(x: min(max(b.minX, p.x), b.maxX), y: min(max(b.minY, p.y), b.maxY))
    }

    private func constrain(_ a: CGPoint, _ b: CGPoint, _ t: Tool) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        if t == .rect || t == .ellipse || t == .mosaic {
            let s = max(abs(dx), abs(dy))
            return CGPoint(x: a.x + (dx < 0 ? -s : s), y: a.y + (dy < 0 ? -s : s))
        }
        let ang = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        let len = hypot(dx, dy)
        return CGPoint(x: a.x + cos(ang) * len, y: a.y + sin(ang) * len)
    }

    // MARK: text

    private func beginText(at p: CGPoint, origin: CGPoint? = nil, text: String = "") {
        let fs = Annotation.fontSize(for: width)
        var o = origin ?? CGPoint(x: p.x, y: p.y - fs * 0.6)
        if origin == nil, !selection.isEmpty {
            o.x = min(max(selection.minX + 2, o.x), max(selection.minX + 2, selection.maxX - fs * 2))
            o.y = min(max(selection.minY + 2, o.y), max(selection.minY + 2, selection.maxY - fs * 1.3))
        }
        let inset = TextBox.inset
        let tv = TextBox(frame: NSRect(x: o.x - inset.width, y: o.y - inset.height, width: 20, height: 20))
        tv.string = text
        tv.drawsBackground = false
        tv.isRichText = true                       // parts can have their own color
        tv.importsGraphics = false
        tv.usesFontPanel = false
        TextInput.quiet(tv)
        tv.textContainerInset = inset
        tv.textContainer?.lineFragmentPadding = 0
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.wantsLayer = true
        tv.delegate = self
        addSubview(tv)
        textView = tv
        marksFaded = false
        restyleText()
        tv.sizeToFit()
        window?.makeFirstResponder(tv)
    }

    /// The size applies to the whole text; a color only to the selected characters (`recolor`)
    /// and to what is typed next, never to what is there already.
    private func restyleText(recolor: Bool = false, realpha: Bool = false) {
        guard let tv = textView else { return }
        let color = drawColor
        let attrs = Annotation.textAttributes(color: color, size: Annotation.fontSize(for: width))
        if !tv.hasMarkedText(), let storage = tv.textStorage, let font = attrs[.font] {
            storage.addAttribute(.font, value: font, range: NSRange(location: 0, length: storage.length))
            let sel = tv.selectedRange()
            if recolor, sel.length > 0, sel.location + sel.length <= storage.length {
                storage.addAttribute(.foregroundColor, value: color, range: sel)
            }
            // an opacity: only for the selected characters, keeping each one's color
            if realpha, sel.length > 0, sel.location + sel.length <= storage.length {
                storage.enumerateAttribute(.foregroundColor, in: sel) { v, r, _ in
                    let c = (v as? NSColor) ?? color
                    storage.addAttribute(.foregroundColor, value: c.withAlphaComponent(opacity), range: r)
                }
            }
        }
        tv.typingAttributes = attrs
        tv.insertionPointColor = color
        // room for a few characters and a line, whatever the size
        let fs = Annotation.fontSize(for: width)
        tv.minSize = NSSize(width: fs * 3 + TextBox.inset.width * 2, height: ceil(fs * 1.25) + TextBox.inset.height * 2)
        tv.sizeToFit()
    }

    func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(cancelOperation(_:)) {
            if tv.hasMarkedText() { return false }
            commitText()
            return true
        }
        return false
    }

    private func commitText() {
        guard let tv = textView else { return }
        textView = nil
        defer { reeditingText = false }
        let s = tv.string
        if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let o = tv.textContainerOrigin
            var a = Annotation(tool: .text, color: drawColor, width: width,
                               points: [CGPoint(x: tv.frame.minX + o.x, y: tv.frame.minY + o.y)], text: s)
            if let storage = tv.textStorage {
                (a.color, a.colorRuns) = Annotation.colors(of: storage, default: drawColor)
            }
            if reeditingText {
                annotations.append(a)                      // one undo step with the removal
                selected = annotations.count - 1
            } else {
                push(a)
            }
        }
        tv.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    // MARK: commands

    var isEditing: Bool { phase == .edit }
    func startLong() { command(.long) }

    private func command(_ c: Toolbar.Command) {
        switch c {
        case .undo:
            commitText()
            if let prev = undoStack.popLast() { redoStack.append(annotations); annotations = prev; selected = nil }
            refreshUndo(); needsDisplay = true
        case .redo:
            if let next = redoStack.popLast() { undoStack.append(annotations); annotations = next; selected = nil }
            refreshUndo(); needsDisplay = true
        case .close:
            session?.finish()
        case .ocr where !Prefs.shared.ocrEnabled, .ocrCopy where !Prefs.shared.ocrEnabled:
            return
        case .long:
            // the area keeps growing while the page under it is scrolled; drawings are not kept
            commitText()                                   // a text being typed is a drawing too
            if case .editPin = session?.mode { NSSound.beep(); return }
            guard phase == .edit, annotations.isEmpty else { NSSound.beep(); return }
            let area = selection, screen = shot.screen
            session?.finish()
            ScrollCapture.start(area: area, on: screen)
        default:
            guard phase == .edit else { return }
            guard let img = render() else { NSSound.beep(); return }
            let rect = globalSelection()
            // a zoomed pin's picture has its own size, as from its menu
            let zoom = session?.pinZoom ?? 1
            let size = CGSize(width: selection.width / zoom, height: selection.height / zoom)
            if c == .save, let s = session {
                s.suspend()
                Saver.save(img, size: size) { ok in if ok { s.finish() } else { s.resume(self, holding: img, size: size) } }
                return
            }
            let mode = session?.mode, screen = shot.screen
            session?.finish()
            // editing a pin: ✓ (or pin) puts the result back in it
            if case .editPin(let pin) = mode, c == .ok || c == .pin {
                pin.replaceImage(img, baseSize: size)
                return
            }
            switch c {
            case .ok: Clipboard.copy(img, size: size); Notice.copied(img)
            case .pin: PinWindow.show(img, frame: rect)
            case .ocr: OCR.recognize(img, on: screen) { text in OCRPanel.show(text, near: rect) }
            case .ocrCopy:
                OCR.recognize(img, on: screen) { text in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text.plain, forType: .string)
                    Notice.copied(text: text.plain, title: L.t("textCopied"), on: screen)
                }
            default: break
            }
        }
    }

    /// The selection in global Cocoa coordinates (bottom-left origin).
    private func globalSelection() -> CGRect {
        let f = shot.screen.frame
        return CGRect(x: f.minX + selection.minX, y: f.maxY - selection.maxY, width: selection.width, height: selection.height)
    }

    /// The selection with its annotations, at full pixel resolution.
    func render() -> CGImage? {
        commitText()
        if let p = pinBase {
            return Self.compose(annotations, on: p.image, shownIn: p.frame, area: selection,
                                screenScale: shot.scale, pixels: p.pixels, mosaic: mosaicImage)
        }
        let s = shot.scale
        let px = CGRect(x: (selection.minX * s).rounded(), y: (selection.minY * s).rounded(),
                        width: (selection.width * s).rounded(), height: (selection.height * s).rounded())
            .intersection(CGRect(x: 0, y: 0, width: shot.image.width, height: shot.image.height))
        guard px.width >= 1, px.height >= 1, let base = shot.image.cropping(to: px) else { return nil }
        if annotations.isEmpty { return base }
        let W = Int(px.width), H = Int(px.height)
        let cs = shot.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return base }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: W, height: H))
        ctx.translateBy(x: 0, y: CGFloat(H))
        ctx.scaleBy(x: s, y: -s)
        ctx.translateBy(x: -px.minX / s, y: -px.minY / s)
        ctx.clip(to: selection)
        for a in annotations { a.draw(in: ctx, mosaic: mosaicImage, screenRect: bounds) }
        return ctx.makeImage()
    }

    /// A picture shown in `f`, the part of it in `area`, with drawings (in the same coordinates) on
    /// it: at its own resolution, whatever size it is shown at. Shown larger than its pixels, it is
    /// enlarged to the screen's, within reason, or the drawings would be as coarse as it is.
    static func compose(_ annotations: [Annotation], on image: CGImage, shownIn f: CGRect, area: CGRect,
                        screenScale: CGFloat, pixels: Bool, mosaic: (CGFloat) -> CGImage?) -> CGImage? {
        guard f.width > 0, f.height > 0 else { return nil }
        let a = area.intersection(f)
        guard !a.isNull else { return nil }
        let kx = CGFloat(image.width) / f.width, ky = CGFloat(image.height) / f.height
        let x0 = ((a.minX - f.minX) * kx).rounded(), y0 = ((a.minY - f.minY) * ky).rounded()
        let px = CGRect(x: x0, y: y0, width: ((a.maxX - f.minX) * kx).rounded() - x0, height: ((a.maxY - f.minY) * ky).rounded() - y0)
        guard px.width >= 1, px.height >= 1, let base = image.cropping(to: px) else { return nil }
        if annotations.isEmpty { return base }
        let up = max(1, min(screenScale / min(kx, ky), sqrt(CGFloat(Stitcher.maxPixels) / (px.width * px.height))))
        let W = Int((px.width * up).rounded()), H = Int((px.height * up).rounded())
        // the picture's own colors where a bitmap can have them (not gray, indexed or CMYK ones)
        var ctx: CGContext?
        for cs in [image.colorSpace, CGColorSpace(name: CGColorSpace.sRGB)] where ctx == nil {
            guard let cs, cs.model == .rgb else { continue }
            ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        }
        guard let ctx else { return nil }
        ctx.interpolationQuality = pixels ? .none : .high
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: W, height: H))
        ctx.interpolationQuality = .default
        ctx.translateBy(x: 0, y: CGFloat(H))
        ctx.scaleBy(x: CGFloat(W) / px.width * kx, y: -CGFloat(H) / px.height * ky)
        ctx.translateBy(x: -(f.minX + px.minX / kx), y: -(f.minY + px.minY / ky))
        for a in annotations { a.draw(in: ctx, mosaic: mosaic, screenRect: f) }
        return ctx.makeImage()
    }

    // MARK: drawing

    /// Device pixels per point of this screen: 2 on Retina, 1 on most external displays.
    private var pixelScale: CGFloat { window?.backingScaleFactor ?? shot.scale }
    private func snap(_ v: CGFloat) -> CGFloat { (v * pixelScale).rounded() / pixelScale }
    /// A rectangle on whole device pixels, so its edges are sharp at 1x as at 2x.
    private func snap(_ r: CGRect) -> CGRect {
        let x0 = snap(r.minX), y0 = snap(r.minY)
        return CGRect(x: x0, y: y0, width: snap(r.maxX) - x0, height: snap(r.maxY) - y0)
    }

    // The view paints nothing itself: a full-screen bitmap repainted on every mouse move cost a
    // quarter of a core and tens of MB. Marking it for display runs updateLayer(), which moves
    // vector layers (dim, border, handles) and small views (label, magnifier, size preview),
    // and repaints the annotations on canvases only as big as the capture area: the finished ones
    // when they change, the one being drawn (or marked as selected) as the mouse moves.
    override var wantsUpdateLayer: Bool { true }

    private let shapes = ShapesView()
    private lazy var finished = DrawView { [weak self] ctx in self?.drawFinished(ctx) }
    private lazy var canvas = DrawView { [weak self] ctx in self?.drawCanvas(ctx) }
    /// What `finished` shows. Comparing is quick: an array not changed since is the same storage.
    private var shownAnnotations: [Annotation] = []
    private lazy var sizeLabel = DrawView { [weak self] _ in self?.drawSizeLabel() }
    private let magnifier = MagnifierView(cols: OverlayView.magCols, rows: OverlayView.magRows,
                                          cell: OverlayView.magCell, info: OverlayView.magInfo)
    private lazy var hud = DrawView { [weak self] ctx in self?.drawSizeHUD(ctx) }

    /// Choosing the area of a scrolling capture: says so, as it begins once the area is chosen.
    private lazy var longHint = DrawView { [weak self] _ in self?.drawLongHint() }
    private static let longHintFont: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white]

    /// At the top of the screen with the mouse, at its bottom while the mouse is near; not while
    /// dragging, when it could cover the area's edge.
    private func longHintBox() -> CGRect? {
        guard phase == .select, session?.mode == .long, drag.isIdle, mouseIsHere else { return nil }
        let sz = (L.t("longPick") as NSString).size(withAttributes: Self.longHintFont)
        let w = ceil(sz.width) + 32, h = ceil(sz.height) + 16
        var box = CGRect(x: snap(bounds.midX - w / 2), y: 64, width: w, height: h)
        if box.insetBy(dx: -60, dy: -60).contains(mouse) { box.origin.y = snap(bounds.height - 64 - h) }
        return box
    }

    private func drawLongHint() {
        guard let box = longHintBox() else { return }
        NSColor(white: 0.08, alpha: 0.86).setFill()
        NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
        (L.t("longPick") as NSString).draw(at: CGPoint(x: box.minX + 16, y: box.minY + 8), withAttributes: Self.longHintFont)
    }

    private func installLayers() {
        for v in [shapes, finished, canvas, sizeLabel, longHint, magnifier, hud] as [NSView] {
            if let tb = _toolbar {
                addSubview(v, positioned: .below, relativeTo: tb)
            } else {
                addSubview(v)
            }
        }
        shapes.frame = bounds
        shapes.autoresizingMask = [.width, .height]
    }

    /// The highlighted or selected area, on whole device pixels.
    private var holeRect: CGRect? {
        let h: CGRect?
        switch phase {
        case .select:
            if case .newSelection = drag, dragged { h = selection }
            // nothing is lit where the mouse is not: asked of the mouse itself, as events from
            // another screen can still arrive here for a moment (see mouseAt)
            else { h = mouseIsHere ? holeShown ?? hover : nil }
        case .edit: h = selection
        case .idle: h = nil
        }
        return h.map(snap)
    }

    /// What the dim, border and label last showed: unchanged while the mouse moves inside one
    /// window or element, and then only the magnifier is repainted.
    private var shownHole: CGRect?? = .none
    private var shownPhase: Phase?

    override func updateLayer() {
        let hole = holeRect
        let areaChanged = shownHole != .some(hole) || shownPhase != phase
        if areaChanged {
            shapes.update(bounds: bounds, hole: hole, lineWidth: (pixelScale >= 2 ? 3 : 2) / pixelScale,
                          handles: phase == .edit ? handles().map { CGPoint(x: snap($0.x), y: snap($0.y)) } : [],
                          scale: pixelScale)
            shownHole = .some(hole)
            shownPhase = phase
        }
        func show(_ v: DrawView, _ frame: CGRect?, repaint: Bool = true) {
            guard let f = frame, !f.isEmpty else { v.isHidden = true; v.layer?.contents = nil; return }
            let moved = v.isHidden || v.frame != f
            v.isHidden = false
            if v.frame != f { v.frame = f }
            if repaint || moved { v.needsDisplay = true }
        }
        let area = phase == .edit ? hole.map { $0.insetBy(dx: -16, dy: -16).intersection(bounds) } : nil
        let changed = shownAnnotations != annotations
        if changed { shownAnnotations = annotations }
        show(finished, annotations.isEmpty ? nil : area, repaint: changed || areaChanged)
        // now, not in the next pass: a drawing just finished leaves `canvas` in this one
        if changed { finished.displayIfNeeded() }
        show(canvas, current == nil && selected == nil ? nil : area)
        show(sizeLabel, hole.map { sizeLabelBox($0).insetBy(dx: -1, dy: -1) }, repaint: areaChanged)
        show(longHint, longHintBox(), repaint: false)
        // only on the screen with the mouse: the others have no mouse position of their own
        // while dragging here it follows the drag, kept on this screen, even with the mouse beyond
        var showMag = phase == .select && (!drag.isIdle || (mouseIsHere && hasMouse))
        if case .resize = drag { showMag = true }
        if showMag {
            let f = magnifierFrame()
            let cx = min(max(0, Int(mouse.x * shot.scale)), max(0, shot.image.width - 1))
            let cy = min(max(0, Int(mouse.y * shot.scale)), max(0, shot.image.height - 1))
            magnifier.update(frame: f, image: shot.image, centerPixel: (cx, cy), color: pixelColor(at: mouse))
        } else {
            magnifier.isHidden = true
        }
        let hudFrame: CGRect? = {
            guard phase == .edit, Date() < sizeHUDUntil else { return nil }
            let raw = drawingBeingSized().map { CGRect(x: $0.midX - 60, y: $0.maxY, width: 120, height: 34) }
                ?? CGRect(x: mouse.x - 110, y: mouse.y - 110, width: 220, height: 240)
            let x = min(max(4, raw.minX), max(4, bounds.width - raw.width - 4))
            let y = min(max(4, raw.minY), max(4, bounds.height - raw.height - 4))
            return CGRect(x: x, y: y, width: raw.width, height: raw.height)
        }()
        show(hud, hudFrame)
    }

    /// The annotations, clipped to the capture area.
    private func drawFinished(_ ctx: CGContext) {
        guard let h = holeRect else { return }
        ctx.clip(to: h)
        for a in annotations { a.draw(in: ctx, mosaic: mosaicImage, screenRect: baseRect) }
    }

    /// The one being drawn, clipped too, and the marks of the selected one.
    private func drawCanvas(_ ctx: CGContext) {
        guard let h = holeRect else { return }
        ctx.saveGState()
        ctx.clip(to: h)
        current?.draw(in: ctx, mosaic: mosaicImage, screenRect: baseRect)
        ctx.restoreGState()
        drawSelectionMarks(ctx)
    }

    private func sizeLabelText(_ r: CGRect) -> NSAttributedString {
        NSAttributedString(string: "\(Int((r.width * baseScale).rounded())) × \(Int((r.height * baseScale).rounded()))",
                           attributes: Badge.attributes)
    }

    private func sizeLabelBox(_ r: CGRect) -> CGRect {
        let sz = sizeLabelText(r).size()
        var box = CGRect(x: r.minX, y: r.minY - sz.height - 10, width: sz.width + Badge.padX * 2, height: sz.height + Badge.padY * 2)
        if box.minY < 2 { box.origin.y = r.minY + 4; box.origin.x = r.minX + 4 }
        box.origin.x = min(box.minX, bounds.width - box.width - 2)
        // the toolbar above the selection would hide it: inside the selection's corner instead
        if let tb = _toolbar, !tb.isHidden, tb.frame.insetBy(dx: -4, dy: -4).intersects(box) {
            box.origin = CGPoint(x: r.minX + 4, y: r.minY + 4)
        }
        return CGRect(x: snap(box.minX), y: snap(box.minY), width: ceil(box.width), height: ceil(box.height))
    }

    private static let magCols = 25, magRows = 19
    private static let magCell: CGFloat = 5, magInfo: CGFloat = 50

    /// Where the magnifier goes: below right of the mouse, flipped to stay on screen.
    private func magnifierBox() -> CGRect {
        let mw = CGFloat(Self.magCols) * Self.magCell, mh = CGFloat(Self.magRows) * Self.magCell
        var x = mouse.x + 20, y = mouse.y + 24
        if x + mw > bounds.width - 4 { x = mouse.x - 20 - mw }
        if y + mh + Self.magInfo > bounds.height - 4 { y = mouse.y - 24 - mh - Self.magInfo }
        return CGRect(x: snap(x), y: snap(y), width: mw, height: mh)
    }

    private func magnifierFrame() -> CGRect {
        let b = magnifierBox()
        return CGRect(x: b.minX - 2, y: b.minY - 2, width: b.width + 4, height: b.height + Self.magInfo + 4)
    }

    private func drawSizeLabel() {
        guard let r = holeRect else { return }
        let str = sizeLabelText(r)
        let box = sizeLabelBox(r)
        Badge.background.setFill()
        NSBezierPath(roundedRect: box, xRadius: Badge.radius, yRadius: Badge.radius).fill()
        str.draw(at: CGPoint(x: box.minX + Badge.padX, y: box.minY + Badge.padY))
    }

    private func pixelColor(at p: CGPoint) -> NSColor? {
        guard shot.image.width > 0, shot.image.height > 0 else { return nil }
        let px = min(max(0, Int(p.x * shot.scale)), shot.image.width - 1)
        let py = min(max(0, Int(p.y * shot.scale)), shot.image.height - 1)
        return shot.pixelColor(atPixel: px, py)
    }
}

extension NSColor {
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

private extension OverlayView.Drag {
    var isIdle: Bool { if case .none = self { return true }; return false }
}

/// Cursors macOS does not offer publicly: the four-way move arrow and the diagonal resize arrows.
/// Drawn as vector paths in the style of the system's cursors (black, an even white outline, a
/// soft shadow) and rendered into a 1x and a 2x bitmap, so they are sharp on every display.
enum Cursors {
    /// Choosing an area and drawing: a small cross, black with a white edge, so it shows on dark
    /// screens as on light ones (the system's crosshair is a thin black line).
    static let cross = make { plus() }
    static let move = make { moveArrows() }
    static let resizeNWSE = make { doubleArrow(angle: -.pi / 4) }   // ↖↘ (y grows downward when drawn)
    static let resizeNESW = make { doubleArrow(angle: .pi / 4) }    // ↗↙

    private static let side: CGFloat = 22      // points; the hot spot is the middle

    /// One closed outline through the given points, turned by `angle` about the middle. A single
    /// outline has no inner seams, so the white edge runs only around the outside.
    private static func outline(_ pts: [CGPoint], angle: CGFloat = 0) -> NSBezierPath {
        let p = NSBezierPath()
        let c = side / 2, ca = cos(angle), sa = sin(angle)
        for (i, q) in pts.enumerated() {
            let r = NSPoint(x: c + q.x * ca - q.y * sa, y: c + q.x * sa + q.y * ca)
            if i == 0 { p.move(to: r) } else { p.line(to: r) }
        }
        p.close()
        return p
    }

    /// A plus through the middle, thin, as one outline.
    private static func plus() -> NSBezierPath {
        let w: CGFloat = 0.6, r: CGFloat = 8
        return outline([CGPoint(x: w, y: w), CGPoint(x: w, y: r), CGPoint(x: -w, y: r), CGPoint(x: -w, y: w),
                        CGPoint(x: -r, y: w), CGPoint(x: -r, y: -w), CGPoint(x: -w, y: -w), CGPoint(x: -w, y: -r),
                        CGPoint(x: w, y: -r), CGPoint(x: w, y: -w), CGPoint(x: r, y: -w), CGPoint(x: r, y: w)])
    }

    /// Four arrows from the middle: thin shafts, solid heads, as one outline.
    private static func moveArrows() -> NSBezierPath {
        let w: CGFloat = 1, reach: CGFloat = 8, hl: CGFloat = 3.2, hw: CGFloat = 2.6
        var pts: [CGPoint] = []
        for k in 0..<4 {
            let arm = [CGPoint(x: w, y: -w), CGPoint(x: reach - hl, y: -w), CGPoint(x: reach - hl, y: -hw),
                       CGPoint(x: reach, y: 0), CGPoint(x: reach - hl, y: hw), CGPoint(x: reach - hl, y: w)]
            let a = CGFloat(k) * .pi / 2
            pts += arm.map { CGPoint(x: $0.x * cos(a) - $0.y * sin(a), y: $0.x * sin(a) + $0.y * cos(a)) }
        }
        return outline(pts)
    }

    /// A double-headed arrow through the middle, turned by `angle`, as one outline.
    private static func doubleArrow(angle: CGFloat) -> NSBezierPath {
        let w: CGFloat = 1.1, reach: CGFloat = 9, hl: CGFloat = 4.2, hw: CGFloat = 3.5
        return outline([CGPoint(x: -reach, y: 0), CGPoint(x: -reach + hl, y: hw), CGPoint(x: -reach + hl, y: w),
                        CGPoint(x: reach - hl, y: w), CGPoint(x: reach - hl, y: hw), CGPoint(x: reach, y: 0),
                        CGPoint(x: reach - hl, y: -hw), CGPoint(x: reach - hl, y: -w),
                        CGPoint(x: -reach + hl, y: -w), CGPoint(x: -reach + hl, y: -hw)], angle: angle)
    }

    private static func make(_ shape: () -> NSBezierPath) -> NSCursor {
        let path = shape()
        let image = NSImage(size: NSSize(width: side, height: side))
        for scale in [CGFloat(1), 2] {
            let px = Int(side * scale)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = NSSize(width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            // outline first (a wide white stroke under a soft shadow), then the black shape on it
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 1.5
            shadow.shadowOffset = NSSize(width: 0, height: -0.5)
            shadow.set()
            NSColor.white.setStroke()
            path.lineWidth = 2.2
            path.lineJoinStyle = .round
            path.stroke()
            NSShadow().set()
            NSColor.white.setFill()
            path.fill()
            NSColor.black.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
    }
}

/// A view that draws with a closure in its superview's coordinates and lets clicks through.
final class DrawView: NSView {
    private let drawer: (CGContext) -> Void
    init(_ drawer: @escaping (CGContext) -> Void) {
        self.drawer = drawer
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.contentsFormat = .RGBA8Uint              // 8-bit: the screen image is 8-bit too
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        drawer(ctx)
    }
}

/// The dim around the area, its border and its handles, as vector layers: no bitmap to repaint.
final class ShapesView: NSView {
    private let dim = CAShapeLayer(), border = CAShapeLayer(), rings = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.isGeometryFlipped = true                    // top-left origin, as the overlay
        dim.fillColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.4)
        border.fillColor = nil
        border.strokeColor = Palette.accent.cgColor
        Handle.style(rings)
        for l in [dim, border, rings] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(bounds b: CGRect, hole: CGRect?, lineWidth lw: CGFloat, handles: [CGPoint], scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)              // no implicit animation: follow the mouse
        for l in [dim, border, rings] { l.frame = b; l.contentsScale = scale }
        // the dim is the four bands around the area (no even-odd fill needed)
        let d = CGMutablePath()
        if let h = hole?.intersection(b), !h.isNull {
            d.addRect(CGRect(x: b.minX, y: b.minY, width: b.width, height: h.minY - b.minY))
            d.addRect(CGRect(x: b.minX, y: h.maxY, width: b.width, height: b.maxY - h.maxY))
            d.addRect(CGRect(x: b.minX, y: h.minY, width: h.minX - b.minX, height: h.height))
            d.addRect(CGRect(x: h.maxX, y: h.minY, width: b.maxX - h.maxX, height: h.height))
        } else {
            d.addRect(b)
        }
        dim.path = d
        border.path = hole.map { CGPath(rect: $0.insetBy(dx: -lw / 2, dy: -lw / 2), transform: nil) }
        border.lineWidth = lw
        let r = CGMutablePath()
        for c in handles {
            r.addEllipse(in: CGRect(x: c.x - Handle.radius, y: c.y - Handle.radius, width: Handle.radius * 2, height: Handle.radius * 2))
        }
        rings.path = r
        CATransaction.commit()
    }
}

/// The text being typed: room around the text and a dashed outline that follows its size.
final class TextBox: NSTextView {
    static let inset = NSSize(width: 6, height: 4)
    private let dash = CAShapeLayer(), rings = CAShapeLayer()

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setUp()
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setUp()
    }

    private func setUp() {
        wantsLayer = true
        layer?.masksToBounds = false                     // the handles stand half outside the box
        dash.fillColor = nil
        dash.strokeColor = Palette.accent.cgColor
        dash.lineWidth = 1
        dash.lineDashPattern = [4, 3]
        Handle.style(rings)
        for l in [dash, rings] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Corners in the order of the drawings' handles: top left, top right, bottom right, bottom left.
    static func corners(_ r: CGRect) -> [CGPoint] { Annotation.corners(r) }

    /// The corner near `p` (in the superview's coordinates), if any: dragging it scales the text.
    func corner(near p: CGPoint) -> Int? {
        Self.corners(frame).firstIndex { hypot($0.x - p.x, $0.y - p.y) <= 7 }
    }

    func setFaded(_ on: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        dash.opacity = on ? 0.35 : 1
        rings.opacity = on ? 0.35 : 1
        CATransaction.commit()
    }

    /// On the box's edge (its padding and a little outside), away from the corners: dragging
    /// there moves the box.
    func onEdge(_ p: CGPoint) -> Bool {
        let outer = frame.insetBy(dx: -4, dy: -4)
        let text = frame.insetBy(dx: Self.inset.width, dy: Self.inset.height)
        return outer.contains(p) && !text.contains(p) && corner(near: p) == nil
    }

    /// Clicks on a corner or the edge go to the capture view (scale, move); the rest is for typing.
    override func hitTest(_ point: NSPoint) -> NSView? {
        corner(near: point) != nil || onEdge(point) ? nil : super.hitTest(point)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        // the padding inside the dashed line: move
        let b = bounds, ix = Self.inset.width, iy = Self.inset.height
        for r in [CGRect(x: 0, y: 0, width: b.width, height: iy), CGRect(x: 0, y: b.height - iy, width: b.width, height: iy),
                  CGRect(x: 0, y: 0, width: ix, height: b.height), CGRect(x: b.width - ix, y: 0, width: ix, height: b.height)] {
            addCursorRect(r, cursor: Cursors.move)
        }
        for (i, c) in Self.corners(bounds).enumerated() {
            addCursorRect(CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14).intersection(bounds),
                          cursor: i % 2 == 0 ? Cursors.resizeNWSE : Cursors.resizeNESW)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let scale = window?.backingScaleFactor ?? 2
        for l in [dash, rings] { l.frame = bounds; l.contentsScale = scale }
        dash.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3, cornerHeight: 3, transform: nil)
        let r = CGMutablePath()
        for c in Self.corners(bounds) { r.addEllipse(in: CGRect(x: c.x - Handle.radius, y: c.y - Handle.radius, width: Handle.radius * 2, height: Handle.radius * 2)) }
        rings.path = r
        CATransaction.commit()
        window?.invalidateCursorRects(for: self)
    }
}

/// The magnifier, from layers only: the pixels around the mouse go into an image layer that
/// the GPU enlarges without smoothing; the crosshair, frame and texts are layers too. Moving the
/// mouse swaps one small image and two strings; nothing is painted on the CPU.
final class MagnifierView: NSView {
    private let cols: Int, rows: Int, cell: CGFloat, info: CGFloat
    private let pixels = CALayer(), cross = CAShapeLayer(), center = CAShapeLayer(), centerEdge = CAShapeLayer(), frameLine = CAShapeLayer()
    private let infoBack = CALayer(), swatch = CALayer()
    private let coords = CATextLayer(), hex = CATextLayer(), hint = CATextLayer()
    /// Round the whole magnifier: a soft shadow and a dark line outside the white one, so its
    /// edge shows on light screens as on dark ones.
    private let shade = CALayer(), outline = CAShapeLayer()

    init(cols: Int, rows: Int, cell: CGFloat, info: CGFloat) {
        self.cols = cols; self.rows = rows; self.cell = cell; self.info = info
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        guard let root = layer else { return }
        root.isGeometryFlipped = true
        let mw = CGFloat(cols) * cell, mh = CGFloat(rows) * cell
        let box = CGRect(x: 2, y: 2, width: mw, height: mh)
        let back = CALayer()
        back.backgroundColor = NSColor.black.cgColor
        back.frame = box
        pixels.magnificationFilter = .nearest
        pixels.contentsGravity = .resize
        // the pixel under the mouse: an accent cross with a white square in it
        let mx = box.minX + CGFloat(cols / 2) * cell + cell / 2, my = box.minY + CGFloat(rows / 2) * cell + cell / 2
        let c = CGMutablePath()
        c.addLines(between: [CGPoint(x: box.minX, y: my), CGPoint(x: mx - cell / 2, y: my)])
        c.addLines(between: [CGPoint(x: mx + cell / 2, y: my), CGPoint(x: box.maxX, y: my)])
        c.addLines(between: [CGPoint(x: mx, y: box.minY), CGPoint(x: mx, y: my - cell / 2)])
        c.addLines(between: [CGPoint(x: mx, y: my + cell / 2), CGPoint(x: mx, y: box.maxY)])
        cross.path = c
        cross.strokeColor = Palette.accent.withAlphaComponent(0.7).cgColor
        cross.lineWidth = cell
        // the pixel under the mouse: a white square in a dark one, seen on any color
        let px = CGRect(x: mx - cell / 2, y: my - cell / 2, width: cell, height: cell)
        center.path = CGPath(rect: px, transform: nil)
        center.strokeColor = NSColor.white.cgColor
        center.fillColor = nil
        center.lineWidth = 1
        centerEdge.path = CGPath(rect: px.insetBy(dx: -1, dy: -1), transform: nil)
        centerEdge.strokeColor = NSColor.black.withAlphaComponent(0.7).cgColor
        centerEdge.fillColor = nil
        centerEdge.lineWidth = 1
        frameLine.path = CGPath(rect: box, transform: nil)
        frameLine.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        frameLine.fillColor = nil
        frameLine.lineWidth = 1
        infoBack.backgroundColor = Badge.background.cgColor
        infoBack.frame = CGRect(x: box.minX, y: box.maxY, width: mw, height: info)
        swatch.frame = CGRect(x: box.minX + 6, y: box.maxY + 19, width: 10, height: 10)
        swatch.borderColor = NSColor.white.cgColor
        swatch.borderWidth = 1
        let font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
        for (i, t) in [coords, hex, hint].enumerated() {
            t.font = font
            t.fontSize = 10.5
            t.foregroundColor = NSColor.white.cgColor
            t.frame = CGRect(x: box.minX + (i == 1 ? 20 : 6), y: box.maxY + 3 + CGFloat(i) * 15, width: mw - 26, height: 15)
        }
        hint.string = L.t("copyColor")
        let whole = CGRect(x: box.minX, y: box.minY, width: mw, height: mh + info)
        shade.frame = whole
        shade.backgroundColor = NSColor.black.cgColor
        shade.shadowColor = NSColor.black.cgColor
        shade.shadowOpacity = 0.35
        shade.shadowRadius = 3
        shade.shadowOffset = CGSize(width: 0, height: 1)        // geometry is flipped: downward
        shade.shadowPath = CGPath(rect: CGRect(origin: .zero, size: whole.size), transform: nil)
        outline.frame = CGRect(x: 0, y: 0, width: mw + 4, height: mh + info + 4)
        outline.path = CGPath(rect: whole.insetBy(dx: -0.5, dy: -0.5), transform: nil)
        outline.strokeColor = NSColor.black.withAlphaComponent(0.55).cgColor
        outline.fillColor = nil
        outline.lineWidth = 1
        root.addSublayer(shade)
        for l in [back, pixels, cross, centerEdge, center, frameLine, infoBack, swatch, coords, hex, hint, outline] as [CALayer] {
            for s in [cross, centerEdge, center, frameLine] where s === l { s.frame = CGRect(x: 0, y: 0, width: mw + 4, height: mh + 4) }
            root.addSublayer(l)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var lastScale: CGFloat = 0

    func clear() {
        isHidden = true
        pixels.contents = nil
    }

    func update(frame f: CGRect, image: CGImage, centerPixel: (Int, Int), color: NSColor?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = false
        if frame != f { frame = f }
        let scale = window?.backingScaleFactor ?? 2
        if scale != lastScale {
            lastScale = scale
            for t in [coords, hex, hint] { t.contentsScale = scale }
            for s in [cross, centerEdge, center, frameLine, outline] { s.contentsScale = scale }
        }
        let (cx, cy) = centerPixel
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let src = CGRect(x: cx - cols / 2, y: cy - rows / 2, width: cols, height: rows)
        let clipped = src.intersection(CGRect(x: 0, y: 0, width: iw, height: ih))
        if !clipped.isNull, iw > 0, ih > 0 {
            pixels.isHidden = false
            if (pixels.contents as AnyObject?) !== image { pixels.contents = image }
            pixels.contentsRect = CGRect(x: clipped.minX / iw, y: clipped.minY / ih,
                                         width: clipped.width / iw, height: clipped.height / ih)
            pixels.frame = CGRect(x: 2 + (clipped.minX - src.minX) * cell, y: 2 + (clipped.minY - src.minY) * cell,
                                  width: clipped.width * cell, height: clipped.height * cell)
        } else {
            pixels.isHidden = true
        }
        coords.string = "\(cx), \(cy)"
        hex.string = color?.hexString ?? ""
        swatch.backgroundColor = color?.cgColor
        swatch.isHidden = color == nil
        CATransaction.commit()
    }
}

/// The handles of everything that can be dragged (the capture area, a drawing, the text being
/// typed): one look, a white dot ringed in the accent color.
enum Handle {
    static let radius: CGFloat = 4.5

    /// As a layer (the drawings' are painted, in `drawSelectionMarks`).
    static func style(_ l: CAShapeLayer) {
        l.fillColor = NSColor.white.cgColor
        l.strokeColor = Palette.accent.cgColor
        l.lineWidth = 1.5
        l.shadowColor = NSColor.black.cgColor
        l.shadowOpacity = 0.35
        l.shadowRadius = 1.5
        l.shadowOffset = .zero
    }
}

/// The dark labels (size of the area, size of a tool, the magnifier's info): one look.
enum Badge {
    static let background = NSColor.black.withAlphaComponent(0.75)
    static let radius: CGFloat = 5
    static let padX: CGFloat = 7, padY: CGFloat = 3
    static let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium), .foregroundColor: NSColor.white]
}
