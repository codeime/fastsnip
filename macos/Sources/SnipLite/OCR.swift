import AppKit
import CoreML
import ImageIO
import os
import Vision

/// Recognized text: plain (columns separated by tabs, so a table pastes into a spreadsheet as cells)
/// and, when it looks like a table, Markdown.
struct OCRText {
    var plain: String
    var markdown: String?
}

/// Text recognition with Apple's Vision framework, entirely on this Mac (no module to install).
enum OCR {
    /// The recognition languages: Chinese of the system's kind and English. Fewer languages and no
    /// language detection keep a recognition well under a second.
    private static var languages: [String] {
        let first = L.current == .zhHant ? "zh-Hant" : "zh-Hans"
        var langs = [first, "en-US"]
        let pref = Locale.preferredLanguages.first ?? ""
        if pref.hasPrefix("ja") { langs.insert("ja-JP", at: 0) }
        if pref.hasPrefix("ko") { langs.insert("ko-KR", at: 0) }
        return langs
    }

    private static func request() -> VNRecognizeTextRequest {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        // Revision 2 reads Chinese and English as revision 3 does, but is ready in about 2 s the first
        // time; revision 3 has the Neural Engine compile a model first, about 30 s, on the CPU too
        // (macOS 27). Where revision 2 lacks a language (Japanese, Korean), the newest one.
        let newest = req.revision
        if VNRecognizeTextRequest.supportedRevisions.contains(VNRecognizeTextRequestRevision2) {
            req.revision = VNRecognizeTextRequestRevision2
            let known = Set((try? req.supportedRecognitionLanguages()) ?? [])
            if !languages.allSatisfy(known.contains) { req.revision = newest }
        }
        req.usesLanguageCorrection = true
        req.automaticallyDetectsLanguage = false
        req.recognitionLanguages = languages
        // the CPU: nothing to prepare for another processor
        if ProcessInfo.processInfo.environment["SNIPLITE_OCR_ANE"] == nil,
           let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { return true }; return false }) {
            for stage in [VNComputeStage.main, .postProcessing] { req.setComputeDevice(cpu, for: stage) }
        }
        return req
    }

    /// Runs in the helper process (`Fastsnip --ocr-helper <image>`): prints one line per piece of
    /// text, "x y w h<TAB>text" in pixels from the top left, then exits.
    static func helperMain(_ path: String) -> Int32 {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return 1 }
        let req = request()
        var out = ""
        var above: [CGRect] = []                                   // kept from the slice before, in the overlap
        for t in slices(width: img.width, height: img.height) {
            var kept: [CGRect] = []
            let part = t.rows.count == img.height ? img : img.cropping(to: CGRect(x: 0, y: t.rows.lowerBound, width: img.width, height: t.rows.count))
            guard let part else { return 2 }
            do { try VNImageRequestHandler(cgImage: part, options: [:]).perform([req]) } catch { return 2 }
            let w = CGFloat(part.width), h = CGFloat(part.height), y0 = CGFloat(t.rows.lowerBound)
            for o in req.results ?? [] {
                guard let best = o.topCandidates(1).first else { continue }
                let s = best.string
                // a character or two, at the lowest confidence there is (0.3): an icon taken for text
                if best.confidence < 0.31, s.count <= 2 { continue }
                let b = o.boundingBox  // normalized, bottom-left origin
                let y = y0 + (1 - b.maxY) * h, bh = b.height * h
                // where the slices meet, the two may put a line's middle either side: the lower slice
                // takes a little before, unless the upper one has it already
                let box = CGRect(x: b.minX * w, y: y, width: b.width * w, height: bh), mid = Int(y + bh / 2)
                guard mid < t.own.upperBound, mid >= t.own.lowerBound - (t.own.lowerBound > 0 ? 50 : 0),
                      !above.contains(where: { same($0, box) }) else { continue }
                kept.append(box)
                let line = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
                out += String(format: "%.1f %.1f %.1f %.1f\t", b.minX * w, y, b.width * w, bh) + line + "\n"
            }
            FileHandle.standardOutput.write(out.data(using: .utf8) ?? Data())
            out = ""
            above = kept.filter { $0.maxY > CGFloat(t.own.upperBound - 200) }
        }
        return 0
    }

    /// The same line, read by two slices.
    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        let i = a.intersection(b)
        return !i.isNull && i.height > min(a.height, b.height) / 2 && i.width > min(a.width, b.width) / 3
    }

    /// A picture much taller than wide (a scrolling capture) read in slices: Vision makes a picture
    /// smaller to read it, and one many screens tall would be made too small to read. The slices
    /// overlap by more than a line is tall; a line is kept from the slice its middle is in the own
    /// part of (`own`: the slice less half the overlap at each end shared with another), where it
    /// is whole. Others: one slice, all of it.
    static func slices(width w: Int, height h: Int) -> [(rows: Range<Int>, own: Range<Int>)] {
        let tall = min(max(w * 3 / 2, 1600), 4000), overlap = 300
        guard h > tall + tall / 2 else { return [(0..<h, 0..<h)] }
        let n = Int((Double(h - overlap) / Double(tall - overlap)).rounded(.up))
        let step = Double(h - overlap) / Double(n)            // equal slices, the last one not a sliver
        let start = (0...n).map { $0 == n ? h - overlap : Int((Double($0) * step).rounded()) }
        // slice i: from start[i] to the overlap past start[i + 1]; it and the next split the overlap
        return (0..<n).map { i in
            (start[i]..<start[i + 1] + overlap,
             (i == 0 ? 0 : start[i] + overlap / 2)..<(i == n - 1 ? h : start[i + 1] + overlap / 2))
        }
    }

    /// Recognizes in a child process: Vision keeps its models (over 100 MB) for the life of the
    /// process that used them, so they go away with the helper instead of staying in Fastsnip.
    /// A notice says it is reading, until done; no text, or a failure, is said here too, and
    /// `done` (on the main thread) is only called with text. With those notices off in Settings,
    /// no text or a failure is a beep.
    static func recognize(_ img: CGImage, on screen: NSScreen?, done: @escaping (OCRText) -> Void) {
        Work.begin()
        let notice = Notice.busy(.ocr, L.t("reading"), slow: L.t("readingSlow"), on: screen)
        DispatchQueue.global(qos: .userInteractive).async {
            let t = Date()
            let items = runHelper(img)
            let text = items.map(layout)
            Log.write(String(format: "OCR %.2fs%@", Date().timeIntervalSince(t), items == nil ? " failed" : ""))
            DispatchQueue.main.async {
                defer { Work.end() }
                Notice.done(notice)                  // first: the notices may have been turned off meanwhile
                if let text, !text.plain.isEmpty { done(text); return }
                if !Prefs.shared.shows(.ocr) { NSSound.beep() }
                if text == nil { Notice.show(.ocr, .symbol("exclamationmark.triangle.fill", .systemOrange), L.t("ocrFailed"), on: screen) }
                else { Notice.show(.ocr, .symbol("text.magnifyingglass", .secondaryLabelColor), L.t("noText"), on: screen) }
            }
        }
    }

    /// The pieces of text the helper found (pixels from the top left), or nil if it failed.
    private static func runHelper(_ img: CGImage) -> [(CGRect, String)]? {
        // uncompressed: a whole screen as PNG takes 150 ms to write and read, as TIFF 15; written
        // from the picture to the file, with no copy of it in memory (a long one is large)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Fastsnip-ocr-\(UUID().uuidString).tiff")
        defer { try? FileManager.default.removeItem(at: url) }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.tiff" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 1]] as CFDictionary)
        guard CGImageDestinationFinalize(dest), let exe = Bundle.main.executablePath else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["--ocr-helper", url.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        // a helper that hangs is stopped after 60 s, and 20 s more for each more slice
        let finished = OSAllocatedUnfairLock(initialState: false)
        let pid = p.processIdentifier
        let watchdog = DispatchWorkItem {
            guard !finished.withLock({ $0 }) else { return }
            kill(pid, SIGTERM)
        }
        let more = Double(slices(width: img.width, height: img.height).count - 1) * 20
        DispatchQueue.global().asyncAfter(deadline: .now() + 60 + more, execute: watchdog)
        let out = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        finished.withLock { $0 = true }
        watchdog.cancel()
        guard p.terminationReason == .exit, p.terminationStatus == 0 else { return nil }
        var items: [(CGRect, String)] = []
        for line in (String(data: out, encoding: .utf8) ?? "").split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let n = parts[0].split(separator: " ").compactMap { Double($0) }
            guard n.count == 4 else { continue }
            items.append((CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), String(parts[1])))
        }
        return items
    }

    /// Puts the pieces into lines (by vertical overlap) and columns (by wide gaps).
    static func layout(_ items: [(CGRect, String)]) -> OCRText {
        let sorted = items.sorted { $0.0.midY < $1.0.midY }
        var lines: [[(CGRect, String)]] = []
        for it in sorted {
            if var last = lines.last, let ref = last.first {
                let top = max(ref.0.minY, it.0.minY), bot = min(ref.0.maxY, it.0.maxY)
                if bot - top > 0.5 * min(ref.0.height, it.0.height) {
                    last.append(it); lines[lines.count - 1] = last; continue
                }
            }
            lines.append([it])
        }
        var out: [[String]] = []
        for line in lines {
            let row = line.sorted { $0.0.minX < $1.0.minX }
            var cells: [String] = []
            var prev: CGRect?
            for (r, s) in row {
                if let p = prev, r.minX - p.maxX <= max(p.height, r.height) * 1.2, let a = cells.last {
                    let latin = (a.last.map { $0.isASCII } ?? false) && (s.first.map { $0.isASCII } ?? false)
                    cells[cells.count - 1] = a + (latin ? " " : "") + s
                } else {
                    cells.append(s)
                }
                prev = r
            }
            out.append(cells)
        }
        let plain = out.map { $0.joined(separator: "\t") }.joined(separator: "\n")
        var md: String?
        let multi = out.filter { $0.count > 1 }
        if multi.count >= 2 {
            let cols = out.map(\.count).max() ?? 0
            var rows = out.map { r -> String in
                let cells = r + Array(repeating: "", count: cols - r.count)
                return "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
            }
            rows.insert("|" + Array(repeating: " --- |", count: cols).joined(), at: 1)
            md = rows.joined(separator: "\n")
        }
        return OCRText(plain: plain, markdown: md)
    }
}

/// The recognized text beside where it came from, to read, edit and copy.
final class OCRPanel: NSPanel {
    private static var open: [OCRPanel] = []
    static var count: Int { open.count }
    private let textView = NSTextView()
    private let result: OCRText

    static func show(_ t: OCRText, near r: CGRect) {
        let p = OCRPanel(t, near: r)
        open.append(p)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(p.textView)
    }

    private init(_ t: OCRText, near r: CGRect) {
        result = t
        let w: CGFloat = 380, h: CGFloat = min(max(r.height, 220), 520)
        let vis = (NSScreen.screens.first { $0.frame.intersects(r) } ?? NSScreen.main)?.visibleFrame ?? r
        var x = r.maxX + 10
        if x + w > vis.maxX { x = r.minX - 10 - w }
        if x < vis.minX { x = max(vis.minX, min(r.minX, vis.maxX - w)) }
        var y = r.maxY - h
        y = min(max(vis.minY, y), max(vis.minY, vis.maxY - h))
        super.init(contentRect: NSRect(x: x, y: y, width: w, height: h),
                   styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        title = L.t("ocrTitle")
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        textView.isRichText = false
        TextInput.quiet(textView)
        textView.font = .systemFont(ofSize: 13)
        textView.string = t.plain
        // a table's columns line up: a tab stop after each column's widest cell
        let font = NSFont.systemFont(ofSize: 13)
        var widths: [CGFloat] = []
        for line in t.plain.split(separator: "\n") {
            for (i, cell) in line.split(separator: "\t", omittingEmptySubsequences: false).dropLast().enumerated() {
                let cw = (String(cell) as NSString).size(withAttributes: [.font: font]).width
                if i < widths.count { widths[i] = max(widths[i], cw) } else { widths.append(cw) }
            }
        }
        if !widths.isEmpty {
            let ps = NSMutableParagraphStyle()
            var x: CGFloat = 0
            ps.tabStops = widths.map { x += $0 + 20; return NSTextTab(textAlignment: .left, location: x) }
            ps.defaultTabInterval = 40
            textView.defaultParagraphStyle = ps
            textView.typingAttributes[.paragraphStyle] = ps
            textView.textStorage?.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: (t.plain as NSString).length))
        }
        textView.isEditable = true
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView

        let copy = NSButton(title: L.t("copyAll"), target: self, action: #selector(copyAll))
        copy.keyEquivalent = "\r"
        var buttons: [NSView] = [copy]
        if t.markdown != nil {
            buttons.insert(NSButton(title: L.t("copyMarkdown"), target: self, action: #selector(copyMarkdown)), at: 0)
        }
        let bar = NSStackView(views: [NSView()] + buttons)
        bar.orientation = .horizontal
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 8, right: 8)

        let stack = NSStackView(views: [scroll, bar])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.setHuggingPriority(.defaultLow, for: .vertical)
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        bar.setContentHuggingPriority(.required, for: .vertical)
        contentView = stack
        textView.frame = NSRect(x: 0, y: 0, width: w, height: h - 40)
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        Notice.copied(text: s, title: L.t("textCopied"), on: screen)
    }

    @objc private func copyAll() {
        let s = textView.selectedRange().length > 0
            ? (textView.string as NSString).substring(with: textView.selectedRange()) : textView.string
        copy(s)
    }

    @objc private func copyMarkdown() {
        guard let md = result.markdown else { return }
        copy(md)
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        OCRPanel.open.removeAll { $0 === self }
        super.close()
    }
}
