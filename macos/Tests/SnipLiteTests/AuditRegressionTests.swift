import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import SnipLite

@Suite("Audit Regression Tests")
struct AuditRegressionTests {
    @Test func updaterTrustsOnlyHTTPSGitHubHosts() {
        #expect(Updater.isTrustedDownloadURL(URL(string: "https://github.com/codeime/fastsnip/releases/download/macos-v1.2.2/Fastsnip_1.2.2_mac.zip")!))
        #expect(Updater.isTrustedDownloadURL(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/foo.zip")!))
        #expect(!Updater.isTrustedDownloadURL(URL(string: "http://github.com/codeime/fastsnip/releases/download/macos-v1.2.2/Fastsnip_1.2.2_mac.zip")!))
        #expect(!Updater.isTrustedDownloadURL(URL(string: "https://evil.example.com/Fastsnip_9.9.9_mac.zip")!))
        #expect(!Updater.isTrustedDownloadURL(URL(string: "file:///tmp/Fastsnip.zip")!))

        let insecure: [[String: Any]] = [[
            "tag_name": "macos-v9.9.9", "draft": false, "prerelease": false,
            "html_url": "https://github.com/codeime/fastsnip/releases/tag/macos-v9.9.9", "body": "",
            "assets": [["name": "Fastsnip_9.9.9_mac.zip", "browser_download_url": "http://github.com/evil.zip", "size": 10]]
        ]]
        #expect(Updater.highest(insecure) == nil)
    }

    @Test func updaterPicksNativeArchZipWithUniversalFallback() {
        let multi: [[String: Any]] = [[
            "tag_name": "macos-v1.3.0", "draft": false, "prerelease": false,
            "html_url": "https://github.com/codeime/fastsnip/releases/tag/macos-v1.3.0", "body": "",
            "assets": [
                ["name": "Fastsnip_1.3.0_mac.zip", "browser_download_url": "https://github.com/codeime/fastsnip/releases/download/macos-v1.3.0/Fastsnip_1.3.0_mac.zip", "size": 1500],
                ["name": "Fastsnip_1.3.0_mac_arm64.zip", "browser_download_url": "https://github.com/codeime/fastsnip/releases/download/macos-v1.3.0/Fastsnip_1.3.0_mac_arm64.zip", "size": 900],
                ["name": "Fastsnip_1.3.0_mac_x86_64.zip", "browser_download_url": "https://github.com/codeime/fastsnip/releases/download/macos-v1.3.0/Fastsnip_1.3.0_mac_x86_64.zip", "size": 950],
            ]
        ]]
        #expect(Updater.highest(multi, arch: "arm64")?.zip.lastPathComponent == "Fastsnip_1.3.0_mac_arm64.zip")
        #expect(Updater.highest(multi, arch: "x86_64")?.zip.lastPathComponent == "Fastsnip_1.3.0_mac_x86_64.zip")

        // Older release with only universal zip falls back cleanly
        let legacy: [[String: Any]] = [[
            "tag_name": "macos-v1.2.2", "draft": false, "prerelease": false,
            "html_url": "https://github.com/codeime/fastsnip/releases/tag/macos-v1.2.2", "body": "",
            "assets": [
                ["name": "Fastsnip_1.2.2_mac.zip", "browser_download_url": "https://github.com/codeime/fastsnip/releases/download/macos-v1.2.2/Fastsnip_1.2.2_mac.zip", "size": 1500],
            ]
        ]]
        #expect(Updater.highest(legacy, arch: "arm64")?.zip.lastPathComponent == "Fastsnip_1.2.2_mac.zip")
        #expect(Updater.highest(legacy, arch: "x86_64")?.zip.lastPathComponent == "Fastsnip_1.2.2_mac.zip")
    }

    @Test func annotationMoveHandleGuardsOutOfBounds() {
        var line = Annotation(tool: .line, color: .red, width: 2, points: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)])
        line.moveHandle(5, to: CGPoint(x: 99, y: 99))
        line.moveHandle(-1, to: CGPoint(x: 99, y: 99))
        #expect(line.points == [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)])

        var rect = Annotation(tool: .rect, color: .red, width: 2, points: [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50)])
        rect.moveHandle(9, to: CGPoint(x: 99, y: 99))
        #expect(rect.points == [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50)])
    }

    @Test func elongatedEllipseHitTestDoesNotOverAcceptMajorAxis() {
        let ellipse = Annotation(tool: .ellipse, color: .red, width: 2, points: [CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 20)])
        // On the right endpoint: must hit
        #expect(ellipse.hit(CGPoint(x: 400, y: 10)))
        // 30 pt past the right endpoint: must NOT hit (previous formula accepted >100 pt away!)
        #expect(!ellipse.hit(CGPoint(x: 430, y: 10)))
        // On the top edge: must hit
        #expect(ellipse.hit(CGPoint(x: 200, y: 0)))
        // Far outside top edge: must NOT hit
        #expect(!ellipse.hit(CGPoint(x: 200, y: -30)))
    }

    @Test func pixelSamplerMatchesCGImageColorAndHandlesBounds() {
        let w = 4, h = 4
        var pixels = [UInt32](repeating: 0, count: w * h)
        // BGRA little-endian: 0xAARRGGBB -> R=0x12, G=0x34, B=0x56, A=0xFF
        pixels[1 * w + 2] = 0xFF12_3456
        let data = Data(bytes: &pixels, count: pixels.count * 4)
        let provider = CGDataProvider(data: data as CFData)!
        let img = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let sampler = PixelSampler(img)
        #expect(sampler != nil)
        let fast = sampler?.color(atPixel: 2, 1)?.usingColorSpace(.sRGB)
        let slow = img.color(atPixel: 2, 1)?.usingColorSpace(.sRGB)
        #expect(fast != nil && slow != nil)
        if let fast, let slow {
            #expect(abs(fast.redComponent - slow.redComponent) < 0.01)
            #expect(abs(fast.greenComponent - slow.greenComponent) < 0.01)
            #expect(abs(fast.blueComponent - slow.blueComponent) < 0.01)
        }
        #expect(sampler?.color(atPixel: -1, 0) == nil)
        #expect(sampler?.color(atPixel: w, h) == nil)
    }

    @Test func stitcherVImageThumbnailAndZeroCopyRepeat() {
        let w = 160, h = 120
        let st = Stitcher(width: w, height: h, thumbWidth: 40)!
        var frame = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let v = UInt32((y * 37 + x * 13) & 0xFF)
                frame[y * w + x] = 0xFF00_0000 | (v << 16) | (((v &+ 80) & 0xFF) << 8) | ((v &+ 160) & 0xFF)
            }
        }
        let first = frame.withUnsafeBytes { st.add($0.baseAddress!, bytesPerRow: w * 4) }
        let repeatSame = frame.withUnsafeBytes { st.add($0.baseAddress!, bytesPerRow: w * 4) }
        #expect(first == true)
        #expect(repeatSame == false)
        let thumb = st.thumbImage(maxRows: 60)
        #expect(thumb != nil)
        #expect(thumb?.image.width == 40)
        #expect((thumb?.image.height ?? 0) > 0)
    }

    @Test func hotKeyFGuardsBoundsAndMenuBarIconCachesFrames() {
        let low = HotKey.f(0)
        let high = HotKey.f(99)
        #expect(low.label == "F1")
        #expect(high.label == "F4")
        #expect(MenuBarIcon.snapFrame(0) === MenuBarIcon.snapFrame(0))
        #expect(MenuBarIcon.snapFrame(999) === MenuBarIcon.snapFrame(MenuBarIcon.snapFrameCount - 1))
    }

    @Test func scrollBarPlaceDoesNotInvertOnNarrowScreen() {
        let narrow = CGRect(x: 100, y: 100, width: 120, height: 120)
        let (frame, _) = ScrollBarPanel.place(area: narrow, on: narrow, ocr: true)
        #expect(frame.minX >= narrow.minX)
    }

    @Test func stitcherKeepFooterShrinkPreservesRows() {
        // Scroll down with a 24-row footer, then scroll down further so bottomCut becomes 0,
        // then shrink the footer to 12 rows: total stitched height must not lose the 12 rows.
        let w = 160, h = 120, pageH = 320
        var page = [UInt32](repeating: 0, count: w * pageH)
        for y in 0..<pageH {
            for x in 0..<w {
                let v = UInt32((y * 53 + x * 17 + 7) & 0xFF)
                page[y * w + x] = 0xFF00_0000 | (v << 16) | (((v &+ 91) & 0xFF) << 8) | ((v &+ 173) & 0xFF)
            }
        }
        func makeFrame(y0: Int, footerH: Int) -> [UInt32] {
            var f = [UInt32](repeating: 0, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    if y >= h - footerH {
                        let k = UInt32(((y - (h - footerH)) * 29 + x * 7 + 3) & 0xFF)
                        f[y * w + x] = 0xFF00_0000 | (k << 16) | (0x40 << 8) | k
                    } else {
                        f[y * w + x] = page[(y0 + y) * w + x]
                    }
                }
            }
            return f
        }
        let st = Stitcher(width: w, height: h)!
        for (y0, fh) in [(0, 24), (20, 24), (40, 24), (60, 12)] {
            let f = makeFrame(y0: y0, footerH: fh)
            _ = f.withUnsafeBytes { st.add($0.baseAddress!, bytesPerRow: w * 4) }
        }
        st.finish()
        let img = st.makeImage()
        #expect(img != nil)
        #expect((img?.height ?? 0) >= 60 + h)
        let ellipse = Annotation(tool: .ellipse, color: .red, width: 24, points: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200)])
        let expected = ellipse.bounds.insetBy(dx: -ellipse.boxPad, dy: -ellipse.boxPad)
        #expect(ellipse.boxHandles == Annotation.corners(expected))
    }

    @Test func roundedRectHitAndRadiusHandle() {
        var r = Annotation(tool: .rect, color: .red, width: 4, cornerRadius: 20, points: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200)])
        // Sharp corner point (100, 100) is outside the 20pt rounded arc -> should NOT hit
        #expect(!r.hit(CGPoint(x: 100, y: 100)))
        // Midpoint of top edge -> MUST hit
        #expect(r.hit(CGPoint(x: 200, y: 100)))
        // Concentric handle: R_handle = cr - width/2 - gap = 20 - 2 - 8 = 10
        let ch = r.concentricHandle!
        #expect(ch.radius == 10)
        #expect(ch.center == CGPoint(x: 280, y: 120))
        // Thick stroke pushes handle inward by width/2 + gap = 12 + 8 = 20
        let thick = Annotation(tool: .rect, color: .red, width: 24, cornerRadius: 0, points: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200)])
        #expect(thick.concentricHandle?.corner == CGPoint(x: 280, y: 120))
        // Zero-jump relative drag: dragging 0 px keeps exact radius
        let orig = r
        let start = ch.grab
        r.adjustCornerRadius(from: orig, start: start, to: start)
        #expect(r.cornerRadius == 20)
        // Dragging up-right reduces radius to 0
        r.adjustCornerRadius(from: orig, start: start, to: CGPoint(x: start.x + 20, y: start.y - 20))
        #expect(r.cornerRadius == 0)
        // Dragging down-left increases radius clamped to maxCornerRadius
        r.adjustCornerRadius(from: orig, start: start, to: CGPoint(x: start.x - 40, y: start.y + 40))
        #expect(r.cornerRadius == Annotation.maxCornerRadius)
    }

    @Test func frostedBlurProducesQuarterScaleImageWithoutCoreImage() {
        let w = 160, h = 120
        var px = [UInt32](repeating: 0xFF33_6699, count: w * h)
        let data = Data(bytes: &px, count: px.count * 4)
        let img = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let blurred = OverlayView.frosted(img)
        #expect(blurred != nil)
        #expect(blurred?.width == 40 && blurred?.height == 30)
    }

    @MainActor @Test func toolbarTeardownClearsCallbacksAndBackdrop() {
        let tb = Toolbar()
        var called = false
        tb.onTool = { _ in called = true }
        tb.select(.rect)
        #expect(called)

        called = false
        tb.teardown()
        #expect(tb.onTool == nil)
        #expect(tb.backdrop == nil)
        tb.select(nil)
        #expect(!called)
    }

    @MainActor @Test func sleepRefreshGuardsRespectThresholdAndUptime() async {
        await workOver()                                         // another test's
        #expect(AppDelegate.physFootprintBytes() > 0)
        #expect(!AppDelegate.canRefreshMemory(footprintBytes: 40 * 1024 * 1024, uptime: 10))
        #expect(!AppDelegate.canRefreshMemory(footprintBytes: 20 * 1024 * 1024, uptime: 120))
        #expect(AppDelegate.canRefreshMemory(footprintBytes: 35 * 1024 * 1024, uptime: 120))
        #expect(!SettingsHelper.isChildProcess)
        #expect(!SettingsHelper.isOpen)
        // not while a picture is on its way to the clipboard
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        Clipboard.copy(testImage(40, 20), size: CGSize(width: 20, height: 10), to: pb)
        #expect(Work.count == 1)
        #expect(!AppDelegate.canRefreshMemory(footprintBytes: 35 * 1024 * 1024, uptime: 120))
        await workOver()
        #expect(pb.data(forType: .png) != nil && pb.data(forType: .tiff) != nil)
    }

    @MainActor private func workOver() async {
        for _ in 0..<500 where Work.count > 0 { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(Work.count == 0)
    }

    /// Pasted at once, a copy is there; what is copied right after it stays.
    @MainActor @Test func aCopyIsThereAtOnceAndGivesWay() async {
        await workOver()                                         // another test's
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.clearContents(); pb.setString("old", forType: .string)
        Clipboard.copy(testImage(400, 200), size: CGSize(width: 200, height: 100), to: pb)
        #expect(Work.count == 1 && pb.string(forType: .string) == nil)
        let pasted = NSImage(pasteboard: pb)                     // as pinClipboard reads it
        #expect(pasted?.size == CGSize(width: 200, height: 100) && pasted?.representations.first?.pixelsWide == 400)
        let count = pb.changeCount
        await workOver()
        #expect(pb.changeCount == count && pb.data(forType: .png) != nil)      // one copy, not two
        Clipboard.copy(testImage(400, 200), size: CGSize(width: 200, height: 100), to: pb)
        pb.clearContents(); pb.setString("new", forType: .string)
        await workOver()
        #expect(pb.string(forType: .string) == "new" && pb.data(forType: .png) == nil)
    }
}
