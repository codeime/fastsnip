import AppKit

enum Tool: Int, CaseIterable {
    // the toolbar's order: shapes, the free hand, text, then hiding and numbering
    case rect, ellipse, line, arrow, pen, marker, text, mosaic, number

    var symbol: String {
        switch self {
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .pen: return "scribble"
        case .marker: return ToolButton.markerIconName      // a broad marker, drawn by Fastsnip
        case .mosaic: return ToolButton.mosaicIconName      // drawn by Fastsnip (see ToolButton)
        case .text: return "textformat"
        case .number: return "1.circle"
        }
    }
    var tip: String {
        switch self {
        case .rect: return L.t("rect")
        case .ellipse: return L.t("ellipse")
        case .line: return L.t("line")
        case .arrow: return L.t("arrow")
        case .pen: return L.t("pen")
        case .marker: return L.t("marker")
        case .mosaic: return L.t("mosaic")
        case .text: return L.t("text")
        case .number: return L.t("number")
        }
    }
    /// Tools drawn by dragging from one corner to the other.
    var isShape: Bool { self == .rect || self == .ellipse || self == .line || self == .arrow }
    var isStroke: Bool { self == .pen || self == .marker }
    /// Drawn with a line that can be solid, dashed, dotted or dash-dot.
    var hasLineStyle: Bool { isShape || self == .pen }
}

/// How a line is drawn: solid, dashed, dotted or dash-dot, its dashes in proportion to its width.
enum LineStyle: String, CaseIterable {
    case solid, dashed, dotted, dashDot

    /// The dash lengths for a line of width `w` (round caps: a dot is a dash of length 0).
    func dashes(_ w: CGFloat) -> [CGFloat] {
        switch self {
        case .solid: return []
        case .dashed: return [w * 2.8 + 2, w * 1.8 + 1.5]
        case .dotted: return [0, w * 1.6 + 1]
        case .dashDot: return [w * 2.8 + 2, w * 1.6 + 1.2, 0, w * 1.6 + 1.2]
        }
    }

    /// A short line in this style, for the toolbar's button and its menu: `length` long, 2 pt wide,
    /// drawn into a 1x and a 2x bitmap (a menu does not draw images that draw themselves later).
    func sample(_ length: CGFloat, color: NSColor) -> NSImage {
        let size = NSSize(width: length, height: 8)
        let img = NSImage(size: size)
        for k in [CGFloat(1), 2] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * k), pixelsHigh: Int(size.height * k),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let p = NSBezierPath()
            p.move(to: NSPoint(x: 1.5, y: size.height / 2))
            p.line(to: NSPoint(x: size.width - 1.5, y: size.height / 2))
            p.lineWidth = 2
            p.lineCapStyle = .round
            let d: [CGFloat]
            switch self {
            case .solid: d = []
            case .dashed: d = [5, 3]
            case .dotted: d = [0, 3.6]
            case .dashDot: d = [5, 3, 0, 3]
            }
            if !d.isEmpty { p.setLineDash(d, count: d.count, phase: 0) }
            color.setStroke()
            p.stroke()
            NSGraphicsContext.restoreGraphicsState()
            img.addRepresentation(rep)
        }
        return img
    }

    var tip: String { L.t("line." + rawValue) }
}

/// The colors and sizes of the toolbar (the same eight colors as the Windows version).
enum Palette {
    /// The nine colors at hand (two rows of five with the color picker): the Windows version's
    /// eight and a cyan.
    static let hex: [UInt32] = [0xE53935, 0xFB8C00, 0xFDD835, 0x43A047, 0x00ACC1, 0x1E88E5, 0x8E24AA, 0x000000, 0xFFFFFF]
    static let colors: [NSColor] = hex.map(color)
    /// The eight colors before 1.0.14, in their order: the color chosen then was kept as its place.
    static let legacyHex: [UInt32] = [0xE53935, 0xFB8C00, 0xFDD835, 0x43A047, 0x1E88E5, 0x8E24AA, 0x000000, 0xFFFFFF]
    static func color(_ h: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(h >> 16 & 0xFF) / 255, green: CGFloat(h >> 8 & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
    }
    /// A light color (white, yellow…): dark marks read on it, white ones would not. (Orange is not:
    /// its numbers stay white, as before.)
    static func isLight(_ c: NSColor) -> Bool {
        guard let s = c.usingColorSpace(.sRGB) else { return false }
        return 0.299 * s.redComponent + 0.587 * s.greenComponent + 0.114 * s.blueComponent > 0.7
    }
    /// The three size buttons; the wheel (or two fingers on a trackpad) sets any width in `widthRange`.
    static let widths: [CGFloat] = [2, 4, 8]
    static let widthRange: ClosedRange<CGFloat> = 1...40
    static let accent = NSColor(srgbRed: 0x1A / 255, green: 0x8C / 255, blue: 1, alpha: 1)
}

/// The shape of what the hide tool covers: a dragged box (the default) or a brush stroke.
/// What it covers it with is separate: mosaic, or a solid color (`Annotation.solid`).
enum MosaicMode: String { case rect, brush }

struct Annotation: Equatable {
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var mosaicMode: MosaicMode = .rect
    var solid = false                 // hide with the color instead of mosaic
    var lineStyle: LineStyle = .solid // shapes and the pen
    var cornerRadius: CGFloat = 0     // rect: 0 = sharp, >0 = rounded
    var points: [CGPoint]          // shapes: [start, end]; strokes: the path; text / number: [origin]
    var text: String = ""
    var number: Int = 0
    /// Text: parts in other colors than `color` (UTF-16 ranges), from coloring while typing.
    var colorRuns: [ColorRun] = []

    struct ColorRun: Equatable {
        var location: Int, length: Int
        var color: NSColor
    }

    /// The text with its size and its colors.
    var attributedText: NSAttributedString {
        let m = NSMutableAttributedString(string: text, attributes: Self.textAttributes(color: color, size: fontSize))
        for r in colorRuns where r.location >= 0 && r.location + r.length <= m.length {
            m.addAttribute(.foregroundColor, value: r.color, range: NSRange(location: r.location, length: r.length))
        }
        return m
    }

    /// Colors as an attributed string has them: the first one is the text's color, the parts in
    /// other colors become runs.
    static func colors(of s: NSAttributedString, default d: NSColor) -> (NSColor, [ColorRun]) {
        func sameColor(_ a: NSColor, _ b: NSColor) -> Bool {
            guard let ca = a.usingColorSpace(.sRGB), let cb = b.usingColorSpace(.sRGB) else { return a == b }
            return abs(ca.redComponent - cb.redComponent) < 1e-3
                && abs(ca.greenComponent - cb.greenComponent) < 1e-3
                && abs(ca.blueComponent - cb.blueComponent) < 1e-3
                && abs(ca.alphaComponent - cb.alphaComponent) < 1e-3
        }
        var base: NSColor?
        var runs: [ColorRun] = []
        s.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: s.length)) { v, r, _ in
            let c = (v as? NSColor) ?? d
            if base == nil { base = c }
            if let b = base, !sameColor(c, b) { runs.append(ColorRun(location: r.location, length: r.length, color: c)) }
        }
        return (base ?? d, runs)
    }

    var fontSize: CGFloat { Self.fontSize(for: width) }
    /// A number's circle: about 17 / 22 / 31 pt across for the three sizes.
    static func numberRadius(_ width: CGFloat) -> CGFloat { 6 + width * 1.2 }
    /// Width 2 / 4 / 8 -> about 14 / 20 / 30 pt, as the three sizes of the Windows version.
    static func fontSize(for width: CGFloat) -> CGFloat { 9 + width * 2.6 }
    /// Mosaic squares are not set by hand: big enough that text under them cannot be read,
    /// from the size of the box, or of the brush.
    static func mosaicBlock(box r: CGRect) -> CGFloat { min(20, max(8, min(r.width, r.height) / 5)) }
    static func mosaicBlock(brush width: CGFloat) -> CGFloat { min(20, max(8, brushWidth(width) / 2.5)) }
    static func brushWidth(_ width: CGFloat) -> CGFloat { max(10, width * 5) }

    /// The largest width per tool: lines up to 40, text up to about 72 pt, numbers up to a 30 pt radius.
    static func maxWidth(_ t: Tool) -> CGFloat { t == .text ? 24 : (t == .number ? 20 : 40) }
    static let maxCornerRadius: CGFloat = 40

    /// Whether the wheel and the size buttons change it: not a hide box (its size is the box).
    var hasWidth: Bool { tool != .mosaic || mosaicMode == .brush }
    /// Whether a color applies: everything but mosaic (a solid hide has one).
    var hasColor: Bool { tool != .mosaic || solid }

    /// Drawn as a path of points (rather than from one corner to the other).
    var isStrokeLike: Bool { tool.isStroke || (tool == .mosaic && mosaicMode == .brush) }

    static func textAttributes(color: NSColor, size: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color]
    }

    /// Draws into a context whose coordinates are the overlay's flipped points (y down).
    /// `mosaic` gives the blocky copy of the screen for a block size (points), `screenRect` where it goes.
    func draw(in ctx: CGContext, mosaic: (CGFloat) -> CGImage?, screenRect: CGRect) {
        guard let p0 = points.first else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // A see-through drawing is drawn solid into a layer, which is then laid down at its
        // opacity: where its parts meet (an arrow's shaft and head, a number's circle and digit,
        // a path crossing itself) nothing shows through twice.
        let p1 = points.last ?? p0
        // One path stroked or filled once has no such parts, and is spared the layer, which costs
        // several times the drawing itself.
        let seeThrough = (color.alphaComponent < 1 || tool == .marker) && hasColor && tool != .text
        let layered = seeThrough && (tool == .arrow || tool == .number)
        let color = seeThrough ? self.color.withAlphaComponent(1) : self.color
        if seeThrough { ctx.setAlpha(tool == .marker ? self.color.alphaComponent * 0.4 : self.color.alphaComponent) }
        if layered {
            let pad = width * 3 + 12
            let baseRect = tool == .arrow ? Self.arrowPath(from: p0, to: p1, width: width).boundingBoxOfPath : bounds
            ctx.beginTransparencyLayer(in: baseRect.insetBy(dx: -pad, dy: -pad), auxiliaryInfo: nil)
        }
        defer { if layered { ctx.endTransparencyLayer() } }
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if tool.hasLineStyle, lineStyle != .solid {
            ctx.setLineDash(phase: 0, lengths: lineStyle.dashes(width))
        }
        switch tool {
        case .rect:
            let r = CGRect(p0, p1)
            let cr = min(max(0, cornerRadius), min(r.width, r.height) / 2)
            if cr > 0.5 {
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil))
                ctx.strokePath()
            } else {
                ctx.stroke(r)
            }
        case .ellipse:
            ctx.strokeEllipse(in: CGRect(p0, p1))
        case .line:
            ctx.strokeLineSegments(between: [p0, p1])
        case .arrow:
            drawArrow(ctx, p0, p1)
        case .pen, .marker:
            if tool == .marker {
                ctx.setLineWidth(width * 4)
                ctx.setLineCap(.square)
            }
            ctx.addPath(Self.smoothPath(points))
            ctx.strokePath()
        case .mosaic:
            switch (mosaicMode, solid) {
            case (.rect, true):
                ctx.fill(CGRect(p0, p1))
            case (.brush, true):
                ctx.setLineWidth(Self.brushWidth(width))
                ctx.addPath(Self.smoothPath(points))
                ctx.strokePath()
            default:
                let block = mosaicMode == .rect ? Self.mosaicBlock(box: CGRect(p0, p1)) : Self.mosaicBlock(brush: width)
                guard let img = mosaic(block) else { return }
                if mosaicMode == .rect {
                    ctx.clip(to: CGRect(p0, p1))
                } else {
                    ctx.setLineWidth(Self.brushWidth(width))
                    ctx.addPath(Self.smoothPath(points))
                    ctx.replacePathWithStrokedPath()
                    ctx.clip()
                }
                ctx.interpolationQuality = .none
                ctx.drawFlipped(img, in: screenRect)
            }
        case .text:
            let s = attributedText
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            s.draw(at: p0)
            NSGraphicsContext.restoreGraphicsState()
        case .number:
            let r = Annotation.numberRadius(width)
            ctx.fillEllipse(in: CGRect(x: p0.x - r, y: p0.y - r, width: r * 2, height: r * 2))
            let light = Palette.isLight(color)
            let s = NSAttributedString(string: "\(number)", attributes: [
                .font: NSFont.systemFont(ofSize: r * 1.1, weight: .bold),
                .foregroundColor: light ? NSColor.black : NSColor.white])
            let sz = s.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            s.draw(at: CGPoint(x: p0.x - sz.width / 2, y: p0.y - sz.height / 2))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func drawArrow(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint) {
        if lineStyle != .solid, let (shaftEnd, head) = Self.arrowHead(from: a, to: b, width: width) {
            // a dashed, dotted or dash-dot arrow: the shaft as a line in that style, the head solid
            ctx.strokeLineSegments(between: [a, shaftEnd])
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.addPath(head)
            ctx.fillPath()
            ctx.setLineWidth(max(1, width * 0.15))
            ctx.addPath(head)
            ctx.strokePath()
            return
        }
        let path = Self.arrowPath(from: a, to: b, width: width)
        ctx.addPath(path)
        ctx.fillPath()
        // its corners a little round: the outline stroked thinly (solid, in the layer when
        // see-through, so it does not show over the fill)
        ctx.setLineWidth(max(1, width * 0.15))
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
    }

    /// An arrow's head: its length, its half width, where the shaft meets it (the wings sweep back
    /// a little); and the shaft's half width. Short arrows keep a shaft.
    private static func arrowSizes(_ len: CGFloat, _ w: CGFloat) -> (head: CGFloat, half: CGFloat, neck: CGFloat, shaft: CGFloat) {
        let head = min(len * 0.6, max(16, w * 3.3)), half = head * 0.48
        return (head, half, head * 0.8, min(w / 2, half * 0.6))
    }

    /// The arrow as one outline: an even shaft of the line's width with a round end, and a
    /// head whose wings sweep back a little past where the shaft meets it.
    static func arrowPath(from a: CGPoint, to b: CGPoint, width w: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let dx = b.x - a.x, dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 1 else { return path }
        let u = CGPoint(x: dx / len, y: dy / len), n = CGPoint(x: -u.y, y: u.x)
        func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint {    // from the tip, back and across
            CGPoint(x: b.x - u.x * along + n.x * side, y: b.y - u.y * along + n.y * side)
        }
        let (head, half, neck, shaft) = arrowSizes(len, w), tail = shaft
        // tip, one wing, the neck, the tail (round), the neck, the other wing
        path.move(to: b)
        path.addLine(to: at(head, half))
        path.addLine(to: at(neck, shaft))
        path.addLine(to: at(len, tail))
        path.addArc(tangent1End: at(len + tail, tail), tangent2End: at(len + tail, 0), radius: tail)
        path.addArc(tangent1End: at(len + tail, -tail), tangent2End: at(len, -tail), radius: tail)
        path.addLine(to: at(neck, -shaft))
        path.addLine(to: at(head, -half))
        path.closeSubpath()
        return path
    }

    /// An arrow's head alone (for a dashed or dotted shaft), and where the shaft meets it; nil for
    /// an arrow too short to have a shaft. The same head as `arrowPath`.
    static func arrowHead(from a: CGPoint, to b: CGPoint, width w: CGFloat) -> (CGPoint, CGPath)? {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 1 else { return nil }
        let u = CGPoint(x: dx / len, y: dy / len), n = CGPoint(x: -u.y, y: u.x)
        func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: b.x - u.x * along + n.x * side, y: b.y - u.y * along + n.y * side)
        }
        let (head, half, neck, shaft) = arrowSizes(len, w)
        let path = CGMutablePath()
        path.move(to: b)
        path.addLine(to: at(head, half))
        path.addLine(to: at(neck, shaft))
        path.addLine(to: at(neck, -shaft))
        path.addLine(to: at(head, -half))
        path.closeSubpath()
        return (at(neck, 0), path)
    }

    static func smoothPath(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        guard let first = pts.first else { return p }
        p.move(to: first)
        if pts.count == 1 { p.addLine(to: first); return p }
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i - 1])
        }
        p.addLine(to: pts[pts.count - 1])
        return p
    }
}

extension CGRect {
    /// The rectangle between two corners.
    init(_ a: CGPoint, _ b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

extension CGContext {
    /// Draws an image upright although the context's y axis points down.
    func drawFlipped(_ img: CGImage, in r: CGRect) {
        saveGState()
        translateBy(x: 0, y: r.minY + r.maxY)
        scaleBy(x: 1, y: -1)
        draw(img, in: r)
        restoreGState()
    }
}

// MARK: - editing after drawing

extension Annotation {
    private var isBox: Bool {
        tool == .rect || tool == .ellipse || (tool == .mosaic && mosaicMode == .rect)
    }

    /// Outward padding from `bounds` to the dashed selection box for stroked shapes.
    var boxPad: CGFloat { tool == .rect || tool == .ellipse ? width / 2 + 3 : 0 }

    /// The 4 visual grab corners on the dashed box for stroked shapes (same as `handlePoints` when `boxPad == 0`).
    var boxHandles: [CGPoint] {
        guard isBox, points.count >= 2 else { return handlePoints }
        let pad = boxPad
        return Self.corners(CGRect(points[0], points[1]).insetBy(dx: -pad, dy: -pad))
    }

    /// Effective corner radius clamped to half the shorter side of a rectangle.
    var effectiveCornerRadius: CGFloat {
        guard tool == .rect, points.count >= 2 else { return 0 }
        let r = CGRect(points[0], points[1])
        return min(max(0, cornerRadius), min(r.width, r.height) / 2)
    }

    /// Inner top-right handle for interactively dragging a rectangle's corner radius.
    /// Uses Apple's concentric corner formula: `R_handle = max(0, cr - width/2 - gap)` around the
    /// exact same corner arc center `C = (r.maxX - cr, r.minY + cr)`, keeping a constant `gap` inside the stroke.
    static let radiusGap: CGFloat = 8
    private static let radiusSlope: CGFloat = 1 - sqrt(2) / 2

    /// Concentric geometry for the top-right corner handle: `(cornerBoxTopRight, arcCenter, handleRadius, grabPoint)`.
    var concentricHandle: (corner: CGPoint, center: CGPoint, radius: CGFloat, grab: CGPoint)? {
        guard tool == .rect, points.count >= 2 else { return nil }
        let r = CGRect(points[0], points[1])
        let maxR = min(r.width, r.height) / 2
        let inset = width / 2 + Self.radiusGap
        guard maxR >= inset + 6 else { return nil }
        let cr = effectiveCornerRadius
        let corner = CGPoint(x: r.maxX - inset, y: r.minY + inset)
        let rHandle = max(0, cr - inset)
        let c = CGPoint(x: r.maxX - cr, y: r.minY + cr)
        let diag = sqrt(2) / 2
        let grab: CGPoint
        if rHandle > 2.2 {
            grab = CGPoint(x: c.x + rHandle * diag, y: c.y - rHandle * diag)
        } else {
            let d = inset + cr * Self.radiusSlope
            grab = CGPoint(x: r.maxX - min(maxR - 4, d), y: r.minY + min(maxR - 4, d))
        }
        return (corner, c, rHandle, grab)
    }

    var radiusHandle: CGPoint? { concentricHandle?.grab }

    /// Updates `cornerRadius` smoothly from a relative diagonal drag delta (down-left positive, up-right negative).
    mutating func adjustCornerRadius(from orig: Annotation, start: CGPoint, to p: CGPoint) {
        guard tool == .rect, points.count >= 2 else { return }
        let r = CGRect(points[0], points[1])
        let maxR = min(Self.maxCornerRadius, min(r.width, r.height) / 2)
        // Project drag onto the down-left 45° diagonal (-1, +1)/√2
        let diagDelta = ((start.x - p.x) + (p.y - start.y)) * 0.70710678
        let next = (orig.cornerRadius + diagDelta / Self.radiusSlope).rounded()
        cornerRadius = next <= 1 ? 0 : min(maxR, next)
    }

    /// Points that can be dragged to reshape it: the two ends of a line or an arrow, the four
    /// corners of a box. Other kinds are only moved.
    var handlePoints: [CGPoint] {
        guard points.count >= 2 else { return [] }
        if tool == .line || tool == .arrow { return [points[0], points[1]] }
        if isBox { return Self.corners(CGRect(points[0], points[1])) }
        return []
    }

    /// A text, a number, a freehand stroke: corners just outside its box; dragging one scales it.
    /// None for the other kinds.
    var scaleHandles: [CGPoint] {
        guard tool == .text || tool == .number || isStrokeLike else { return [] }
        return Self.corners(bounds.insetBy(dx: -Self.textPad, dy: -Self.textPad))
    }
    static let textPad: CGFloat = 4

    static func corners(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
    }

    /// Scales a freehand stroke by dragging corner `i` to `p` (the opposite corner stays); the
    /// line keeps its width.
    mutating func scaleStroke(corner i: Int, to p: CGPoint, from orig: Annotation) {
        // scale the line's own box: the handles stand outside it by a margin that does not scale
        var line = CGRect(origin: orig.points.first ?? .zero, size: .zero)
        for q in orig.points { line = line.union(CGRect(origin: q, size: .zero)) }
        let tight = Self.corners(line)
        let pad = orig.scaleHandles.first.map { line.minX - $0.x } ?? 0
        let right = i == 1 || i == 2, down = i == 2 || i == 3
        let target = CGPoint(x: p.x - (right ? pad : -pad), y: p.y - (down ? pad : -pad))
        let fixed = tight[(i + 2) % 4], moved = tight[i]
        let sx = abs(moved.x - fixed.x) > 1 ? (target.x - fixed.x) / (moved.x - fixed.x) : 1
        let sy = abs(moved.y - fixed.y) > 1 ? (target.y - fixed.y) / (moved.y - fixed.y) : 1
        let kx = max(0.05, sx), ky = max(0.05, sy)                 // not turned inside out
        points = orig.points.map { CGPoint(x: fixed.x + ($0.x - fixed.x) * kx, y: fixed.y + ($0.y - fixed.y) * ky) }
    }

    /// Scales a number by dragging corner `i` to `p`; the opposite corner stays where it is.
    mutating func scaleNumber(corner i: Int, to p: CGPoint, from orig: Annotation) {
        let hs = orig.scaleHandles
        guard hs.count == 4 else { return }
        let fixed = hs[(i + 2) % 4]
        let side = max(abs(p.x - fixed.x), abs(p.y - fixed.y)) - Self.textPad * 2
        width = min(max((side / 2 - 6) / 1.2, Palette.widthRange.lowerBound), Self.maxWidth(.number))
        let r = Self.numberRadius(width) + Self.textPad
        let right = i == 1 || i == 2, down = i == 2 || i == 3
        points = [CGPoint(x: fixed.x + (right ? r : -r), y: fixed.y + (down ? r : -r))]
    }

    /// Scales a text by dragging corner `i` to `p`; the opposite corner stays where it is.
    mutating func scaleText(corner i: Int, to p: CGPoint, from orig: Annotation) {
        let hs = orig.scaleHandles
        guard hs.count == 4 else { return }
        let fixed = hs[(i + 2) % 4]
        let oldH = orig.bounds.height
        guard oldH > 0 else { return }
        let newH = max(8, abs(p.y - fixed.y) - Self.textPad * 2)
        let font = orig.fontSize * newH / oldH
        width = min(max((font - 9) / 2.6, Palette.widthRange.lowerBound), Self.maxWidth(.text))
        // put the text so the fixed corner stays
        let b = bounds
        let left = i == 1 || i == 2           // dragging a right corner keeps the left side
        let top = i == 2 || i == 3            // dragging a bottom corner keeps the top
        let x = left ? fixed.x + Self.textPad : fixed.x - Self.textPad - b.width
        let y = top ? fixed.y + Self.textPad : fixed.y - Self.textPad - b.height
        points = [CGPoint(x: x, y: y)]
    }

    /// Moves handle `i` to `p`: an end, or a corner (the opposite corner stays).
    mutating func moveHandle(_ i: Int, to p: CGPoint) {
        if tool == .line || tool == .arrow {
            guard i >= 0, i < points.count else { return }
            points[i] = p
            return
        }
        let h = handlePoints
        guard h.count == 4, i >= 0, i < 4 else { return }
        points = [h[(i + 2) % 4], p]
    }

    mutating func offset(_ dx: CGFloat, _ dy: CGFloat) {
        points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    /// The area it covers (for the selection mark and hit testing).
    var bounds: CGRect {
        guard let p0 = points.first else { return .null }
        switch tool {
        case .text:
            let sz = attributedText.size()
            return CGRect(origin: p0, size: sz)
        case .number:
            let r = Annotation.numberRadius(width)
            return CGRect(x: p0.x - r, y: p0.y - r, width: r * 2, height: r * 2)
        default:
            if isBox || tool == .line || tool == .arrow { return CGRect(p0, points.last ?? p0) }
            var r = CGRect(origin: p0, size: .zero)
            for q in points { r = r.union(CGRect(origin: q, size: .zero)) }
            let w = tool == .marker ? width * 4 : (tool == .mosaic ? Self.brushWidth(width) : width)
            return r.insetBy(dx: -w / 2, dy: -w / 2)
        }
    }

    /// Whether a click at `p` is on it: near the outline of a shape or the path of a stroke,
    /// inside a mosaic or color box, a text or a number.
    func hit(_ p: CGPoint) -> Bool {
        guard let p0 = points.first else { return false }
        let p1 = points.last ?? p0
        switch tool {
        case .text, .number:
            return bounds.insetBy(dx: -3, dy: -3).contains(p)
        case .line:
            return Self.distance(p, p0, p1) <= max(6, width / 2 + 4)
        case .arrow:                                       // its head is wider than the line
            return Self.distance(p, p0, p1) <= max(6, width / 2 + 4) || Self.arrowPath(from: p0, to: p1, width: width).contains(p)
        case .rect:
            let r = CGRect(p0, p1), t = max(6, width / 2 + 4)
            let cr = min(max(0, cornerRadius), min(r.width, r.height) / 2)
            if cr > 0.5 {
                guard r.insetBy(dx: -t, dy: -t).contains(p) else { return false }
                let path = CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil)
                return path.copy(strokingWithWidth: t * 2, lineCap: .round, lineJoin: .round, miterLimit: 10).contains(p)
            }
            let inner = r.insetBy(dx: t, dy: t)
            return r.insetBy(dx: -t, dy: -t).contains(p) && (inner.isNull || inner.isEmpty || !inner.contains(p))
        case .ellipse:
            let r = CGRect(p0, p1), t = max(6, width / 2 + 4)
            guard r.insetBy(dx: -t, dy: -t).contains(p) else { return false }
            let rx = max(r.width / 2, 1), ry = max(r.height / 2, 1)
            let nx = (p.x - r.midX) / rx, ny = (p.y - r.midY) / ry
            let d = hypot(nx, ny)
            guard d > 0 else { return min(rx, ry) <= t }
            let grad = hypot(nx / rx, ny / ry)
            return abs(d - 1) / grad <= t
        case .mosaic where mosaicMode == .rect:
            return CGRect(p0, p1).insetBy(dx: -4, dy: -4).contains(p)
        default:   // pen, marker, mosaic brush
            let w = tool == .marker ? width * 4 : (tool == .mosaic ? Self.brushWidth(width) : width)
            let t = max(8, w / 2 + 4)             // a thin stroke is hard to hit: a little more room
            guard bounds.insetBy(dx: -t, dy: -t).contains(p) else { return false }
            if points.count == 1 { return hypot(p.x - p0.x, p.y - p0.y) <= t }
            for i in 1..<points.count where Self.distance(p, points[i - 1], points[i]) <= t { return true }
            return false
        }
    }

    /// From a point to a segment.
    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
