import AppKit
import ScreenCaptureKit
import CoreMedia

/// The long screenshot (scrolling capture): the area chosen on the capture screen keeps growing
/// while the user scrolls what is under it, with the wheel, the trackpad or the keyboard, at their
/// own pace and in whatever app: nothing is sent to that app, so no Accessibility permission.
///
/// The capture screen is gone; a thin frame marks the area, a small bar under it has the size so
/// far and the buttons, and a strip beside it shows the picture as it grows. Return (✓) copies it,
/// Esc (✕) gives up; the keys are taken only while this runs.
///
/// Frames come from a ScreenCaptureKit stream of that area alone, at its pixel size, Fastsnip's own
/// windows left out of it. The stream only hands over a frame when something on the screen changed,
/// so while the page stands still nothing is done. Each frame goes to the `Stitcher`, on a queue of
/// its own; the frames are not kept.
final class ScrollCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private(set) static var current: ScrollCapture?
    static var isActive: Bool { current != nil }

    private let rect: CGRect              // the area: global Cocoa coordinates
    private let local: CGRect             // the area: points from its display's top left
    private let screen: NSScreen
    private let scale: CGFloat
    private let pixelSize: (Int, Int)
    private let queue = DispatchQueue(label: "sniplite.scroll", qos: .userInteractive)

    // on `queue`
    private var stitcher: Stitcher?
    private var stopped = false
    private var uiPending = false

    // on the main thread
    private var stream: SCStream?
    private var frameWindow: NSPanel?
    private var bar: ScrollBarPanel?
    private var strip: NSPanel?
    private var stripLayer: CALayer?
    private var stripCard: CALayer?, stripHalo: CALayer?, stripClip: CALayer?
    private var fadeTop: CAGradientLayer?, fadeBottom: CAGradientLayer?
    private var markLayer: CALayer?
    private var keys: [Int] = []
    private var ending = false
    private var ring: CALayer?
    private var banner: NSPanel?
    private let bannerLabel = NSTextField(labelWithString: "")
    /// Till when the note says the hint (a bar beside the area has no room for it).
    private var hintUntil = Date.distantPast
    /// The picture as last heard from the queue.
    private var seen = (rows: 0, lost: false, full: false)
    /// Esc (✕) once with more than a screen of picture: it asks for once more, for a while.
    private var discardAsked = false
    private var askCount = 0

    /// How it is going, told the same way by the bar's text, the frame's color and the note in the
    /// area: the eyes are on the page while it scrolls, so the frame round it is what is seen.
    enum Tone { case normal, warn, done }

    /// From the capture screen: `area` in that screen's flipped view coordinates (points from its top left).
    static func start(area: CGRect, on screen: NSScreen) {
        cancel()
        let s = screen.backingScaleFactor
        let a = CGRect(x: (area.minX * s).rounded() / s, y: (area.minY * s).rounded() / s,
                       width: (area.width * s).rounded() / s, height: (area.height * s).rounded() / s)
        guard a.width * s >= 32, a.height * s >= 32 else { NSSound.beep(); return }
        let c = ScrollCapture(area: a, on: screen)
        current = c
        c.begin()
    }

    /// Ended with nothing kept (a new capture began, say).
    static func cancel() { current?.end(nil) }

    private init(area: CGRect, on screen: NSScreen) {
        self.screen = screen
        local = area
        scale = screen.backingScaleFactor
        let f = screen.frame
        rect = CGRect(x: f.minX + area.minX, y: f.maxY - area.maxY, width: area.width, height: area.height)
        pixelSize = (Int((area.width * scale).rounded()), Int((area.height * scale).rounded()))
        super.init()
    }

    // MARK: start

    private func begin() {
        let (w, h) = pixelSize
        let vis = screen.frame
        let gap: CGFloat = 8
        let ocr = Prefs.shared.ocrEnabled
        let (barFrame, barStyle) = ScrollBarPanel.place(area: rect, on: vis, ocr: ocr)
        // the strip: right of the area (and of a bar beside it), else left, else none; a fifth as wide
        let tw = min(max(rect.width / 5, 90), 160)
        let right = barStyle == .side && barFrame.minX >= rect.maxX ? barFrame.maxX : rect.maxX
        let left = barStyle == .side && barFrame.maxX <= rect.minX ? barFrame.minX : rect.minX
        var sx = right + gap
        if sx + tw > vis.maxX { sx = left - gap - tw }
        let hasStrip = sx >= vis.minX && tw < rect.width
        let thumbPixels = hasStrip ? Int(tw * scale) : 0
        guard let st = Stitcher(width: w, height: h, thumbWidth: thumbPixels) else { NSSound.beep(); end(nil); return }
        queue.sync { stitcher = st }

        frameWindow = makeFrame()
        if hasStrip { strip = makeStrip(CGRect(x: sx, y: rect.minY, width: tw, height: rect.height)) }
        bar = ScrollBarPanel(frame: barFrame, style: barStyle, ocr: ocr) { [weak self] c in self?.command(c) }
        bar?.onWheel = { [weak self] in self?.dodge() }
        banner = makeBanner()
        if barStyle == .side {                           // no text on the bar: the hint a moment in the note
            hintUntil = Date().addingTimeInterval(4)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in self?.refreshLook() }
        }
        refreshLook()
        for p in [frameWindow, bar] as [NSPanel?] { p?.orderFrontRegardless() }   // the strip: with its first picture
        // the keyboard stays with the page being scrolled: Esc and Return come as hotkeys
        keys = [HotKeyCenter.shared.registerTemporary(keyCode: 0x35) { [weak self] in self?.command(.close) },
                HotKeyCenter.shared.registerTemporary(keyCode: 0x24) { [weak self] in self?.command(.ok) },
                HotKeyCenter.shared.registerTemporary(keyCode: 0x4C) { [weak self] in self?.command(.ok) }].compactMap { $0 }
        if keys.count < 3 { Log.write("scroll capture: Esc or Return is taken by another app; the bar's buttons still work") }
        Task { @MainActor in await startStream() }
    }

    @MainActor
    private func startStream() async {
        do {
            let content = try await SCK.shareableContent()
            guard !ending else { return }
            let id = Capture.displayID(screen)
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw SCK.Empty() }
            let me = getpid()
            let mine = content.applications.filter { $0.processID == me }
            let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            cfg.sourceRect = local
            cfg.width = pixelSize.0
            cfg.height = pixelSize.1
            cfg.scalesToFit = false
            cfg.captureResolution = .best
            cfg.showsCursor = false
            cfg.pixelFormat = kCVPixelFormatType_32BGRA
            cfg.colorSpaceName = CGColorSpace.sRGB
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            cfg.queueDepth = 3
            let s = SCStream(filter: filter, configuration: cfg, delegate: self)
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            stream = s
            _ = try await SCK.bridge { (done: @escaping @Sendable (Bool?, Error?) -> Void) in
                let both = SCK.UncheckedBox((self, s))
                s.startCapture { e in
                    done(e == nil ? true : nil, e)
                    // over by now (closed, or given up waiting for this): it would read the screen for good
                    DispatchQueue.main.async { if both.value.0.ending { both.value.1.stopCapture { _ in } } }
                }
            }
        } catch {
            guard !ending else { return }          // closed while it waited
            Log.write("scroll capture: the stream did not start: \(error)")
            NSSound.beep()
            end(nil)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Log.write("scroll capture: the stream stopped: \(error)")
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.ending else { return }
            self.command(.ok)                      // what there is, rather than nothing
        }
    }

    // MARK: frames (on `queue`)

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !stopped, let st = stitcher, sb.isValid else { return }
        // only frames with something new: the stream also sends "nothing changed"
        if let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
           let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw), status != .complete { return }
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        let pw = CVPixelBufferGetWidth(pb), ph = CVPixelBufferGetHeight(pb)
        var active = st
        if pw != st.width || ph != st.height {
            if !st.started, let resized = Stitcher(width: pw, height: ph, thumbWidth: st.thumbWidth) {
                stitcher = resized
                active = resized
            } else if pw < st.width || ph < st.height {
                return
            }
        }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let rows = active.rows, pos = active.pos, lost = active.lost
        guard active.add(base, bytesPerRow: CVPixelBufferGetBytesPerRow(pb)) else { return }
        if (rows != active.rows || pos != active.pos || lost != active.lost) && !uiPending { postUI() }
    }

    /// The bar's text and the strip, at most about 30 times a second.
    private func postUI() {
        guard let st = stitcher else { return }
        uiPending = true
        let now = (rows: st.rows, lost: st.lost, full: st.full)
        let maxThumbRows = Int(rect.height * scale)
        let thumb = st.thumbImage(maxRows: maxThumbRows)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.seen = now
            self.refreshLook()
            if let thumb { self.showThumb(thumb) }
            self.queue.async { self.uiPending = false }
        }
    }

    // MARK: the end

    private func command(_ c: Toolbar.Command) {
        guard !ending else { return }
        if c == .close {
            // a long picture is not thrown away by one key pressed by mistake: once more, soon
            if seen.rows > pixelSize.1 && !discardAsked {
                discardAsked = true
                askCount += 1
                let n = askCount
                refreshLook()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    guard let self, self.askCount == n, !self.ending else { return }
                    self.discardAsked = false
                    self.refreshLook()
                }
                return
            }
            end(nil)
            return
        }
        if (c == .ocr || c == .ocrCopy) && !Prefs.shared.ocrEnabled { return }
        end(c)
    }

    /// Stops reading the screen, closes the windows; with a command, does it with the picture.
    private func end(_ c: Toolbar.Command?) {
        guard !ending else { return }
        ending = true
        if ScrollCapture.current === self { ScrollCapture.current = nil }   // over now: F1 at once opens a capture
        for k in keys { HotKeyCenter.shared.unregisterTemporary(k) }
        keys = []
        stream?.stopCapture { _ in }
        stream = nil
        for p in [frameWindow, strip, bar, banner] as [NSPanel?] { p?.orderOut(nil); p?.close() }
        frameWindow = nil; strip = nil; bar = nil; banner = nil
        let rect = rect, scale = scale, screen = screen
        Work.begin()                               // till the picture is where it goes
        queue.async { [self] in
            stopped = true
            var img: CGImage?
            if let st = stitcher, c != nil, st.started {
                st.finish()
                img = st.makeImage()
            }
            stitcher = nil                         // the canvas goes with it, if no picture was made of it
            DispatchQueue.main.async {
                defer { Work.end() }
                CaptureSession.releaseMemory()
                guard let c, let img else { return }
                Log.write("scroll capture: \(img.width) x \(img.height)")
                Self.deliver(img, c, near: rect, scale: scale, screen: screen)
            }
        }
    }

    private static func deliver(_ img: CGImage, _ c: Toolbar.Command, near rect: CGRect, scale: CGFloat, screen: NSScreen) {
        let size = CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)
        switch c {
        case .save: Saver.saveOrAsk(img, size: size)
        case .pin:
            // as tall as fits on the screen; the wheel zooms it
            let vis = screen.visibleFrame
            let k = min(1, vis.height / size.height)
            let s = CGSize(width: size.width * k, height: size.height * k)
            let y = min(max(rect.maxY - s.height, vis.minY), vis.maxY - s.height)
            PinWindow.show(img, frame: CGRect(x: rect.minX, y: y, width: s.width, height: s.height))
        case .ocr: OCR.recognize(img, on: screen) { text in OCRPanel.show(text, near: rect) }
        case .ocrCopy:
            OCR.recognize(img, on: screen) { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text.plain, forType: .string)
                Notice.copied(text: text.plain, title: L.t("textCopied"), on: screen)
            }
        default: copyPNG(img, scale: scale)
        }
    }

    /// To the clipboard as PNG only, made off the main thread: a long picture as TIFF too (what
    /// `Clipboard.copy` adds) would be as large again as its pixels, and the main thread would
    /// stop for as long as both take. The PNG says its resolution, so it pastes at screen size.
    private static func copyPNG(_ img: CGImage, scale: CGFloat) {
        Work.begin()
        let before = NSPasteboard.general.changeCount
        DispatchQueue.global(qos: .userInitiated).async {
            let data = NSMutableData()
            var ok = false
            if let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) {
                let dpi = 72 * scale
                CGImageDestinationAddImage(dest, img, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
                ok = CGImageDestinationFinalize(dest)
            }
            DispatchQueue.main.async {
                defer { Work.end() }
                guard ok else { NSSound.beep(); return }
                let pb = NSPasteboard.general
                guard pb.changeCount == before else { return }   // something else was copied since: that stays
                pb.clearContents()
                pb.setData(data as Data, forType: .png)
                Notice.copied(img)
            }
        }
    }

    /// The frame, the bar, the strip and the note: kept out of pictures of the screen (a quick
    /// capture taken meanwhile), but for the hidden switch's, which is of the screen as it looks.
    func inPictures(_ on: Bool) {
        for p in [frameWindow, strip, bar, banner] as [NSPanel?] { p?.sharingType = on ? .readOnly : .none }
    }

    /// The bar inside the area, the mouse on it, the wheel turned: it goes to the area's other
    /// end, out of the way of the page being scrolled (it is not in the stream, it hides nothing).
    private func dodge() {
        guard let b = bar, b.style == .inside else { return }
        var f = b.frame
        f.origin.y = f.midY < rect.midY ? rect.maxY - 6 - f.height : rect.minY + 6
        b.setFrame(f, display: true, animate: true)
        refreshLook()
    }

    // MARK: windows

    private static func panel(_ r: CGRect, mouse: Bool) -> NSPanel {
        let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = OverlayWindow.editLevel
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.ignoresMouseEvents = !mouse
        p.animationBehavior = .none
        p.sharingType = .none                     // see inPictures; the stream leaves out all of Fastsnip's windows
        return p
    }

    /// A ring just outside the area; the mouse goes through it to the page.
    private func makeFrame() -> NSPanel {
        let t: CGFloat = 2
        let p = Self.panel(rect.insetBy(dx: -t, dy: -t), mouse: false)
        let v = NSView(frame: NSRect(origin: .zero, size: p.frame.size))
        v.wantsLayer = true
        v.layer?.borderWidth = t
        v.layer?.borderColor = Palette.accent.cgColor
        v.layer?.actions = ["borderColor": NSNull()]
        ring = v.layer
        p.contentView = v
        return p
    }

    /// A note at the top of the area, for what needs the eyes now (too fast, as long as it gets).
    private func makeBanner() -> NSPanel {
        let p = Self.panel(CGRect(x: rect.midX, y: rect.maxY - 40, width: 10, height: 28), mouse: false)
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 28))
        v.wantsLayer = true
        v.layer?.cornerRadius = 14
        bannerLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        bannerLabel.textColor = .white
        bannerLabel.alignment = .center
        bannerLabel.lineBreakMode = .byTruncatingTail
        v.addSubview(bannerLabel)
        p.contentView = v
        return p
    }

    /// The bar's text, the frame's color and the note, from what was last heard.
    private func refreshLook() {
        let (w, h) = pixelSize
        let text: String, tone: Tone
        if discardAsked { text = L.t("longDiscard"); tone = .warn }
        else if seen.lost { text = L.t("longLost"); tone = .warn }
        else if seen.full { text = L.t("longFull"); tone = .done }
        else { text = L.t("longHint"); tone = .normal }     // the keys, all along: the strip shows the length
        bar?.update(text: text, tone: tone, detail: "\(w) × \(max(seen.rows, h)) px")
        let color: NSColor = tone == .warn ? .systemOrange : tone == .done ? .systemGray : Palette.accent
        ring?.borderColor = color.cgColor
        guard let b = banner, let v = b.contentView else { return }
        let hint = tone == .normal && Date() < hintUntil
        guard tone != .normal || hint, rect.height >= 80 else { b.orderOut(nil); return }   // a small area: the frame says it
        bannerLabel.stringValue = text
        bannerLabel.sizeToFit()
        let lw = ceil(bannerLabel.frame.width), bw = min(lw + 28, rect.width - 16), bh: CGFloat = 28
        // at the area's top; under the bar when the bar is there
        var top = rect.maxY - 12
        if let bf = bar?.frame, bar?.style == .inside, bf.maxY > rect.midY { top = bf.minY - 8 }
        let f = CGRect(x: (rect.midX - bw / 2).rounded(), y: top - bh, width: bw, height: bh)
        if b.frame != f { b.setFrame(f, display: false) }
        bannerLabel.frame = NSRect(x: 14, y: (bh - bannerLabel.frame.height) / 2, width: bw - 28, height: bannerLabel.frame.height)
        v.layer?.backgroundColor = color.withAlphaComponent(0.94).cgColor
        if !b.isVisible { b.orderFrontRegardless() }
    }

    /// The strip with the picture so far, around where the page is now, the frame now marked on
    /// it: a card as tall as the picture shown, from the area's top down (the area's height at
    /// most), not shown until there is a picture. The window keeps its size (a window resized
    /// shows a frame of the old contents in the new size: the card would jump); only the card's
    /// layers change, all at once. Edged and shadowed, so a white page shows on a white screen.
    private static let stripMargin: CGFloat = 10      // room for the shadow

    private func makeStrip(_ r: CGRect) -> NSPanel {
        let m = Self.stripMargin
        let p = Self.panel(r.insetBy(dx: -m, dy: -m), mouse: false)
        let v = NSView(frame: NSRect(origin: .zero, size: p.frame.size))
        v.wantsLayer = true
        let root = v.layer!
        let card = CALayer()                          // the shadow and the edges
        card.cornerRadius = 5
        card.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        card.borderWidth = 1
        card.borderColor = NSColor(white: 0, alpha: 0.35).cgColor
        card.shadowColor = NSColor.black.cgColor
        card.shadowOpacity = 0.35
        card.shadowRadius = 5
        card.shadowOffset = CGSize(width: 0, height: -1.5)
        card.isHidden = true
        let halo = CALayer()                          // a light ring outside: the edge on dark screens too
        halo.cornerRadius = 6
        halo.borderWidth = 1
        halo.borderColor = NSColor(white: 1, alpha: 0.55).cgColor
        let clip = CALayer()
        clip.cornerRadius = 5
        clip.masksToBounds = true
        let img = CALayer()
        img.contentsGravity = .resize                 // the layer is made the picture's size
        img.contentsScale = scale
        let mark = CALayer()
        mark.borderWidth = 2
        mark.borderColor = Palette.accent.cgColor
        mark.backgroundColor = Palette.accent.withAlphaComponent(0.12).cgColor
        mark.isHidden = true
        // where the picture goes on past the strip: a fade at that edge
        let fades = [CAGradientLayer(), CAGradientLayer()]
        for (i, f) in fades.enumerated() {
            let dark = NSColor(white: 0.1, alpha: 0.55).cgColor, clear = NSColor(white: 0.1, alpha: 0).cgColor
            f.colors = i == 0 ? [clear, dark] : [dark, clear]     // layer coordinates go up: [bottom, top]
            f.isHidden = true
        }
        fadeTop = fades[0]; fadeBottom = fades[1]
        for l in [card, halo, clip, img, mark] + fades { l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()] }
        root.addSublayer(card)
        card.addSublayer(halo)
        card.addSublayer(clip)
        clip.addSublayer(img)
        clip.addSublayer(mark)
        for f in fades { clip.addSublayer(f) }
        stripCard = card; stripHalo = halo; stripClip = clip; stripLayer = img; markLayer = mark
        p.contentView = v
        return p
    }

    /// The thumb's mark: in its picture's pixels, from its top.
    private func showThumb(_ t: Stitcher.Thumb) {
        let img = t.image, mark = t.mark
        guard let p = strip, let card = stripCard, let layer = stripLayer else { return }
        let m = Self.stripMargin
        let w = CGFloat(img.width) / scale, ih = CGFloat(img.height) / scale, h = min(ih, rect.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // layer coordinates go up from the bottom: the card's top at the area's top
        card.frame = CGRect(x: m, y: m + rect.height - h, width: w, height: h)
        card.shadowPath = CGPath(roundedRect: card.bounds, cornerWidth: 5, cornerHeight: 5, transform: nil)
        stripHalo?.frame = card.bounds.insetBy(dx: -1, dy: -1)
        stripClip?.frame = card.bounds
        layer.frame = CGRect(x: 0, y: h - ih, width: w, height: ih)
        layer.contents = img
        if let mk = mark {
            let top = mk.minY / scale, height = mk.height / scale
            markLayer?.frame = CGRect(x: 0, y: h - top - height, width: w, height: height)
            markLayer?.isHidden = false
        } else {
            markLayer?.isHidden = true
        }
        let fh = min(22, h / 4)
        fadeTop?.frame = CGRect(x: 0, y: h - fh, width: w, height: fh)
        fadeBottom?.frame = CGRect(x: 0, y: 0, width: w, height: fh)
        fadeTop?.isHidden = !t.above
        fadeBottom?.isHidden = !t.below
        card.isHidden = false
        CATransaction.commit()
        if !p.isVisible { p.orderFrontRegardless() }
    }
}

/// The bar with the buttons and what the picture is now. Clicks on it do not take the keyboard
/// from the page being scrolled. Under the area, else over it; for an area as tall as the screen,
/// a column of buttons beside it; for one as large as the screen, inside it, at its bottom.
final class ScrollBarPanel: NSPanel {
    enum Style { case outside, side, inside }
    let style: Style
    /// The wheel turned over it (the bar inside the area: it goes out of the way).
    var onWheel: (() -> Void)?
    private let label = NSTextField(labelWithString: "")
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let unit: CGFloat = 30, thick: CGFloat = 36

    private static func commands(ocr: Bool) -> [(Toolbar.Command, String, String)] {
        var cmds: [(Toolbar.Command, String, String)] = []
        if ocr { cmds += [(.ocr, "text.viewfinder", L.t("longOcr")), (.ocrCopy, "list.clipboard", L.t("longOcrCopy"))] }
        return cmds + [(.pin, "pin", L.t("longPin")), (.save, "square.and.arrow.down", L.t("longSave")),
                       (.close, "xmark", L.t("close")), (.ok, "square.on.square", L.t("ok"))]
    }

    /// The text: as wide as the longest it says (the hint with the keys, the warnings).
    private static var textWidth: CGFloat {
        let says = ["longHint", "longLost", "longFull", "longDiscard"].map { L.t($0) }
        let widest = says.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 160
        return min(max(ceil(widest) + 26, 160), 380)
    }

    /// Where the bar goes, and how.
    static func place(area: CGRect, on vis: CGRect, ocr: Bool) -> (CGRect, Style) {
        let n = CGFloat(commands(ocr: ocr).count), gap: CGFloat = 8
        let w = textWidth + n * unit + 12, h = thick
        let x = min(max(area.maxX - w, vis.minX), max(vis.minX, vis.maxX - w))
        if area.minY - gap - h >= vis.minY { return (CGRect(x: x, y: area.minY - gap - h, width: w, height: h).integral, .outside) }
        if area.maxY + gap + h <= vis.maxY { return (CGRect(x: x, y: area.maxY + gap, width: w, height: h).integral, .outside) }
        // a column, its last button (copy) at the area's bottom, where the bar would be
        let ch = n * unit + 12, cy = max(area.minY, vis.minY + 4)
        if area.height >= ch {
            if area.maxX + gap + h <= vis.maxX { return (CGRect(x: area.maxX + gap, y: cy, width: h, height: ch).integral, .side) }
            if area.minX - gap - h >= vis.minX { return (CGRect(x: area.minX - gap - h, y: cy, width: h, height: ch).integral, .side) }
        }
        let ix = min(max(area.maxX - 6 - w, vis.minX), max(vis.minX, vis.maxX - w))    // whole, on the screen
        return (CGRect(x: ix, y: area.minY + 6, width: w, height: h).integral, .inside)
    }

    init(frame: CGRect, style: Style, ocr: Bool, onCommand: @escaping (Toolbar.Command) -> Void) {
        self.style = style
        let cmds = Self.commands(ocr: ocr), unit = Self.unit
        let w = frame.width, h = frame.height
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = OverlayWindow.editLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        sharingType = .none

        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 9
        bg.layer?.masksToBounds = true
        // a row: the text, then the buttons from the right; a column: the buttons, copy at the bottom
        let vertical = style == .side
        let textW = vertical ? 0 : w - CGFloat(cmds.count) * unit - 12
        label.font = Self.font
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 12, y: (h - 16) / 2, width: max(textW - 16, 0), height: 16)
        if !vertical { bg.addSubview(label) }
        for (i, (c, sym, tip)) in cmds.enumerated() {
            let b = ToolButton(.symbol(sym), tip: tip, size: unit)
            b.toolTip = tip
            b.prominent = c == .ok
            b.onClick = { onCommand(c) }
            b.frame.origin = vertical ? CGPoint(x: (w - unit) / 2, y: h - 6 - CGFloat(i + 1) * unit)
                                      : CGPoint(x: textW + CGFloat(i) * unit, y: (h - unit) / 2)
            bg.addSubview(b)
        }
        contentView = bg
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began || event.phase == [] && event.momentumPhase == [] { onWheel?() }
    }

    /// `detail`: the size in pixels, when the mouse is on the text.
    func update(text: String, tone: ScrollCapture.Tone, detail: String) {
        label.stringValue = text
        label.textColor = tone == .warn ? .systemOrange : tone == .done ? .secondaryLabelColor : .labelColor
        label.toolTip = detail
    }
}
