import AppKit
import CoreVideo
import os
import ScreenCaptureKit

/// Fast O(1) pixel color reader backed by a cached copy of a CGImage's raw data provider bytes.
final class PixelSampler {
    private let data: CFData
    private let bytesPerRow: Int
    private let bytesPerPixel: Int
    private let width: Int
    private let height: Int
    private let isBGRA: Bool
    private let alphaFirst: Bool
    private let premultiplied: Bool

    init?(_ image: CGImage) {
        guard image.bitsPerComponent == 8,
              image.bitsPerPixel == 32,
              let provider = image.dataProvider,
              let data = provider.data else { return nil }
        let info = image.bitmapInfo
        let alpha = image.alphaInfo
        guard alpha == .premultipliedFirst || alpha == .noneSkipFirst ||
              alpha == .premultipliedLast || alpha == .noneSkipLast else { return nil }
        self.data = data
        self.bytesPerRow = image.bytesPerRow
        self.bytesPerPixel = 4
        self.width = image.width
        self.height = image.height
        let little = info.contains(.byteOrder32Little)
        self.alphaFirst = (alpha == .premultipliedFirst || alpha == .noneSkipFirst)
        self.isBGRA = little && alphaFirst
        self.premultiplied = (alpha == .premultipliedFirst || alpha == .premultipliedLast)
    }

    func color(atPixel x: Int, _ y: Int) -> NSColor? {
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let offset = y * bytesPerRow + x * bytesPerPixel
        guard offset + 3 < CFDataGetLength(data), let ptr = CFDataGetBytePtr(data) else { return nil }
        let r, g, b: UInt8
        if isBGRA {
            b = ptr[offset]; g = ptr[offset + 1]; r = ptr[offset + 2]
        } else if alphaFirst {
            r = ptr[offset + 1]; g = ptr[offset + 2]; b = ptr[offset + 3]
        } else {
            r = ptr[offset]; g = ptr[offset + 1]; b = ptr[offset + 2]
        }
        return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
}

/// One captured display: its pixels and where it is.
struct DisplayShot {
    let screen: NSScreen
    let image: CGImage      // full display, in pixels, top-left origin
    let scale: CGFloat      // pixels per point
    let windows: [SnapWindow]  // on-screen windows front to back, in this screen's flipped view coordinates
    private let sampler: PixelSampler?

    init(screen: NSScreen, image: CGImage, scale: CGFloat, windows: [SnapWindow]) {
        self.screen = screen
        self.image = image
        self.scale = scale
        self.windows = windows
        self.sampler = PixelSampler(image)
    }

    func pixelColor(atPixel x: Int, _ y: Int) -> NSColor? {
        sampler?.color(atPixel: x, y) ?? image.color(atPixel: x, y)
    }

    /// This screen's flipped view coordinates <-> CG global coordinates (top-left of the primary display).
    var globalOffset: CGPoint {
        let f = screen.frame
        return CGPoint(x: f.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - f.maxY)
    }
}

struct SnapWindow {
    let rect: CGRect
    let pid: pid_t
}

enum CaptureError: Error { case noPermission, failed(String) }

/// Captures every display, with the shadows and edges macOS draws around windows, and lists the
/// windows for snapping.
enum Capture {
    private static let cachedDisplays = OSAllocatedUnfairLock<[SCDisplay]?>(initialState: nil)

    static func invalidate() { cachedDisplays.withLock { $0 = nil } }

    /// At start-up (and when displays change): fetch the display list and take one 16 x 16
    /// screenshot that is thrown away, so ScreenCaptureKit is warm: the first capture then takes
    /// about 120 ms like the others, instead of about 225.
    static func prewarm() {
        guard hasPermission else { return }
        Task {
            if #available(macOS 15.2, *) {
                await SCK.measureAreaCapture()
                return
            }
            guard let d = try? await displays().first else { return }
            do {
                let cfg = SCStreamConfiguration()
                cfg.width = 16; cfg.height = 16; cfg.showsCursor = false
                cfg.sourceRect = CGRect(x: 0, y: 0, width: 16, height: 16)
                _ = await SCK.image(SCContentFilter(display: d, excludingWindows: []), cfg)
            }
        }
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    private static func displays() async throws -> [SCDisplay] {
        if let d = cachedDisplays.withLock({ $0 }) { return d }
        do {
            let content = try await SCK.shareableContent()
            cachedDisplays.withLock { $0 = content.displays }
            return content.displays
        } catch {
            if !hasPermission { throw CaptureError.noPermission }
            throw CaptureError.failed(error.localizedDescription)
        }
    }

    static func displayID(_ s: NSScreen) -> CGDirectDisplayID {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// macOS 15.2 and later: ScreenCaptureKit's capture of a screen area. Unlike its capture of a
    /// display (`captureImage(contentFilter:configuration:)`, which leaves them out whatever its
    /// options), it keeps what macOS draws around windows, their shadows and edge lines, so a
    /// window looks as it does on screen; and it is quicker, about 20 ms a display.
    ///
    /// Kept for later: macOS 26's `SCScreenshotManager.captureScreenshot(rect:configuration:)`
    /// (and `(contentFilter:configuration:)`) with an `SCScreenshotConfiguration` gives the same
    /// picture, shadows included, and is the only capture with a real switch for them
    /// (`ignoreShadows`), plus HDR output and writing straight to a file. Measured on a 2880 x 1800
    /// display it took about 65 ms against 40 for this one, so it is not used yet; it is the way to
    /// add a "leave out window shadows" setting, or the replacement if this call is ever deprecated.
    private static func areaCapture(_ screens: [NSScreen]) async -> [(NSScreen, CGImage?)]? {
        guard #available(macOS 15.2, *) else { return nil }
        let rects = screens.map { CGDisplayBounds(displayID($0)) }
        let images: [CGImage?] = await withTaskGroup(of: (Int, CGImage?).self) { group in
            for (i, r) in rects.enumerated() {
                group.addTask { (i, await SCK.image(in: r)) }
            }
            var out = [CGImage?](repeating: nil, count: rects.count)
            for await (i, img) in group { out[i] = img }
            return out
        }
        var out: [(NSScreen, CGImage?)] = []
        for (s, img) in zip(screens, images) {
            guard let img, img.width >= Int(s.frame.width * s.backingScaleFactor) - 2, !img.isBlank else { return nil }
            out.append((s, img))
        }
        return out
    }

    /// The fallback, before macOS 15.2 or if the area capture fails: the older window-list capture,
    /// which keeps the shadows too. It is no longer in the SDK, so it is looked up when the app runs;
    /// if it is gone or gives a blank picture, the display capture takes over (without the shadows).
    private typealias WindowListImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let windowListImage: WindowListImage? =
        dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage").map { unsafeBitCast($0, to: WindowListImage.self) }

    private static func windowListCapture(_ screens: [NSScreen]) -> [(NSScreen, CGImage?)]? {
        guard let make = windowListImage else { return nil }
        var out: [(NSScreen, CGImage?)] = []
        for s in screens {
            // on-screen windows (1), all of them (no window id), at full resolution (default options)
            guard let img = make(CGDisplayBounds(displayID(s)), 1, 0, 0)?.takeRetainedValue(),
                  img.width >= Int(s.frame.width * s.backingScaleFactor) - 2, !img.isBlank else { return nil }
            out.append((s, img))
        }
        return out
    }

    /// Captures all screens at once.
    @MainActor
    static func captureAll(only one: NSScreen? = nil) async throws -> [DisplayShot] {
        let screens = one.map { [$0] } ?? NSScreen.screens
        let wins = windowRects()
        var pairs: [(NSScreen, CGImage?)] = []
        if hasPermission, let quick = await areaCapture(screens) ?? windowListCapture(screens) {
            pairs = quick
        } else {
            var list = try await displays()
            // a display that was plugged in since the list was cached: ask again
            if screens.contains(where: { s in !list.contains { $0.displayID == displayID(s) } }) {
                invalidate()
                list = try await displays()
            }
            var jobs: [(NSScreen, SCDisplay)] = []
            for s in screens {
                if let d = list.first(where: { $0.displayID == displayID(s) }) { jobs.append((s, d)) }
            }
            let images: [CGImage?] = try await withThrowingTaskGroup(of: (Int, CGImage?).self) { group in
                for (i, (s, d)) in jobs.enumerated() {
                    let scale = s.backingScaleFactor
                    let size = s.frame.size
                    group.addTask {
                        let filter = SCContentFilter(display: d, excludingWindows: [])
                        let cfg = SCStreamConfiguration()
                        cfg.width = Int((size.width * scale).rounded())
                        cfg.height = Int((size.height * scale).rounded())
                        cfg.showsCursor = false
                        cfg.captureResolution = .best
                        cfg.scalesToFit = false
                        cfg.colorSpaceName = CGColorSpace.sRGB
                        // 8-bit color: otherwise the image can come as 16-bit floats, twice the memory
                        // and slow to sample for the magnifier and the colors
                        cfg.pixelFormat = kCVPixelFormatType_32BGRA
                        let img = await SCK.image(filter, cfg)
                        return (i, img)
                    }
                }
                var out = [CGImage?](repeating: nil, count: jobs.count)
                for try await (i, img) in group { out[i] = img }
                return out
            }
            pairs = jobs.enumerated().map { ($0.element.0, images[$0.offset]) }
        }
        var shots: [DisplayShot] = []
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        for (s, img) in pairs {
            guard let img else { continue }
            let f = s.frame
            // CG global (top-left of the primary display) -> this screen's flipped view coordinates
            let dy = primaryH - f.maxY
            let local = wins.compactMap { w -> SnapWindow? in
                let r = w.rect
                let v = CGRect(x: r.minX - f.minX, y: r.minY - dy, width: r.width, height: r.height)
                let clipped = v.intersection(CGRect(origin: .zero, size: f.size))
                return clipped.width >= 8 && clipped.height >= 8 ? SnapWindow(rect: clipped, pid: w.pid) : nil
            }
            shots.append(DisplayShot(screen: s, image: img, scale: CGFloat(img.width) / f.width, windows: local))
        }
        if shots.isEmpty { throw hasPermission ? CaptureError.failed("no display") : CaptureError.noPermission }
        return shots
    }

    /// Windows to snap to, front to back, in CG global coordinates: the windows of apps (layer 0)
    /// and small system ones such as menu bar items, open menus and the Dock. Transparent full-screen layers
    /// (Notification Center, gestures, Stage Manager…) are left out: under the mouse they would
    /// select the whole screen and nothing would be dimmed.
    private static func windowRects() -> [SnapWindow] {
        let me = ProcessInfo.processInfo.processIdentifier
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let screens = NSScreen.screens.map { $0.frame.size }
        var out: [SnapWindow] = []
        for w in info {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b) else { continue }
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            // up to open menus (pop-up menu level), above them the cursor, tooltips and such
            let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
            if alpha <= 0.01 || layer < 0 || layer > menuLevel { continue }
            // of Fastsnip: its pins, and its menu if open
            if pid == me && layer != NSWindow.Level.floating.rawValue && layer != menuLevel { continue }
            if layer != 0 {
                let big = screens.contains { r.width * r.height >= $0.width * $0.height * 0.5 }
                if big { continue }
            }
            // an open menu: the menu itself, not its window
            let id = w[kCGWindowNumber as String] as? CGWindowID ?? 0
            out.append(SnapWindow(rect: layer == menuLevel ? visiblePart(of: id, in: r) : r, pid: pid))
        }
        return out
    }

    /// An open menu's window is much larger than the menu: its shadow is drawn inside it (about
    /// 75 pt all round on macOS 26). The menu is where the window's picture is opaque. If the
    /// picture cannot be had, the whole window.
    private static func visiblePart(of id: CGWindowID, in r: CGRect) -> CGRect {
        // that window alone (8), its own bounds (1), at 1x (16): small and quick
        guard id != 0, r.width >= 1, r.height >= 1, let make = windowListImage,
              let img = make(.null, 8, id, 1 | 16)?.takeRetainedValue() else { return r }
        let W = img.width, H = img.height
        guard W > 0, H > 0,
              let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = ctx.data else { return r }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        let a = data.assumingMemoryBound(to: UInt8.self), row = ctx.bytesPerRow
        // Scan inward from each of the 4 edges so we stop as soon as we hit the opaque menu body.
        var y0 = 0
        topLoop: while y0 < H {
            let base = y0 * row
            for x in 0..<W where a[base + x] >= 128 { break topLoop }
            y0 += 1
        }
        guard y0 < H else { return r }
        var y1 = H - 1
        botLoop: while y1 > y0 {
            let base = y1 * row
            for x in 0..<W where a[base + x] >= 128 { break botLoop }
            y1 -= 1
        }
        var x0 = 0
        leftLoop: while x0 < W {
            for y in y0...y1 where a[y * row + x0] >= 128 { break leftLoop }
            x0 += 1
        }
        var x1 = W - 1
        rightLoop: while x1 > x0 {
            for y in y0...y1 where a[y * row + x1] >= 128 { break rightLoop }
            x1 -= 1
        }
        let kx = CGFloat(W) / r.width, ky = CGFloat(H) / r.height
        let v = CGRect(x: r.minX + CGFloat(x0) / kx, y: r.minY + CGFloat(y0) / ky,
                       width: CGFloat(x1 - x0 + 1) / kx, height: CGFloat(y1 - y0 + 1) / ky)
        return v.width >= 8 && v.height >= 8 ? v : r
    }
}

/// Helpers for CGImage.
extension CGImage {
    /// One flat color all over (what a capture gives when it is refused or not supported).
    var isBlank: Bool {
        var px = [UInt32](repeating: 0, count: 64)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &px, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .low
        ctx.draw(self, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        let first = px[0]
        return px.allSatisfy { $0 == first }
    }

    /// The color of one pixel (sRGB), or nil outside.
    func color(atPixel x: Int, _ y: Int) -> NSColor? {
        guard x >= 0, y >= 0, x < width, y < height,
              let one = cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    /// A blocky copy, `block` pixels per square, the same size as this image when drawn without interpolation.
    func pixelated(block: Int) -> CGImage? {
        let w = max(1, width / block), h = max(1, height / block)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(self, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
