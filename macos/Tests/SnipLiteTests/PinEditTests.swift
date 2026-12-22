import AppKit
import Testing
@testable import SnipLite

/// A picture with a color of its own in every pixel (red: the column, green: the row).
func testImage(_ w: Int, _ h: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) -> CGImage {
    if space.model == .monochrome {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: 0)!
        ctx.setFillColor(gray: 0.5, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }
    var px = [UInt8]()
    for y in 0..<h { for x in 0..<w { px += [UInt8(x % 256), UInt8(y % 256), 0, 255] } }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

private func rgb(_ i: CGImage?, _ x: Int, _ y: Int) -> [Int] {
    guard let c = i?.color(atPixel: x, y) else { return [] }
    return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
}

private func compose(_ a: [Annotation], _ img: CGImage, _ f: CGRect, _ area: CGRect, scale: CGFloat = 2, pixels: Bool = false) -> CGImage? {
    OverlayView.compose(a, on: img, shownIn: f, area: area, screenScale: scale, pixels: pixels, mosaic: { _ in nil })
}

@Suite struct PinEditTests {
    /// A hide box in blue.
    private func box(_ r: CGRect) -> Annotation {
        Annotation(tool: .mosaic, color: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1), width: 4, mosaicMode: .rect, solid: true,
                   points: [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)])
    }

    /// Shown at a quarter of its size, partly off the screen: all its pixels stay, but for those drawn on.
    @Test func aPinKeepsItsOwnPixels() {
        let img = testImage(200, 240), f = CGRect(x: -10, y: 30, width: 50, height: 60)
        let out = compose([box(CGRect(x: 0, y: 40, width: 10, height: 10))], img, f, f)
        #expect(out?.width == 200 && out?.height == 240)
        #expect(rgb(out, 0, 0) == [0, 0, 0] && rgb(out, 199, 239) == [199, 239, 0])      // no edge drawn in
        #expect(rgb(out, 39, 60) == [39, 60, 0] && rgb(out, 60, 39) == [60, 39, 0])
        #expect(rgb(out, 40, 40) == [0, 0, 255] && rgb(out, 79, 79) == [0, 0, 255])      // the box: 4 pixels a point
        #expect(rgb(out, 80, 60) == [80, 60, 0] && rgb(out, 60, 80) == [60, 80, 0])
    }

    @Test func aPartOfAPinIsCutOutOfIt() {
        let img = testImage(200, 240), f = CGRect(x: 100, y: 100, width: 50, height: 60)
        let part = CGRect(x: 110, y: 120, width: 20, height: 10)
        let plain = compose([], img, f, part)
        #expect(plain?.width == 80 && plain?.height == 40)
        #expect(rgb(plain, 0, 0) == [40, 80, 0])
        let drawn = compose([box(CGRect(x: 110, y: 120, width: 5, height: 5))], img, f, part)
        #expect(rgb(drawn, 0, 0) == [0, 0, 255] && rgb(drawn, 20, 20) == [60, 100, 0])
        #expect(compose([], img, f, CGRect(x: 0, y: 0, width: 50, height: 50)) == nil)
    }

    /// Zoomed in, drawings are as sharp as on the screen; undrawn, the picture is not enlarged.
    @Test func aPinShownLargeIsEnlargedToDrawOn() {
        let img = testImage(20, 10), f = CGRect(x: 0, y: 0, width: 100, height: 50)
        #expect(compose([], img, f, f)?.width == 20)
        let out = compose([box(CGRect(x: 50, y: 0, width: 50, height: 50))], img, f, f, pixels: true)
        #expect(out?.width == 200 && out?.height == 100)
        #expect(rgb(out, 0, 0) == [0, 0, 0] && rgb(out, 95, 95) == [9, 9, 0] && rgb(out, 100, 50) == [0, 0, 255])
    }

    @Test func aGrayPictureCanBeDrawnOn() {
        let img = testImage(40, 40, space: CGColorSpaceCreateDeviceGray()), f = CGRect(x: 0, y: 0, width: 20, height: 20)
        let out = compose([box(CGRect(x: 0, y: 0, width: 5, height: 5))], img, f, f)
        #expect(rgb(out, 2, 2) == [0, 0, 255])
    }

    /// The zoom stays, and with it the size the pin is copied and saved at.
    @MainActor @Test func anEditedPinKeepsItsZoom() {
        let p = PinWindow(image: testImage(80, 40), frame: CGRect(x: 100, y: 100, width: 40, height: 20))
        p.zoom(by: 2, around: CGPoint(x: 100, y: 100))
        #expect(p.frame.size == CGSize(width: 80, height: 40))
        p.replaceImage(testImage(40, 40), baseSize: CGSize(width: 20, height: 20))
        #expect(p.zoom == 2 && p.baseSize == CGSize(width: 20, height: 20) && p.frame.size == CGSize(width: 40, height: 40))
        #expect(PinWindow.count == 1)                            // known again, had it been closed
        p.close()
        #expect(PinWindow.count == 0)
    }

    /// A capture kept while the save panel is open goes back only to the screen it was made for.
    @MainActor @Test func aCaptureKnowsItsScreen() throws {
        let screen = try #require(NSScreen.screens.first), id = Capture.displayID(screen), size = screen.frame.size
        let session = CaptureSession(mode: .normal)
        let w = OverlayWindow(shot: DisplayShot(screen: screen, image: testImage(40, 30), scale: 1, windows: []), session: session)
        defer { w.teardown(); w.close() }
        #expect(w.belongs(on: id, size: size))
        #expect(!w.belongs(on: id &+ 1, size: size) && !w.belongs(on: id, size: CGSize(width: size.width / 2, height: size.height)))
        let r = CGRect(x: 100, y: 50, width: 400, height: 300)
        #expect(CaptureSession.fitted(CGSize(width: 200, height: 100), in: r) == CGRect(x: 200, y: 150, width: 200, height: 100))
        #expect(CaptureSession.fitted(CGSize(width: 800, height: 300), in: r) == CGRect(x: 100, y: 125, width: 400, height: 150))
    }

    /// No answer from macOS: a new capture may start, but not at once, and not over one that shows.
    @MainActor @Test func aCaptureWithoutAnAnswerGivesWay() {
        let s = CaptureSession(mode: .normal), now = CACurrentMediaTime()
        #expect(!s.isStuck(at: now) && s.isStuck(at: now + CaptureSession.patience + 1))
    }

    @Test func aFileIsWrittenOrTheReasonThrown() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("save-\(UUID().uuidString)")
        #expect(throws: (any Error).self) { try Saver.write(testImage(4, 4), size: CGSize(width: 2, height: 2), to: dir.appendingPathComponent("a.png")) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["a.png", "a.jpg"] {
            let u = dir.appendingPathComponent(name)
            try Saver.write(testImage(4, 4), size: CGSize(width: 2, height: 2), to: u)
            #expect(NSImage(contentsOf: u)?.size == CGSize(width: 2, height: 2))
        }
    }
}

/// What the settings process and the main one say to each other.
@MainActor @Suite struct SettingsProcessTests {
    @Test func linesAreReadWhole() {
        var b = Data("noise\nupdate-ready /tmp/a b/Fast".utf8)
        #expect(SettingsHelper.read(&b).isEmpty)
        b.append(Data("snip.app\nupdate-cancelled\nupdate-ready relative\nupd".utf8))
        #expect(SettingsHelper.read(&b) == [.updateReady(URL(fileURLWithPath: "/tmp/a b/Fastsnip.app")), .updateCancelled])
        #expect(String(decoding: b, as: UTF8.self) == "upd")
    }

    @Test func answersAreRead() {
        let some = SettingsHelper.readLoaded(SettingsHelper.loadedAnswer("7", [.capture, .ocrCopy]))
        #expect(some?.id == 7 && some?.failed == [.capture, .ocrCopy])
        let none = SettingsHelper.readLoaded(SettingsHelper.loadedAnswer("8", []))
        #expect(none?.id == 8 && none?.failed == [])
        #expect(SettingsHelper.readLoaded("|capture") == nil && SettingsHelper.readLoaded("x") == nil)
        let k = SettingsHelper.readFKey("122,512")
        #expect(k?.code == 122 && k?.mods == 512 && SettingsHelper.readFKey("122") == nil)
    }

    /// The update the settings process hands over waits for work to be over; given up, it goes.
    @Test func aHandedOverUpdateWaitsAndCanBeDropped() async throws {
        for _ in 0..<500 where Work.count > 0 { try await Task.sleep(nanoseconds: 10_000_000) }     // another test's
        let u = Updater.shared, swap = Updater.swap
        var swapped: [URL] = []
        Updater.swap = { new, _ in swapped.append(new) }
        defer { Updater.swap = swap }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("adopt-\(UUID().uuidString)")
        let new = dir.appendingPathComponent("Fastsnip.app")
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        Work.begin()
        u.adopt(new)
        #expect(u.state == .waiting && swapped.isEmpty)
        u.dropAdopted()
        #expect(u.state == .idle && !FileManager.default.fileExists(atPath: dir.path))
        Work.end()
        u.adopt(new)
        #expect(swapped == [new])
        // it cannot be put in place: the settings process is told, once
        var told: [String] = []
        let tell = Updater.tellFailed
        Updater.tellFailed = { told.append($0) }
        defer { Updater.tellFailed = tell }
        u.swapFailed("no")
        #expect(u.state == .failed("no") && told == ["no"])
        u.swapFailed("again")
        #expect(told == ["no"])
        // one waiting gives way to the next; told it failed, the one that waits says so and lets it go
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        let dir2 = FileManager.default.temporaryDirectory.appendingPathComponent("adopt-\(UUID().uuidString)")
        let new2 = dir2.appendingPathComponent("Fastsnip.app")
        try FileManager.default.createDirectory(at: new2, withIntermediateDirectories: true)
        Work.begin()
        u.adopt(new); u.adopt(new2)
        #expect(u.state == .waiting && !FileManager.default.fileExists(atPath: dir.path) && FileManager.default.fileExists(atPath: new2.path))
        u.handOverFailed("why")
        #expect(u.state == .failed("why") && !FileManager.default.fileExists(atPath: dir2.path))
        u.adopt(new2)
        u.dropAdopted()
        Work.end()
        #expect(u.state == .idle)
    }
}
