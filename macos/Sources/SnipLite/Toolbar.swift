import AppKit

/// A square toolbar button: a symbol, a small color of the grid or the color picker.
final class ToolButton: NSView {
    enum Look { case symbol(String), chip(NSColor), wheel }
    var look: Look { didSet { needsDisplay = true } }
    /// The main action (✓): drawn in the accent color.
    var prominent = false { didSet { needsDisplay = true } }
    /// The mosaic tool's icon, drawn like an SF Symbol of the same size and weight (15 pt
    /// regular: an 18 x 17 canvas, 1.25 pt lines): a rounded square holding a checkerboard.
    static let mosaicIconName = "sniplite.mosaic"

    private static let cachedHueWheel: NSImage = {
        let s: CGFloat = 64
        return NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let c = NSPoint(x: s / 2, y: s / 2), reach = s
            for i in 0..<60 {
                let a0 = CGFloat(i) / 60 * 2 * .pi, a1 = CGFloat(i + 1) / 60 * 2 * .pi + 0.03
                NSColor(hue: CGFloat(i) / 60, saturation: 0.8, brightness: 1, alpha: 1).setFill()
                let p = NSBezierPath()
                p.move(to: c)
                p.line(to: NSPoint(x: c.x + cos(a0) * reach, y: c.y + sin(a0) * reach))
                p.line(to: NSPoint(x: c.x + cos(a1) * reach, y: c.y + sin(a1) * reach))
                p.close()
                p.fill()
            }
            return true
        }
    }()

    /// Every hue round the middle of `r`, inside `clip`: the mark of the color picker.
    static func hueWheel(in r: NSRect, clip: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState()
        clip.addClip()
        cachedHueWheel.draw(in: r)
        NSGraphicsContext.restoreGraphicsState()
    }
    /// The marker's icon: a broad marker as the system's pencil leans (point down left), its
    /// chisel tip over the wide stroke it has drawn; drawn like the other symbols (1.25 pt lines).
    static let markerIconName = "sniplite.marker"
    static let markerIcon: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 17), flipped: true) { _ in
            // drawn on a grid where it covers 17.3 x 17 pt (x 1…18.3, y -0.7…16.25): brought to the
            // size of the symbols beside it (about 15.4 x 15) and into the middle of the box
            let fit = NSAffineTransform()
            fit.translateX(by: 9, yBy: 8.5)
            fit.scale(by: 0.89)
            fit.translateX(by: -9.65, yBy: -7.78)
            fit.concat()
            // the stroke, wide and soft, under the tip
            NSColor.black.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 13.5, width: 10, height: 2.75), xRadius: 0.75, yRadius: 0.75).fill()
            // the marker, leaning 45°: the body up right, the chisel tip down left
            let t = NSAffineTransform()
            t.translateX(by: 10, yBy: 7.6)
            t.rotate(byDegrees: 45)
            NSGraphicsContext.saveGraphicsState()
            t.concat()
            NSColor.black.setStroke()
            let body = NSBezierPath(roundedRect: NSRect(x: -2.7, y: -9, width: 5.4, height: 10.5), xRadius: 1.5, yRadius: 1.5)
            body.lineWidth = 1.25 / 0.89          // 1.25 pt once scaled, as the symbols' lines
            body.stroke()
            // the tip, cut slanting: wide where it meets the body, a flat edge at its end
            let tip = NSBezierPath()
            tip.move(to: NSPoint(x: -2.7, y: 1.5))
            tip.line(to: NSPoint(x: -1.9, y: 5.4))
            tip.line(to: NSPoint(x: 1.9, y: 4.1))
            tip.line(to: NSPoint(x: 2.7, y: 1.5))
            tip.lineWidth = 1.25 / 0.89          // 1.25 pt once scaled, as the symbols' lines
            tip.lineJoinStyle = .round
            tip.stroke()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        img.isTemplate = true
        return img
    }()

    /// The scrolling capture's icon: a long sheet, its top curled to the right and its bottom to the
    /// left, with two pages' lines, the break between them (half-tone) and a scroll bar's thumb.
    /// About 16 x 15.5 pt drawn, as the symbols beside it, the gaps inside it all alike.
    static let longIconName = "sniplite.long"
    static let longIcon = longIcon(line: 1.25)
    /// `line`: thicker for the small white icon in Settings.
    static func longIcon(line: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let l: CGFloat = 4.8, r: CGFloat = 13.2, k: CGFloat = 1.6, t: CGFloat = 1.9, b: CGFloat = 16.1
            func stroke(_ w: CGFloat, _ make: (NSBezierPath) -> Void) {
                let p = NSBezierPath()
                p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round
                make(p)
                p.stroke()
            }
            NSColor.black.setStroke()
            // the left side, the top and its curl; the right side, the bottom and its curl
            stroke(line) { p in
                p.move(to: NSPoint(x: l - k, y: b - 2 * k))
                p.line(to: NSPoint(x: l, y: b - 2 * k))
                p.line(to: NSPoint(x: l, y: t + k))
                p.appendArc(withCenter: NSPoint(x: l + k, y: t + k), radius: k, startAngle: 180, endAngle: 270)
                p.line(to: NSPoint(x: r + k, y: t))
                p.appendArc(withCenter: NSPoint(x: r + k, y: t + k), radius: k, startAngle: 270, endAngle: 450)
                p.line(to: NSPoint(x: r, y: t + 2 * k))
            }
            stroke(line) { p in
                p.appendArc(withCenter: NSPoint(x: r + k, y: t + k), radius: k, startAngle: 270, endAngle: 180, clockwise: true)
                p.line(to: NSPoint(x: r, y: b - k))
                p.appendArc(withCenter: NSPoint(x: r - k, y: b - k), radius: k, startAngle: 0, endAngle: 90)
                p.line(to: NSPoint(x: l - k, y: b))
                p.appendArc(withCenter: NSPoint(x: l - k, y: b - k), radius: k, startAngle: 90, endAngle: 270)
            }
            stroke(line) { $0.appendArc(withCenter: NSPoint(x: l - k, y: b - k), radius: k, startAngle: 90, endAngle: 0, clockwise: true)
                           $0.line(to: NSPoint(x: l, y: b - 2 * k)) }
            for y in [6.1, 9, 11.9] as [CGFloat] {
                NSColor.black.withAlphaComponent(y == 9 ? 0.45 : 1).setStroke()
                // finer than the outline, as the lines inside the symbols beside it
                stroke(line * 0.8) { $0.move(to: NSPoint(x: 6.9, y: y)); $0.line(to: NSPoint(x: 8.8, y: y)) }
            }
            NSColor.black.setStroke()
            stroke(line * 1.2) { $0.move(to: NSPoint(x: 11, y: 7.4)); $0.line(to: NSPoint(x: 11, y: 10.6)) }
            return true
        }
        img.isTemplate = true
        return img
    }

    /// The pin, tilted 45° (head up right, point down left): upright it stood taller than the
    /// other icons.
    static let tiltedPin: NSImage? = {
        guard let pin = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) else { return nil }
        let w = pin.size.width, h = pin.size.height
        let side = ceil((w + h) / sqrt(2))
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let t = NSAffineTransform()
            t.translateX(by: side / 2, yBy: side / 2)
            t.rotate(byDegrees: -45)
            t.concat()
            pin.draw(in: NSRect(x: -w / 2, y: -h / 2, width: w, height: h))
            return true
        }
        img.isTemplate = true
        return img
    }()

    /// SF Symbols at one point size differ in how big they look (a wide rectangle, a small "A",
    /// a full circle). Each gets the point size that makes its drawn part about as big as the
    /// others' (the square root of its area near 15.5 pt), no taller than about 16 pt; kept within
    /// 14.5-15.5 pt, as a symbol's lines grow with its size and theirs should look alike.
    static func pointSize(for name: String) -> CGFloat {
        if let p = pointSizes[name] { return p }
        var p: CGFloat = 15
        if let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)),
           let ink = inkRect(img), ink.width > 0, ink.height > 0 {
            p = min(15.5, max(14.5, min(15 * 15.5 / sqrt(ink.width * ink.height), 15 * 16 / ink.height)))
            if name == "xmark" { p = 14.5 }                    // its lines are the thickest
        }
        pointSizes[name] = p
        return p
    }
    private static var pointSizes: [String: CGFloat] = [:]

    /// The drawn (non-transparent) part of an image, in its own points (y up).
    private static func inkRect(_ img: NSImage) -> CGRect? {
        let k: CGFloat = 8
        let w = Int(ceil(img.size.width * k)), h = Int(ceil(img.size.height * k))
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: k, y: k)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        img.draw(in: NSRect(origin: .zero, size: img.size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where data[(y * w + x) * 4 + 3] > 64 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxY >= minY else { return nil }
        // the rows run from the top
        return CGRect(x: CGFloat(minX) / k, y: CGFloat(h - 1 - maxY) / k,
                      width: CGFloat(maxX - minX + 1) / k, height: CGFloat(maxY - minY + 1) / k)
    }
    static let mosaicIcon: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 17), flipped: false) { _ in
            let frame = NSRect(x: 1.75, y: 1.25, width: 14.5, height: 14.5)
            let outline = NSBezierPath(roundedRect: frame, xRadius: 3.4, yRadius: 3.4)
            outline.lineWidth = 1.25
            NSColor.black.setStroke()
            outline.stroke()
            // a checkerboard of half-tone squares inside: reads as mosaic, weighs like the others
            let inner = frame.insetBy(dx: 0.6, dy: 0.6)
            let cell = inner.width / 4
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: inner, xRadius: 2.8, yRadius: 2.8).addClip()
            NSColor.black.withAlphaComponent(0.45).setFill()
            for i in 0..<4 { for j in 0..<4 where (i + j) % 2 == 0 {
                NSRect(x: inner.minX + CGFloat(i) * cell, y: inner.minY + CGFloat(j) * cell, width: cell, height: cell).fill()
            } }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        img.isTemplate = true
        return img
    }()
    /// What it does, shown by the toolbar while the mouse is on it.
    var tip: String? { didSet { setAccessibilityHelp(tip) } }
    var selected = false { didSet { needsDisplay = true } }
    var enabled = true { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    /// Only a picture of itself (the preview in Settings): nothing under the mouse.
    var inert = false
    private var hover = false { didSet { needsDisplay = true } }
    private lazy var image: NSImage? = {
        guard case .symbol(let name) = look else { return nil }
        if name == ToolButton.mosaicIconName { return ToolButton.mosaicIcon }
        if name == ToolButton.markerIconName { return ToolButton.markerIcon }
        if name == ToolButton.longIconName { return ToolButton.longIcon }
        if name == "pin" { return ToolButton.tiltedPin }
        // the pen's scribble is drawn finer than the other symbols: one weight up, its lines match
        let weight: NSFont.Weight = name == "scribble" ? .medium : .regular
        let cfg = NSImage.SymbolConfiguration(pointSize: ToolButton.pointSize(for: name), weight: weight)
        return NSImage(systemSymbolName: name, accessibilityDescription: tip)?.withSymbolConfiguration(cfg)
    }()

    /// The middle of what is drawn of the image. Symbols sit off the middle of their own frames (an
    /// arrow below its box, a tilted pin), by up to 1.6 pt: they are lined up by this instead.
    private lazy var inkMiddle: CGPoint? = {
        guard case .symbol(let name) = look, let img = image else { return nil }
        if let p = ToolButton.inkMiddles[name] { return p }
        let p = ToolButton.inkRect(img).map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: img.size.width / 2, y: img.size.height / 2)
        ToolButton.inkMiddles[name] = p
        return p
    }()
    private static var inkMiddles: [String: CGPoint] = [:]

    init(_ look: Look, tip: String?, size: CGFloat = 32) {
        self.look = look
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        self.tip = tip
        setAccessibilityHelp(tip)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { hover = false }
    }
    override func mouseEntered(with event: NSEvent) { hover = !inert }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { enclosingToolbar?.tipPressed() }
    override func mouseUp(with event: NSEvent) {
        if enabled, bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { accessibilityHelp() }
    override func isAccessibilityEnabled() -> Bool { enabled }
    override func accessibilityPerformPress() -> Bool {
        guard enabled else { return false }
        onClick?()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 2, dy: 2)
        switch look {
        case .chip, .wheel:
            // a small color of the grid (the one in use shows in the large swatch, not here), or the
            // color picker: a wheel of every hue; a faint ring under the mouse
            let d = bounds.insetBy(dx: 3, dy: 1.5)
            let p = NSBezierPath(roundedRect: d, xRadius: 2.5, yRadius: 2.5)
            if case .chip(let c) = look { c.setFill(); p.fill() } else { ToolButton.hueWheel(in: d, clip: p) }
            NSColor.black.withAlphaComponent(0.25).setStroke(); p.lineWidth = 1; p.stroke()
            if hover {
                NSColor.labelColor.withAlphaComponent(0.35).setStroke()
                let o = NSBezierPath(roundedRect: d.insetBy(dx: -1.5, dy: -1.5), xRadius: 3.5, yRadius: 3.5)
                o.lineWidth = 1
                o.stroke()
            }
            return
        default: break
        }
        if selected || (hover && enabled) {
            (selected ? Palette.accent.withAlphaComponent(0.18) : NSColor.labelColor.withAlphaComponent(0.08)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        }
        switch look {
        case .symbol:
            guard let img = image else { return }
            let tint: NSColor = !enabled ? .tertiaryLabelColor : (selected || prominent ? Palette.accent : NSColor.labelColor)
            let tinted = NSImage(size: img.size, flipped: false) { rect in
                img.draw(in: rect); tint.set(); rect.fill(using: .sourceIn); return true
            }
            // drawn at their own size: SF Symbols of one size and weight are balanced already, and
            // scaling one would thin its lines
            let s = img.size, m = inkMiddle ?? CGPoint(x: s.width / 2, y: s.height / 2)
            // on whole device pixels: between two, the lines blur (most on a 1x display)
            let k = max(1, abs(NSGraphicsContext.current?.cgContext.userSpaceToDeviceSpaceTransform.a ?? 2))
            func snap(_ v: CGFloat) -> CGFloat { (v * k).rounded() / k }
            tinted.draw(in: NSRect(x: snap(bounds.midX - m.x), y: snap(bounds.midY - m.y), width: s.width, height: s.height))
        case .chip, .wheel: break                          // drawn above
        }
    }
}

/// The toolbar beside the selection: the tools, then the commands; a second row of sizes and colors.
final class Toolbar: NSView {
    enum Command { case undo, redo, long, ocr, ocrCopy, pin, save, close, ok }

    var onTool: ((Tool?) -> Void)?
    var onCommand: ((Command) -> Void)?
    /// A color picked (`live`: from the color picker, as it moves).
    var onColor: ((NSColor, Bool) -> Void)?
    var onWidth: ((CGFloat) -> Void)?
    var onOpacity: ((CGFloat) -> Void)?
    /// The color in use, large, at its opacity; the opacity's slider after the colors.
    private let swatch = CurrentSwatch()
    private var opacity: CGFloat = 1
    private let opacitySlider = OpacitySlider(frame: NSRect(x: 0, y: 0, width: 74, height: 28))
    private let opacityValue = NSTextField(labelWithString: "100%")
    var onMosaicMode: ((MosaicMode) -> Void)?
    var onLineStyle: ((LineStyle) -> Void)?
    /// The line style: one button showing the one in use; a click opens a menu of them all, the
    /// wheel over it steps through them.
    private let styleButton = LineStyleButton()
    private(set) var lineStyle: LineStyle = .solid
    var onCornerRadius: ((CGFloat) -> Void)?
    private let radiusButton = RadiusButton()
    private(set) var cornerRadius: CGFloat = Prefs.shared.rectRadius
    var onMosaicSolid: ((Bool) -> Void)?
    /// The toolbar changed size (the second row's buttons depend on the tool and mosaic mode).
    var onResize: (() -> Void)?

    private var toolButtons: [Tool: ToolButton] = [:]
    private var commandButtons: [Command: ToolButton] = [:]
    private var colorButtons: [ToolButton] = []
    private let sizeSlider = SizeSlider(frame: NSRect(x: 0, y: 0, width: 74, height: 28))
    private let sizeValue = NSTextField(labelWithString: "")
    private var modeButtons: [MosaicMode: ToolButton] = [:]
    private var paletteSeps: [NSView] = []
    private(set) var color = Prefs.shared.color
    private(set) var mosaicMode = Prefs.shared.mosaicMode
    private(set) var mosaicSolid = Prefs.shared.mosaicSolid
    /// The hide tool covers with mosaic or with a color: two buttons after box and brush, the one in
    /// use lit; the colors show only for the second.
    private let mosaicSwatch = ToolButton(.symbol(ToolButton.mosaicIconName), tip: L.t("coverMosaic"), size: 32)
    private let fillButton = ToolButton(.symbol("paintpalette"), tip: L.t("coverColor"), size: 32)
    private let mainRow = NSView()
    private var rows: [NSView] = []
    private var seps: [NSView] = []

    /// Light or dark like the system: layer colors do not follow it by themselves.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    /// The tint over the glass, as dense as Settings says (Prefs.toolbarGlass).
    static func tint(dark: Bool) -> CGColor {
        NSColor(white: dark ? 0.1 : 1, alpha: 1 - Prefs.shared.toolbarGlass).cgColor
    }

    private func applyAppearance() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        for r in rows {
            // without the glass (no picture to blur), solid
            r.layer?.backgroundColor = backdrop == nil
                ? (dark ? NSColor(white: 0.16, alpha: 0.97) : NSColor(white: 0.98, alpha: 0.98)).cgColor : nil
            r.layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.12)).cgColor
        }
        // over the glass: the screen shows through, softly, the buttons stay clear
        for t in tints { t.backgroundColor = Self.tint(dark: dark) }
        for v in seps { v.layer?.backgroundColor = (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.16).cgColor }
        for v in rows { v.subviews.forEach { $0.needsDisplay = true } }
    }
    private let paletteRow = NSView()

    // MARK: tips

    /// The sliders' tips: their name and value now.
    private var sliderTips: [(NSView, () -> String)] = []
    private var shownTip = ""
    private let tipView = ToolTip()
    private var tipTarget: NSView?
    /// Pressed: its tip stays away until the mouse has been elsewhere.
    private var tipQuiet: NSView?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { updateTip(at: convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { updateTip(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { updateTip(at: nil) }
    override var isHidden: Bool { didSet { if isHidden { updateTip(at: nil) } } }
    override func viewWillMove(toSuperview v: NSView?) { super.viewWillMove(toSuperview: v); if v == nil { tipView.removeFromSuperview() } }

    /// The tip of what is under `p` (in the toolbar), at once: the system's own come after a wait.
    func updateTip(at p: CGPoint?) {
        var hit: (NSView, String)?
        if let p, !isHidden {
            for row in rows where !row.isHidden {
                for v in row.subviews where !v.isHidden && v.convert(v.bounds, to: self).contains(p) {
                    if let s = (v as? ToolButton)?.tip ?? sliderTips.first(where: { $0.0 === v })?.1() { hit = (v, s) }
                }
            }
        }
        if hit?.0 !== tipQuiet { tipQuiet = nil }
        guard let (v, s) = hit, v !== tipQuiet, let host = superview else {
            tipTarget = nil
            tipView.isHidden = true
            return
        }
        if v === tipTarget, !tipView.isHidden, s == shownTip { return }
        tipTarget = v
        shownTip = s
        if tipView.superview !== host { host.addSubview(tipView, positioned: .above, relativeTo: self) }
        tipView.show(s)
        // outside the toolbar on its row's side (one row: under it); with no room there, beyond the
        // other side of the whole toolbar, so it never covers a row
        let row = v.superview === paletteRow ? paletteRow : mainRow
        let b = v.convert(v.bounds, to: host), size = tipView.frame.size, gap: CGFloat = 6
        let room = host.bounds.insetBy(dx: 0, dy: 2)
        let under = frame.maxY + gap, over = frame.minY - gap - size.height
        let below = paletteRow.isHidden || row.frame.minY > 0
        let fits = { (y: CGFloat) in y >= room.minY && y + size.height <= room.maxY }
        let first = below ? under : over, second = below ? over : under
        let y = fits(first) || !fits(second) ? first : second
        let x = min(max(host.bounds.minX + 4, b.midX - size.width / 2), host.bounds.maxX - size.width - 4)
        tipView.setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
        tipView.isHidden = false
    }

    /// A slider's value changed (dragged, or the wheel): its tip, if shown, says the new one.
    private func refreshTip() {
        guard tipTarget != nil, !tipView.isHidden, let w = window else { return }
        updateTip(at: convert(w.mouseLocationOutsideOfEventStream, from: nil))
    }

    func tipPressed() {
        tipQuiet = tipTarget
        tipTarget = nil
        tipView.isHidden = true
    }

    private var glasses: [NSView] = []
    private var tints: [CALayer] = []
    private var dims: [CAShapeLayer] = []

    /// The capture area, in the capture screen's coordinates: the screen is dimmed round it, and
    /// so is the glass, except over it.
    var undimmed: CGRect = .null { didSet { if undimmed != oldValue { refreshGlass() } } }

    /// The capture screen's picture, blurred, at any size covering the whole screen: each row
    /// shows the part under it, as frosted glass. Nil: solid rows.
    var backdrop: CGImage? { didSet { applyAppearance(); refreshGlass() } }

    // moved either way (`frame = …` does not go through setFrameOrigin): the glass follows
    override func setFrameOrigin(_ p: NSPoint) { super.setFrameOrigin(p); refreshGlass() }
    override var frame: NSRect { didSet { if frame.origin != oldValue.origin { refreshGlass() } } }

    /// The part of the backdrop under each row (pure GPU contentsRect UV shift, zero cropping).
    func refreshGlass() {
        for (i, (row, g)) in zip(rows, glasses).enumerated() {
            g.isHidden = backdrop == nil
            guard let img = backdrop, let sv = superview, sv.bounds.width > 0, sv.bounds.height > 0 else { continue }
            let r = row.convert(row.bounds, to: sv)                    // the capture screen is flipped, as the picture
            let iw = sv.bounds.width, ih = sv.bounds.height
            let clipped = r.intersection(sv.bounds)
            let hole = g.convert(undimmed, from: sv)
            let d = CGMutablePath()
            d.addRect(g.bounds)
            if !undimmed.isNull { d.addRect(hole.intersection(g.bounds)) }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            if clipped.isEmpty {
                g.layer?.contents = nil
            } else {
                if (g.layer?.contents as AnyObject?) !== img { g.layer?.contents = img }
                g.layer?.contentsRect = CGRect(x: clipped.minX / iw, y: (ih - clipped.maxY) / ih,
                                               width: clipped.width / iw, height: clipped.height / ih)
            }
            dims[i].frame = g.bounds
            dims[i].path = d
            CATransaction.commit()
            // the shadow follows the row's shape (its own layer has no background to cast it)
            row.layer?.shadowPath = CGPath(roundedRect: row.bounds, cornerWidth: 8, cornerHeight: 8, transform: nil)
        }
    }
    private(set) var tool: Tool?
    private let unit: CGFloat = 32
    /// One color of the grid (two rows of five, as tall as the row together).
    static let chipSize = CGSize(width: 18, height: 14)

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for row in [mainRow, paletteRow] {
            row.wantsLayer = true
            rows.append(row)
            row.layer?.cornerRadius = 8
            row.layer?.borderWidth = 0.5
            row.shadow = NSShadow()
            row.layer?.shadowOpacity = 0.25; row.layer?.shadowRadius = 6; row.layer?.shadowOffset = CGSize(width: 0, height: -2)
            // frosted glass: the capture under the row, blurred (`backdrop`), under a light tint
            let glass = NSView(frame: row.bounds)
            glass.autoresizingMask = [.width, .height]
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 8
            glass.layer?.masksToBounds = true
            glass.layer?.contentsGravity = .resize
            // the capture screen's dim, where it is dimmed (not over the area), then the tint
            let dim = CAShapeLayer()
            dim.fillColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.4)
            dim.fillRule = .evenOdd
            glass.layer?.addSublayer(dim)
            let tint = CALayer()
            tint.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            tint.frame = glass.bounds
            glass.layer?.addSublayer(tint)
            glasses.append(glass)
            dims.append(dim)
            tints.append(tint)
            row.addSubview(glass)
            addSubview(row)
        }
        var x: CGFloat = 4
        func place(_ b: ToolButton, in row: NSView) { b.frame.origin = CGPoint(x: x, y: 2); row.addSubview(b); x += b.frame.width }
        func gap() {
            let s = NSView(frame: NSRect(x: x + 4, y: 9, width: 1, height: unit - 14))
            s.wantsLayer = true; seps.append(s)
            mainRow.addSubview(s); x += 9
        }
        for t in Tool.allCases {
            let b = ToolButton(.symbol(t.symbol), tip: t.tip, size: unit)
            b.onClick = { [weak self] in self?.select(self?.tool == t ? nil : t) }
            toolButtons[t] = b; place(b, in: mainRow)
        }
        gap()
        let cmds: [(Command, String, String)] = [
            (.undo, "arrow.uturn.backward", L.t("undo")), (.redo, "arrow.uturn.forward", L.t("redo")),
        ]
        let cmds2: [(Command, String, String)] = [
            (.ocr, "text.viewfinder", L.t("ocr")), (.ocrCopy, "list.clipboard", L.t("ocrCopy")),
        ]
        let cmds3: [(Command, String, String)] = [
            (.pin, "pin", L.t("pin")), (.save, "square.and.arrow.down", L.t("save")),
            (.close, "xmark", L.t("close")), (.ok, "square.on.square", L.t("ok")),   // copy: the main action
        ]
        // typed out: older compilers cannot infer this through the ternary and enumerated()
        // the scrolling capture first in its group, as on Windows
        let long: [(Command, String, String)] = Prefs.shared.longButton ? [(.long, ToolButton.longIconName, L.t("long"))] : []
        let groups: [[(Command, String, String)]] = Prefs.shared.ocrEnabled ? [cmds, long + cmds2, cmds3] : [cmds, long + cmds3]
        for (i, group) in groups.enumerated() {
            if i > 0 { gap() }
            for (c, sym, tip) in group {
                let b = ToolButton(.symbol(sym), tip: tip, size: unit)
                b.onClick = { [weak self] in self?.onCommand?(c) }
                b.prominent = c == .ok
                commandButtons[c] = b; place(b, in: mainRow)
            }
        }
        mainRow.frame = NSRect(x: 0, y: 0, width: x + 4, height: unit + 4)

        // second row: sizes | mosaic modes (mosaic tool only) | colors; laid out by layoutPalette()
        sizeSlider.onChange = { [weak self] in self?.slid() }
        sliderTips.append((sizeSlider, { [unowned self] in String(format: L.t("sizeTip"), self.valueText(self.sizeSlider.value)) }))
        sizeValue.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        sizeValue.textColor = .labelColor                  // readable over the glass too
        sizeValue.alignment = .left
        sizeValue.frame = NSRect(x: 0, y: 0, width: 38, height: 16)
        paletteRow.addSubview(sizeSlider)
        paletteRow.addSubview(sizeValue)
        let modes: [(MosaicMode, String, String)] = [
            (.rect, "square.dashed", L.t("mosaicRect")),
            (.brush, "paintbrush", L.t("mosaicBrush")),
        ]
        for (m, sym, tip) in modes {
            let b = ToolButton(.symbol(sym), tip: tip, size: unit)
            b.onClick = { [weak self] in self?.setMosaicMode(m) }
            modeButtons[m] = b; paletteRow.addSubview(b)
        }
        styleButton.onClick = { [weak self] in self?.showStyleMenu() }
        styleButton.onStep = { [weak self] d in self?.stepLineStyle(d) }
        sliderTips.append((styleButton, { L.t("lineStyle") }))
        paletteRow.addSubview(styleButton)
        radiusButton.onClick = { [weak self] in
            guard let self else { return }
            self.setCornerRadius(self.cornerRadius > 0 ? 0 : 8)
        }
        radiusButton.onStep = { [weak self] d in self?.stepCornerRadius(d) }
        sliderTips.append((radiusButton, { [weak self] in
            String(format: L.t("cornerRadiusTip"), "\(Int((self?.cornerRadius ?? 0).rounded()))")
        }))
        paletteRow.addSubview(radiusButton)
        for _ in 0..<5 {
            let sep = NSView(frame: NSRect(x: 0, y: 9, width: 1, height: unit - 14))
            sep.wantsLayer = true; seps.append(sep)
            paletteSeps.append(sep); paletteRow.addSubview(sep)
        }
        for c in Palette.colors {
            let b = ToolButton(.chip(c), tip: nil, size: Toolbar.chipSize.width)
            b.frame.size = Toolbar.chipSize
            b.onClick = { [weak self] in self?.pick(c, live: false) }
            colorButtons.append(b); paletteRow.addSubview(b)
        }
        let wheel = ToolButton(.wheel, tip: L.t("moreColors"), size: Toolbar.chipSize.width)
        wheel.frame.size = Toolbar.chipSize
        wheel.onClick = { [weak self] in self?.openColorPanel() }
        colorButtons.append(wheel); paletteRow.addSubview(wheel)
        mosaicSwatch.onClick = { [weak self] in self?.setMosaicSolid(false) }
        paletteRow.addSubview(mosaicSwatch)
        fillButton.onClick = { [weak self] in self?.setMosaicSolid(true) }
        paletteRow.addSubview(fillButton)
        paletteRow.addSubview(swatch)
        sliderTips.append((opacitySlider, { [unowned self] in String(format: L.t("opacityTip"), "\(Int((self.opacity * 100).rounded()))%") }))
        opacitySlider.onChange = { [weak self] in
            guard let self else { return }
            self.opacity = self.opacitySlider.value
            self.showOpacity(self.opacity)
            self.refreshPalette()
            self.onOpacity?(self.opacity)
        }
        opacityValue.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        opacityValue.textColor = .labelColor                  // readable over the glass too
        opacityValue.frame = NSRect(x: 0, y: 0, width: 36, height: 16)
        paletteRow.addSubview(opacitySlider)
        paletteRow.addSubview(opacityValue)
        paletteRow.frame.origin = CGPoint(x: 0, y: unit + 10)
        paletteRow.isHidden = true
        layoutPalette()
        setFrameSize(NSSize(width: mainRow.frame.width, height: mainRow.frame.height))
        setWidth(Prefs.shared.width(for: .rect))
        // light or dark as the rest of Fastsnip (Prefs.theme)
        applyAppearance()
    }

    /// Places the second row's buttons for the current tool.
    private func layoutPalette() {
        var x: CGFloat = 4
        func put(_ v: NSView) { v.frame.origin = CGPoint(x: x, y: 2); v.isHidden = false; x += v.frame.width }
        func sep(_ i: Int) { paletteSeps[i].frame.origin = CGPoint(x: x + 4, y: 9); paletteSeps[i].isHidden = false; x += 9 }
        // sizes: what they look like follows the tool; none for a mosaic box or a color box
        let sizesApply = tool != .mosaic || mosaicMode == .brush
        if sizesApply {
            // the size: a slider up to this tool's limit, and its value
            sizeSlider.maxValue = Annotation.maxWidth(tool ?? .rect)
            sizeSlider.frame.origin = CGPoint(x: x - 3, y: (unit + 4 - sizeSlider.frame.height) / 2)
            sizeSlider.isHidden = false
            x += sizeSlider.frame.width - 3          // the value just past the largest knob
            // as wide as the widest value this tool shows: no blank after it, no jumping while dragging
            let widest = valueText(Annotation.maxWidth(tool ?? .rect))
            let w = ceil(NSAttributedString(string: widest, attributes: [.font: sizeValue.font as Any]).size().width) + 2
            sizeValue.frame = NSRect(x: x, y: (unit + 4 - sizeValue.frame.height) / 2, width: w, height: sizeValue.frame.height)
            sizeValue.isHidden = false
            x += w
            sep(0)
        } else {
            sizeSlider.isHidden = true
            sizeValue.isHidden = true
            paletteSeps[0].isHidden = true
        }
        // the line style (solid, dashed, dotted, dash-dot): for the shapes and the pen
        if tool?.hasLineStyle == true {
            put(styleButton)
            if tool == .rect {
                put(radiusButton)
            } else {
                radiusButton.isHidden = true
            }
            sep(3)
        } else {
            styleButton.isHidden = true
            radiusButton.isHidden = true
            paletteSeps[3].isHidden = true
        }
        if tool == .mosaic {
            for m in [MosaicMode.rect, .brush] { put(modeButtons[m]!) }
            sep(1)
            put(mosaicSwatch)
            put(fillButton)
        } else {
            modeButtons.values.forEach { $0.isHidden = true }
            fillButton.isHidden = true
            paletteSeps[1].isHidden = true
        }
        let colorsShown = tool != .mosaic || mosaicSolid
        if tool == .mosaic && mosaicSolid { sep(2) } else { paletteSeps[2].isHidden = true }
        // what is drawn with: the color in use, large; then the colors in two rows of five, the
        // color picker last; then the opacity (for the hide tool, only when it covers with a color)
        if tool != .mosaic { mosaicSwatch.isHidden = true }
        for v in [swatch, opacitySlider, opacityValue] as [NSView] { v.isHidden = !colorsShown }
        colorButtons.forEach { $0.isHidden = !colorsShown }
        if colorsShown {
            swatch.frame = NSRect(x: x + 2, y: (unit + 4 - CurrentSwatch.side) / 2, width: CurrentSwatch.side, height: CurrentSwatch.side)
            x += CurrentSwatch.side + 8
            for (i, b) in colorButtons.enumerated() {
                let col = CGFloat(i % 5), top = i < 5                // the row is not flipped: the first five above
                b.frame.origin = CGPoint(x: x + col * Toolbar.chipSize.width, y: top ? 18.5 : 4.5)
            }
            x += 5 * Toolbar.chipSize.width
            sep(4)
            opacitySlider.frame.origin = CGPoint(x: x - 6, y: (unit + 4 - opacitySlider.frame.height) / 2)
            x += opacitySlider.frame.width - 6 - 2   // its knob is smaller: the value closer
            let w = ceil(NSAttributedString(string: "100%", attributes: [.font: opacityValue.font as Any]).size().width) + 2
            opacityValue.frame = NSRect(x: x, y: (unit + 4 - opacityValue.frame.height) / 2, width: w, height: opacityValue.frame.height)
            x += w
        } else {
            paletteSeps[4].isHidden = true
        }
        paletteRow.frame.size = NSSize(width: x + 4, height: unit + 4)
        refreshGlass()
        refreshPalette()
    }

    /// What is in use: the box or brush, mosaic or color, the line style, the color and opacity.
    private func refreshPalette() {
        for (m, b) in modeButtons { b.selected = m == mosaicMode }
        styleButton.show(lineStyle)
        radiusButton.value = cornerRadius
        let colorUsed = tool != .mosaic || mosaicSolid
        swatch.show(color, opacity: opacity)
        mosaicSwatch.selected = !colorUsed
        fillButton.selected = colorUsed
        opacitySlider.color = color
    }

    func setMosaicMode(_ m: MosaicMode, notify: Bool = true) {
        mosaicMode = m
        Prefs.shared.mosaicMode = m
        layoutPalette()
        fitSize()
        if notify { onMosaicMode?(m) }
        onResize?()
    }

    /// The line styles in a menu under the button, each row drawn with its look; the one in use checked.
    func showStyleMenu() {
        let m = NSMenu()
        for st in LineStyle.allCases {
            let i = NSMenuItem()
            i.view = StyleMenuRow(st, current: st == lineStyle) { [weak self] in self?.setLineStyle(st) }
            m.addItem(i)
        }
        tipPressed()
        // under the button (it is not flipped: its bottom is y 0)
        m.popUp(positioning: nil, at: NSPoint(x: -6, y: styleButton.isFlipped ? styleButton.bounds.maxY + 4 : -4), in: styleButton)
    }

    /// The next line style (`d` > 0) or the one before, round from the last to the first and back,
    /// the button's line sliding in from where the wheel goes.
    private func stepLineStyle(_ d: Int) {
        let all = LineStyle.allCases
        let i = all.firstIndex(of: lineStyle) ?? 0
        let next = all[((i + d) % all.count + all.count) % all.count]
        styleButton.show(next, from: d > 0 ? .below : .above)
        setLineStyle(next)
    }

    /// The line style shown (`notify`: as chosen here, for the next drawing and a selected one).
    func setLineStyle(_ s: LineStyle, notify: Bool = true) {
        lineStyle = s
        refreshPalette()
        if notify { onLineStyle?(s) }
    }

    /// Corner radius for rectangles (`notify`: as chosen here, for the next drawing and a selected one).
    func setCornerRadius(_ r: CGFloat, notify: Bool = true) {
        let clamped = min(Annotation.maxCornerRadius, max(0, r.rounded()))
        cornerRadius = clamped
        radiusButton.value = clamped
        if notify { onCornerRadius?(clamped) }
    }

    private func stepCornerRadius(_ d: Int) {
        let step: CGFloat = cornerRadius >= 12 ? 2 : 1
        setCornerRadius(cornerRadius + CGFloat(d) * step)
    }

    func setMosaicSolid(_ on: Bool, notify: Bool = true) {
        mosaicSolid = on
        Prefs.shared.mosaicSolid = on
        layoutPalette()                      // the opacity slider comes and goes with the color
        fitSize()
        if notify { onMosaicSolid?(on) }
        onResize?()
    }

    func setOpacity(_ o: CGFloat) {
        opacity = o
        opacitySlider.value = o
        showOpacity(o)
        refreshPalette()
    }

    private func showOpacity(_ o: CGFloat) { opacityValue.stringValue = "\(Int((o * 100).rounded()))%"; refreshTip() }

    /// A color chosen here: for the next drawing and a selected one; with the hide tool, it covers
    /// with that color instead of mosaic.
    private func pick(_ c: NSColor, live: Bool) {
        color = c
        onColor?(c, live)
        if tool == .mosaic && !mosaicSolid { setMosaicSolid(true) } else { refreshPalette() }
    }

    /// The color picker of macOS, for any other color; above the capture screen.
    private func openColorPanel() {
        tipPressed()
        let p = NSColorPanel.shared
        p.setTarget(nil); p.setAction(nil)
        p.showsAlpha = false                               // the opacity is the swatch's
        p.isContinuous = true
        p.color = color
        p.setTarget(self)
        p.setAction(#selector(colorPanelChanged(_:)))
        p.level = NSWindow.Level(rawValue: (window?.level.rawValue ?? 0) + 1)
        p.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        p.orderFront(nil)
    }

    @objc private func colorPanelChanged(_ p: NSColorPanel) {
        guard let c = p.color.usingColorSpace(.sRGB)?.withAlphaComponent(1) else { return }
        pick(c, live: true)
    }

    /// Shared toolbar reused across captures: avoids rebuilding ~35 AppKit/CoreUI views on every
    /// capture (faster edit entry + lower `Malloc Small` heap fragmentation). Rebuilt automatically
    /// if the app language or toolbar button visibility settings change.
    private struct CacheKey: Equatable {
        let lang: String
        let longButton: Bool
        let ocrEnabled: Bool
    }
    private static var cached: Toolbar?
    private static var cachedKey: CacheKey?

    static func acquire() -> Toolbar {
        let key = CacheKey(lang: Prefs.shared.language, longButton: Prefs.shared.longButton, ocrEnabled: Prefs.shared.ocrEnabled)
        if let tb = cached, cachedKey == key {
            tb.resetForCapture()
            return tb
        }
        let tb = Toolbar()
        cached = tb
        cachedKey = key
        return tb
    }

    private func resetForCapture() {
        onTool = nil; onCommand = nil; onColor = nil; onWidth = nil; onOpacity = nil
        onMosaicMode = nil; onLineStyle = nil; onCornerRadius = nil; onMosaicSolid = nil; onResize = nil
        removeFromSuperview()
        isHidden = true
        undimmed = .null
        backdrop = nil
        select(nil)
        setPaletteAbove(false)
        setColor(Prefs.shared.color)
        setOpacity(1)
        setWidth(Prefs.shared.width(for: .rect))
        setLineStyle(.solid, notify: false)
        setMosaicMode(Prefs.shared.mosaicMode, notify: false)
        setMosaicSolid(Prefs.shared.mosaicSolid, notify: false)
        setCornerRadius(Prefs.shared.rectRadius, notify: false)
        setEnabled(.undo, false)
        setEnabled(.redo, false)
        setEnabled(.long, true)
        tipTarget = nil
        tipQuiet = nil
        shownTip = ""
        tipView.removeFromSuperview()
        applyAppearance()
    }

    /// Releases the blurred backdrop, layer contents, and closures when a capture finishes.
    func teardown() {
        onTool = nil; onCommand = nil; onColor = nil; onWidth = nil; onOpacity = nil
        onMosaicMode = nil; onLineStyle = nil; onCornerRadius = nil; onMosaicSolid = nil; onResize = nil
        backdrop = nil
        undimmed = .null
        for g in glasses { g.layer?.contents = nil }
        tipView.removeFromSuperview()
        removeFromSuperview()
    }

    /// The capture is over: the color picker goes with it (it does not keep its target alive).
    static func closeFloating() {
        guard NSColorPanel.sharedColorPanelExists else { return }
        let p = NSColorPanel.shared
        p.setTarget(nil); p.setAction(nil)
        p.level = .floating
        p.orderOut(nil)
    }

    /// The two rows in their order (the palette on top when the toolbar is above the selection),
    /// and the toolbar exactly as big as both: a row outside it would show but take no clicks.
    private func fitSize() {
        let gap: CGFloat = 6
        if paletteAbove && !paletteRow.isHidden {
            paletteRow.frame.origin.y = 0
            mainRow.frame.origin.y = paletteRow.frame.height + gap
        } else {
            mainRow.frame.origin.y = 0
            paletteRow.frame.origin.y = mainRow.frame.height + gap
        }
        let rows = paletteRow.isHidden ? [mainRow] : [mainRow, paletteRow]
        setFrameSize(NSSize(width: rows.map(\.frame.maxX).max() ?? 0, height: rows.map(\.frame.maxY).max() ?? 0))
        refreshGlass()
    }

    private var paletteAbove = false

    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func mouseDown(with event: NSEvent) {}     // between its buttons: nothing, not a drawing under it
    /// The wheel over the toolbar: only its sliders take it (each its own value); elsewhere on it,
    /// nothing, rather than the size of the tool, as on the capture screen.
    override func scrollWheel(with event: NSEvent) {}

    var fullHeight: CGFloat { paletteRow.frame.maxY }

    func select(_ t: Tool?) {
        tool = t
        for (k, b) in toolButtons { b.selected = k == t }
        paletteRow.isHidden = t == nil
        layoutPalette()
        fitSize()
        onTool?(t)
    }

    /// When the toolbar sits above the selection the palette goes on top of the buttons.
    func setPaletteAbove(_ above: Bool) {
        paletteAbove = above
        fitSize()
    }

    func setColor(_ c: NSColor) { color = c; refreshPalette() }
    /// Marks the size button matching the width, if one does (the wheel sets widths in between).
    func setWidth(_ w: CGFloat) {
        sizeSlider.value = w
        showValue(w)
    }

    /// The value beside the slider, in what the tool shows: points of text, the width of a
    /// number's circle, the width of a line or a brush.
    private func showValue(_ w: CGFloat) { sizeValue.stringValue = valueText(w); refreshTip() }

    private func valueText(_ w: CGFloat) -> String {
        switch tool {
        case .text: return "\(Int(Annotation.fontSize(for: w).rounded())) pt"
        case .number: return "\(Int((Annotation.numberRadius(w) * 2).rounded()))"
        case .marker: return "\(Int(w * 4))"
        case .mosaic: return "\(Int(Annotation.brushWidth(w)))"
        default: return "\(Int(w))"
        }
    }

    private func slid() {
        let w = sizeSlider.value.rounded()
        showValue(w)
        onWidth?(w)
    }
    func setEnabled(_ c: Command, _ on: Bool) { commandButtons[c]?.enabled = on }
    /// A command's tip, when it changes with what can be done (why it is off).
    func setTip(_ c: Command, _ tip: String) { commandButtons[c]?.tip = tip }
}

/// The size slider: a wedge track, thin on the left and thick on the right (small to big), and a
/// knob that grows with the value, so the slider itself shows the size being set.
final class SizeSlider: NSView {
    var minValue: CGFloat = 1
    var maxValue: CGFloat = 40 { didSet { needsDisplay = true } }
    var value: CGFloat = 3 { didSet { needsDisplay = true } }
    var onChange: (() -> Void)?

    private let knobMin: CGFloat = 8, knobMax: CGFloat = 20
    private var inset: CGFloat { knobMax / 2 + 1 }
    private var fraction: CGFloat { maxValue > minValue ? (min(max(value, minValue), maxValue) - minValue) / (maxValue - minValue) : 0 }
    private var knobX: CGFloat { inset + (bounds.width - inset * 2) * fraction }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { accessibilityHelp() }

    override func draw(_ dirtyRect: NSRect) {
        let midY = bounds.midY, x0 = inset, x1 = bounds.width - inset
        let thin: CGFloat = 1.5, thick: CGFloat = 5
        // the wedge: half height grows from `thin` to `thick` from left to right
        // rounded at both ends: a small cap on the thin end, a big one on the thick end
        func wedge(to x: CGFloat) -> NSBezierPath {
            let t = (x - x0) / max(1, x1 - x0)
            let h = thin + (thick - thin) * t
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x0, y: midY - thin))
            p.line(to: NSPoint(x: x, y: midY - h))
            p.appendArc(withCenter: NSPoint(x: x, y: midY), radius: h, startAngle: 270, endAngle: 90, clockwise: false)
            p.line(to: NSPoint(x: x0, y: midY + thin))
            p.appendArc(withCenter: NSPoint(x: x0, y: midY), radius: thin, startAngle: 90, endAngle: 270, clockwise: false)
            p.close()
            return p
        }
        NSColor.labelColor.withAlphaComponent(0.14).setFill()
        wedge(to: x1).fill()
        Palette.accent.setFill()
        wedge(to: knobX).fill()

        // the knob: as big as the value is
        let d = knobMin + (knobMax - knobMin) * fraction
        let knob = NSRect(x: knobX - d / 2, y: midY - d / 2, width: d, height: d)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.12).setStroke()
        let ring = NSBezierPath(ovalIn: knob.insetBy(dx: 0.5, dy: 0.5))
        ring.lineWidth = 1
        ring.stroke()
    }

    private func set(fromX x: CGFloat) {
        let f = min(max((x - inset) / max(1, bounds.width - inset * 2), 0), 1)
        let v = (minValue + (maxValue - minValue) * f).rounded()
        guard v != value else { return }
        value = v
        onChange?()
    }

    /// The wheel (or two fingers on a trackpad) over the slider: a step up or down, 1 while thin,
    /// 2 from 10 on, as the wheel on the capture screen.
    private var wheel = WheelSteps()
    override func scrollWheel(with e: NSEvent) {
        let steps = wheel.steps(e, every: 8)
        guard steps != 0 else { return }
        var w = value
        for _ in 0..<abs(steps) { w += (w >= 10 ? 2 : 1) * (steps > 0 ? 1 : -1) }
        w = min(max(w.rounded(), minValue), maxValue)
        guard w != value else { return }
        value = w
        onChange?()
    }

    override func mouseDown(with e: NSEvent) { enclosingToolbar?.tipPressed(); set(fromX: convert(e.locationInWindow, from: nil).x) }
    override func mouseDragged(with e: NSEvent) { set(fromX: convert(e.locationInWindow, from: nil).x) }
}

/// The opacity slider: a checkerboard track with the color fading in from transparent, and a knob
/// showing the color at the chosen opacity. 10-100 %, in steps of 5.
final class OpacitySlider: NSView {
    var value: CGFloat = 1 { didSet { needsDisplay = true } }
    var color: NSColor = .black { didSet { needsDisplay = true } }
    var onChange: (() -> Void)?
    private let minValue: CGFloat = 0.1
    private let knob: CGFloat = 16
    private var inset: CGFloat { 11 }                 // as the size slider: the tracks line up
    private var knobX: CGFloat { inset + (bounds.width - inset * 2) * (value - minValue) / (1 - minValue) }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { accessibilityHelp() }

    private func checker(_ r: NSRect, cell: CGFloat) {
        NSColor.white.setFill(); r.fill()
        NSColor(white: 0.82, alpha: 1).setFill()
        var y = r.minY, row = 0
        while y < r.maxY {
            var x = r.minX + (row % 2 == 0 ? 0 : cell)
            while x < r.maxX { NSRect(x: x, y: y, width: cell, height: cell).intersection(r).fill(); x += cell * 2 }
            y += cell; row += 1
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: inset, y: bounds.midY - 4, width: bounds.width - inset * 2, height: 8)
        let shape = NSBezierPath(roundedRect: track, xRadius: 4, yRadius: 4)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        checker(track, cell: 4)
        NSGradient(starting: color.withAlphaComponent(0), ending: color.withAlphaComponent(1))?.draw(in: track, angle: 0)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.12).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        let k = NSRect(x: knobX - knob / 2, y: bounds.midY - knob / 2, width: knob, height: knob)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: k).fill()
        NSGraphicsContext.restoreGraphicsState()
        // inside the knob: the color at this opacity, over the checkerboard
        let inner = k.insetBy(dx: 3, dy: 3)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: inner).addClip()
        checker(inner, cell: 2.5)
        color.withAlphaComponent(value).setFill()
        inner.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func set(fromX x: CGFloat) {
        let f = min(max((x - inset) / max(1, bounds.width - inset * 2), 0), 1)
        let v = ((minValue + (1 - minValue) * f) * 20).rounded() / 20
        guard v != value else { return }
        value = v
        onChange?()
    }

    /// The wheel (or two fingers on a trackpad) over the slider: 5 % a step, up for more.
    private var wheel = WheelSteps()
    override func scrollWheel(with e: NSEvent) {
        let steps = wheel.steps(e, every: 8)
        guard steps != 0 else { return }
        let v = min(1, max(minValue, ((value + CGFloat(steps) * 0.05) * 20).rounded() / 20))
        guard v != value else { return }
        value = v
        onChange?()
    }

    override func mouseDown(with e: NSEvent) { enclosingToolbar?.tipPressed(); set(fromX: convert(e.locationInWindow, from: nil).x) }
    override func mouseDragged(with e: NSEvent) { set(fromX: convert(e.locationInWindow, from: nil).x) }
}

/// Whole steps from the wheel or a trackpad: one per wheel notch, one per `every` points of a
/// swipe; up is more, whichever way the system scrolls; the coasting after the fingers lift does
/// nothing, so a value stops when the fingers do.
struct WheelSteps {
    private var sum: CGFloat = 0
    mutating func steps(_ e: NSEvent, every distance: CGFloat) -> Int {
        guard e.momentumPhase.isEmpty else { return 0 }
        var dy = e.scrollingDeltaY
        if e.isDirectionInvertedFromDevice { dy = -dy }
        if !e.hasPreciseScrollingDeltas { return abs(dy) > 0.1 ? (dy > 0 ? 1 : -1) : 0 }
        if e.phase == .began || e.phase == .mayBegin { sum = 0 }
        sum += dy
        let n = Int(sum / distance)
        sum -= CGFloat(n) * distance
        return n
    }
}

private extension NSView {
    var enclosingToolbar: Toolbar? {
        var v = superview
        while let s = v { if let t = s as? Toolbar { return t }; v = s.superview }
        return nil
    }
}

/// The line style button of the second row: the line in use, a small arrow for the menu a click
/// opens. The wheel over it turns the styles like the drum of a meter: the lines sit one above the
/// other and roll together, the old one out of the little window as the next one comes in.
final class LineStyleButton: NSView {
    enum From { case above, below }
    var onClick: (() -> Void)?
    var onStep: ((Int) -> Void)?
    private var style = LineStyle.solid
    private let window_ = CALayer()                       // the drum, seen through the button
    private var line = CALayer()
    /// Lines still turning away out of sight, with the current one last.
    private var rolling: [CALayer] = []
    private var turns = 0
    /// The lines sit round a drum a quarter turn apart: one in front, flat; the next ones edge on
    /// at its top and bottom, out of sight until it turns (as on a meter, one figure in the window).
    private static let pitch: CGFloat = .pi / 2
    private static let radius: CGFloat = 9
    private var hover = false { didSet { needsDisplay = true } }
    private var wheel = WheelSteps()
    private static let lineFrame = NSRect(x: 6, y: 4, width: 20, height: 24)   // its middle level with the arrow

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 42, height: 32))
        wantsLayer = true
        window_.frame = Self.lineFrame
        window_.masksToBounds = true
        var depth = CATransform3DIdentity                    // a little perspective, as a drum seen up close
        depth.m34 = -1 / 200
        window_.sublayerTransform = depth
        let shade = CAGradientLayer()                        // lit in front, in shadow as it turns away
        shade.frame = window_.bounds
        shade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        shade.locations = [0.1, 0.4, 0.6, 0.9]
        window_.mask = shade
        layer?.addSublayer(window_)
        line = lineLayer(style)
        window_.addSublayer(line)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel(L.t("lineStyle"))
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The line of `s`; `from`: sliding in from above or below, the old one going out the other way.
    func show(_ s: LineStyle, from: From? = nil) {
        guard s != style else { return }
        style = s
        let new = lineLayer(s)
        guard let from else {
            line.removeFromSuperlayer()
            rolling.forEach { $0.removeFromSuperlayer() }
            rolling = []
            line = new
            window_.addSublayer(new)
            setAccessibilityValue(s.tip)
            return
        }
        // the drum turns one pitch: every line on it (the one in front, and any still turning
        // from a quick turn before) turns on from where it is now; a spring, as a wheel that turns
        // and settles. Rolling down (from above) the new line comes over the top and the old one
        // goes away under; up, the other way.
        let step: CGFloat = from == .below ? Self.pitch : -Self.pitch
        rolling.append(line)
        // a line already round the back of the drum is out of sight: off it
        rolling.removeAll { l in
            let gone = abs(Self.angle(l)) > .pi / 2 + 0.01
            if gone { l.removeFromSuperlayer() }
            return gone
        }
        // turning back: the line that just went away comes back, rather than a second one over it
        if let back = rolling.firstIndex(where: { $0.name == s.rawValue && abs(Self.angle($0) - step) < 0.01 }) {
            line = rolling.remove(at: back)
        } else {
            Self.turn(new, to: step)
            window_.addSublayer(new)
            line = new
        }
        let shown = line
        var settled: CFTimeInterval = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in rolling + [shown] {
            let now = Self.angle(of: (l.presentation() ?? l).transform)
            let to = l === shown ? 0 : Self.angle(l) - step
            let spring = CASpringAnimation(keyPath: "transform.rotation.x")
            spring.fromValue = now
            spring.toValue = to
            spring.mass = 1
            spring.stiffness = 300
            spring.damping = 32                             // just short of critical: settles, no bounce to see
            spring.duration = spring.settlingDuration
            settled = max(settled, spring.duration)
            Self.turn(l, to: to)
            l.add(spring, forKey: "roll")
        }
        CATransaction.commit()
        // once the drum has stopped (no turn since), only the line in front is left on it
        turns += 1
        let turn = turns
        DispatchQueue.main.asyncAfter(deadline: .now() + settled + 0.05) { [weak self] in
            guard let self, self.turns == turn else { return }
            self.rolling.forEach { $0.removeFromSuperlayer() }
            self.rolling = []
        }
        setAccessibilityValue(s.tip)
    }

    /// The line `l` turned round the drum by `a` (0: in front; +: below; -: above).
    private static func turn(_ l: CALayer, to a: CGFloat) {
        l.setValue(a, forKey: "drumAngle")
        l.transform = CATransform3DMakeRotation(a, 1, 0, 0)
    }
    private static func angle(_ l: CALayer) -> CGFloat { l.value(forKey: "drumAngle") as? CGFloat ?? 0 }
    private static func angle(of t: CATransform3D) -> CGFloat { atan2(t.m23, t.m22) }

    /// A layer holding the line of `s`, filling the line's place.
    private func lineLayer(_ s: LineStyle) -> CALayer {
        let l = CALayer()
        l.name = s.rawValue                                  // which line it is, on the drum
        // a strip just the line's height: neighbours on the drum never meet (a 3D crossing hides one)
        l.frame = window_.bounds.insetBy(dx: 0, dy: (window_.bounds.height - 8) / 2)
        l.contents = image(s)
        l.contentsGravity = .center
        l.contentsScale = window?.backingScaleFactor ?? 2
        l.anchorPointZ = -Self.radius                        // turning round the drum's axle, behind it
        l.zPosition = -Self.radius                           // the line in front stays where it was
        l.isDoubleSided = false                              // round the back: out of sight
        return l
    }

    /// The line in the label color of this appearance.
    private func image(_ s: LineStyle) -> NSImage {
        var img = NSImage()
        effectiveAppearance.performAsCurrentDrawingAppearance { img = s.sample(20, color: .labelColor) }
        return img
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        line.contents = image(style)
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        line.contentsScale = window?.backingScaleFactor ?? 2
    }

    override func draw(_ dirtyRect: NSRect) {
        if hover {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6).fill()
        }
        if let chevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold)) {
            let t = NSImage(size: chevron.size, flipped: false) { r in chevron.draw(in: r); NSColor.secondaryLabelColor.set(); r.fill(using: .sourceIn); return true }
            t.draw(in: NSRect(x: 30, y: bounds.midY - chevron.size.height / 2, width: chevron.size.width, height: chevron.size.height))
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { hover = false }
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { enclosingToolbar?.tipPressed() }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    /// One style a wheel notch (or a longer swipe on a trackpad than for a value: a style is a step
    /// to see).
    override func scrollWheel(with e: NSEvent) {
        let steps = wheel.steps(e, every: 16)
        if steps != 0 { onStep?(steps > 0 ? 1 : -1) }
    }
}

/// A row of the line style menu: a check for the one in use, then the line itself; lit under the mouse.
/// (Drawn by itself: the images of menu items do not show in every macOS version.)
final class StyleMenuRow: NSView {
    private let style: LineStyle, current: Bool, pick: () -> Void
    init(_ style: LineStyle, current: Bool, pick: @escaping () -> Void) {
        self.style = style; self.current = current; self.pick = pick
        super.init(frame: NSRect(x: 0, y: 0, width: 84, height: 26))
        setAccessibilityLabel(style.tip)                  // no words shown: said to VoiceOver
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let lit = enclosingMenuItem?.isHighlighted == true
        if lit {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 1), xRadius: 5, yRadius: 5).fill()
        }
        let ink: NSColor = lit ? .white : .labelColor
        if current, let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold)) {
            let t = NSImage(size: check.size, flipped: false) { r in check.draw(in: r); ink.set(); r.fill(using: .sourceIn); return true }
            t.draw(in: NSRect(x: 12, y: bounds.midY - check.size.height / 2, width: check.size.width, height: check.size.height))
        }
        style.sample(44, color: ink).draw(in: NSRect(x: 29, y: bounds.midY - 4, width: 44, height: 8))
    }

    override func mouseUp(with event: NSEvent) {
        enclosingMenuItem?.menu?.cancelTracking()
        pick()
    }
}

/// The color in use, large, at its opacity over a checkerboard.
final class CurrentSwatch: NSView {
    static let side: CGFloat = 26
    private var color = NSColor.black, opacity: CGFloat = 1

    init() { super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side)) }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ c: NSColor, opacity o: CGFloat) {
        color = c; opacity = o
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}     // not a drawing on the capture under it

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let shape = NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        // the color at its opacity, over a checkerboard where it shows through
        NSColor.white.setFill(); r.fill()
        NSColor(white: 0.8, alpha: 1).setFill()
        let cell: CGFloat = 4
        for (j, y) in stride(from: r.minY, to: r.maxY, by: cell).enumerated() {
            for x in stride(from: r.minX + (j % 2 == 0 ? 0 : cell), to: r.maxX, by: cell * 2) { NSRect(x: x, y: y, width: cell, height: cell).fill() }
        }
        color.withAlphaComponent(opacity).setFill()
        r.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.25).setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

/// A short label as the system's tooltips are, shown by the toolbar; clicks go through it.
final class ToolTip: NSView {
    private var text = NSAttributedString()
    private static let font = NSFont.systemFont(ofSize: 11.5)

    func show(_ s: String) {
        text = NSAttributedString(string: s, attributes: [.font: Self.font, .foregroundColor: NSColor.labelColor])
        let t = text.size()
        setFrameSize(NSSize(width: ceil(t.width) + 16, height: ceil(t.height) + 8))
        needsDisplay = true
    }

    init() {
        super.init(frame: .zero)
        isHidden = true
        wantsLayer = true
        layer?.shadowOpacity = 0.22; layer?.shadowRadius = 4; layer?.shadowOffset = CGSize(width: 0, height: -1)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        (dark ? NSColor(white: 0.2, alpha: 0.98) : NSColor(white: 0.98, alpha: 0.98)).setFill()
        p.fill()
        (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.14)).setStroke()
        p.lineWidth = 0.5
        p.stroke()
        text.draw(at: NSPoint(x: 8, y: (bounds.height - text.size().height) / 2))
    }
}

/// Compact corner-radius button for rectangles: shows a live corner arc + pixel value;
/// wheel / trackpad adjusts directly, click toggles between 0 and 8.
final class RadiusButton: NSView {
    var value: CGFloat = 0 { didSet { if oldValue != value { needsDisplay = true } } }
    var onClick: (() -> Void)?
    var onStep: ((Int) -> Void)?
    private var hover = false { didSet { if oldValue != hover { needsDisplay = true } } }
    private var wheel = WheelSteps()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 42, height: 32))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { L.t("cornerRadius") }
    override func accessibilityValue() -> Any? { "\(Int(value.rounded()))" }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { hover = false }
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func scrollWheel(with event: NSEvent) {
        let s = wheel.steps(event, every: 8)
        if s != 0 { onStep?(s) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 2, dy: 2)
        if hover || value > 0 {
            (value > 0 ? Palette.accent.withAlphaComponent(hover ? 0.22 : 0.14) : NSColor.labelColor.withAlphaComponent(0.08)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        }
        // Small corner icon on the left that visually bends as `value` grows (0 = sharp corner, >0 = rounded arc)
        let color: NSColor = value > 0 ? Palette.accent : .labelColor
        color.setStroke()
        let p = NSBezierPath()
        p.lineWidth = 1.5
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        let x0: CGFloat = 7, y0: CGFloat = 11, x1: CGFloat = 17, y1: CGFloat = 21
        let cr = min(7, max(0, value / 4))
        p.move(to: NSPoint(x: x0, y: y0))
        if cr > 0.5 {
            p.line(to: NSPoint(x: x0, y: y1 - cr))
            p.curve(to: NSPoint(x: x0 + cr, y: y1),
                    controlPoint1: NSPoint(x: x0, y: y1),
                    controlPoint2: NSPoint(x: x0, y: y1))
            p.line(to: NSPoint(x: x1, y: y1))
        } else {
            p.line(to: NSPoint(x: x0, y: y1))
            p.line(to: NSPoint(x: x1, y: y1))
        }
        p.stroke()
        // Value label on the right
        let label = "\(Int(value.rounded()))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: color,
        ]
        let sz = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: 20, y: (bounds.height - sz.height) / 2), withAttributes: attrs)
    }
}
