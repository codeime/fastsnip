import AppKit
import Testing
@testable import SnipLite

/// The capture screen repaints what changed, and only that.
@MainActor @Suite struct DrawingTests {
    private func event(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ w: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// The capture screen on a pin of 200 x 200 at (50, 50), in a window far off every screen (one
    /// not shown at all is never painted).
    private func overlay() throws -> (OverlayView, NSWindow) {
        let screen = try #require(NSScreen.screens.first), size = CGSize(width: 400, height: 300)
        let v = OverlayView(shot: DisplayShot(screen: screen, image: testImage(400, 300), scale: 1, windows: []), session: CaptureSession(mode: .normal))
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        v.frame = CGRect(origin: .zero, size: size)
        w.contentView = v
        w.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        w.orderFrontRegardless()
        v.editPin(testImage(200, 200), at: CGRect(x: 50, y: 50, width: 200, height: 200), pixels: false)
        return (v, w)
    }

    /// Delete or undo in the middle of a drag: the drag must not go on with another drawing.
    @Test func keysWaitForADragToEnd() throws {
        let (v, w) = try overlay()
        defer { v.teardown(); w.close() }
        v.toolbar.select(.rect)
        for x in [70, 160] as [CGFloat] {
            v.mouseDown(with: event(.leftMouseDown, x, 220, w))
            v.mouseDragged(with: event(.leftMouseDragged, x + 50, 170, w))
            v.mouseUp(with: event(.leftMouseUp, x + 50, 170, w))
        }
        let before = v.annotations
        #expect(before.count == 2)
        v.mouseDown(with: event(.leftMouseDown, 70, 195, w))         // the first one's left side
        v.mouseDragged(with: event(.leftMouseDragged, 76, 195, w))
        let delete = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                                   context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 0x33))
        v.keyDown(with: delete)
        v.mouseDragged(with: event(.leftMouseDragged, 80, 195, w))
        v.mouseUp(with: event(.leftMouseUp, 80, 195, w))
        #expect(v.annotations.count == 2 && v.annotations[1] == before[1] && v.annotations[0] != before[0])
        v.keyDown(with: delete)
        #expect(v.annotations == [before[1]])
    }

    @Test func finishedDrawingsAreNotRepaintedWhileDrawing() throws {
        let (v, w) = try overlay()
        defer { v.teardown(); w.close() }
        let views = v.subviews.compactMap { $0 as? DrawView }
        // below the shapes: the pin; then the finished drawings and the one being drawn
        let finished = views[1], canvas = views[2]
        v.toolbar.select(.marker)
        func draw(_ y: CGFloat) {
            v.mouseDown(with: event(.leftMouseDown, 80, y, w))
            for x in stride(from: 90, through: 180, by: 10) { v.mouseDragged(with: event(.leftMouseDragged, CGFloat(x), y, w)); v.updateLayer() }
        }
        draw(200)
        #expect(finished.isHidden && !canvas.isHidden)
        v.mouseUp(with: event(.leftMouseUp, 180, 200, w)); v.updateLayer()
        #expect(!finished.isHidden && !finished.needsDisplay)      // painted already: no frame without the drawing
        w.displayIfNeeded()
        try #require(!finished.needsDisplay)
        draw(120)
        #expect(!finished.needsDisplay && !canvas.isHidden)
        v.mouseUp(with: event(.leftMouseUp, 180, 120, w))
        #expect(v.render()?.width == 200)
    }

    /// Drawn without a layer of its own, a see-through stroke crossing itself still shows once.
    @Test func aStrokeCrossingItselfShowsOnce() throws {
        for tool in [Tool.pen, .marker] {
            let ctx = try #require(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            let a = Annotation(tool: tool, color: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.5), width: 8,
                               points: [[10, 50], [50, 50], [90, 50], [90, 90], [50, 90], [50, 50], [50, 5]].map { CGPoint(x: $0[0], y: $0[1]) })
            a.draw(in: ctx, mosaic: { _ in nil }, screenRect: .zero)
            let img = try #require(ctx.makeImage())
            let once = try #require(img.color(atPixel: 25, 49)), twice = try #require(img.color(atPixel: 50, 49))
            #expect(abs(once.redComponent - twice.redComponent) < 0.01)
            #expect(abs(once.redComponent - (tool == .pen ? 0.5 : 0.8)) < 0.02)
        }
    }
}
