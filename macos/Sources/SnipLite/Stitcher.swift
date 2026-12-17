import CoreGraphics
import Foundation
import Darwin

/// The long screenshot's picture: frames of one screen area, read while the user scrolls, either
/// way, put together by their rows. The matching is the Windows version's (src/scroll.c):
///
///   Every row of a frame gets one hash per vertical strip (`strips` of them, the margins left out:
///   a scroll bar moves at its own speed). Each row whose hash is rare among the canvas rows near
///   the last position votes for the position that would put it on the canvas row with the same
///   hash. Rows of plain background are everywhere and vote for nothing; neither does a row that
///   looks as it did in the frame before (a side bar, a header: they did not move with the page).
///   The position with the most votes wins if it is clear of the runner-up; otherwise the frame is
///   left out (`lost`) until one fits again.
///
///   The canvas grows at both ends: the frame's rows below what it has are appended, those above
///   it put in front. Canvas rows are counted from the first frame's top (`top` goes negative as
///   the page is scrolled up). Rows at the top or the bottom of the frame that stay where they are
///   while the page moves (a header, a footer) are not part of the page: they are kept aside, once,
///   and put at the top and the bottom of the picture at the end (`finish`).
///
/// Memory: the canvas is reserved for its largest size either way from where it starts, and the
/// system gives it pages only as rows are written, so it costs what the picture is, no more; the
/// frames are not kept (one copy of the last). The picture is made on the canvas itself, not a copy.
///
/// Not thread safe: one queue feeds it.
final class Stitcher {
    static let strips = 8
    static let maxRows = 32_000
    static let maxPixels = 40_000_000          // 160 MB of picture at most

    let width: Int, height: Int
    let maxRows: Int
    /// The canvas: its rows top..<bottom, 0 the first frame's top row.
    private(set) var top = 0, bottom = 0
    /// The canvas row at the top of the last frame that fitted.
    private(set) var pos = 0
    /// The last frame did not fit: the user scrolled too far at once.
    private(set) var lost = false
    private(set) var full = false
    private(set) var started = false
    /// Rows of the header and the footer kept aside.
    private(set) var headRows = 0, footRows = 0
    /// The canvas begins (ends) with a frame's first (last) rows: a header (footer), if one is found.
    private var rawTop = false, rawBottom = false
    /// Rows taken off the canvas top (bottom) as a header (footer), still there to give back.
    private var topCut = 0, bottomCut = 0
    /// How tall the picture is so far (the footer comes at the end).
    var rows: Int { bottom - top + headRows }

    private let physRows: Int                  // rows reserved
    private let origin: Int                    // where canvas row 0 is in them
    private var canvas: UnsafeMutablePointer<UInt32>?
    private let canvasBytes: Int
    private let chash: UnsafeMutablePointer<UInt32>      // strips hashes per canvas row, reserved like the canvas
    private let chashBytes: Int
    private var fhash: UnsafeMutablePointer<UInt32>      // this frame's, per row
    private var phash: UnsafeMutablePointer<UInt32>      // the frame before's
    private let shot: UnsafeMutablePointer<UInt32>       // this frame, packed
    private let head: UnsafeMutablePointer<UInt32>       // the header, the footer: height / 2 rows at most
    private let foot: UnsafeMutablePointer<UInt32>
    private let x0: Int, sw: Int                         // the strips: first column, width
    private struct Slot { var epoch: UInt32 = 0; var key: UInt32 = 0; var n: Int32 = 0; var r0: Int32 = 0, r1: Int32 = 0, r2: Int32 = 0 }
    private let table: UnsafeMutablePointer<Slot>
    private var curEpoch: UInt32 = 0
    /// Overlays: for each canvas row, the screen row (of the area) it was taken from; for each screen
    /// row, how often what it showed of the page disagreed with what that page row looked like
    /// elsewhere (a floating button, a fade over the page's edge stay at their screen rows and
    /// spoil whatever passes under them).
    private let src: UnsafeMutablePointer<Int16>
    private let doubt: UnsafeMutablePointer<Int32>
    private let tsize: Int
    private let vote: UnsafeMutablePointer<Int32>

    /// Width of the on-demand preview thumbnail (0: none).
    let thumbWidth: Int

    init?(width w: Int, height h: Int, thumbWidth tw: Int = 0) {
        guard w >= 16, h >= 16 else { return nil }
        width = w; height = h
        maxRows = max(min(Self.maxRows, Self.maxPixels / w), 2 * h)
        physRows = 2 * maxRows + 3 * h
        origin = maxRows + h
        x0 = w / 16
        sw = max((w - 2 * x0) / Self.strips, 1)
        var t = 1024
        while t < 6 * h { t *= 2 }
        tsize = t
        canvasBytes = physRows * w * 4
        chashBytes = physRows * Self.strips * 4
        thumbWidth = tw > 0 && tw < w ? tw : 0
        guard let c = Self.reserve(canvasBytes) else { return nil }
        guard let ch = Self.reserve(chashBytes) else { munmap(c, canvasBytes); return nil }
        canvas = c.bindMemory(to: UInt32.self, capacity: physRows * w)
        chash = ch.bindMemory(to: UInt32.self, capacity: physRows * Self.strips)
        fhash = .allocate(capacity: h * Self.strips)
        phash = .allocate(capacity: h * Self.strips)
        shot = .allocate(capacity: w * h)
        head = .allocate(capacity: w * (h / 2))
        foot = .allocate(capacity: w * (h / 2))
        table = .allocate(capacity: t)
        table.initialize(repeating: Slot(), count: t)
        vote = .allocate(capacity: 2 * h + 1)
        src = .allocate(capacity: physRows)
        doubt = .allocate(capacity: h)
        doubt.initialize(repeating: 0, count: h)
    }

    deinit {
        if let canvas { munmap(canvas, canvasBytes) }
        munmap(chash, chashBytes)
        fhash.deallocate(); phash.deallocate(); shot.deallocate(); head.deallocate(); foot.deallocate()
        table.deallocate(); vote.deallocate(); src.deallocate(); doubt.deallocate()
    }

    /// Address space only: pages come when first written.
    private static func reserve(_ bytes: Int) -> UnsafeMutableRawPointer? {
        let p = mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)
        return p == MAP_FAILED ? nil : p
    }

    // MARK: rows

    @inline(__always)
    private static func stripHash(_ p: UnsafePointer<UInt32>, _ n: Int) -> UInt32 {
        var a: UInt64 = 0x9E37_79B9_7F4A_7C15, b: UInt64 = 0xC2B2_AE3D_27D4_EB4F
        let raw = UnsafeRawPointer(p)
        var i = 0
        while i + 4 <= n {                         // two chains: the multiplies overlap
            a = (a ^ raw.loadUnaligned(fromByteOffset: i * 4, as: UInt64.self)) &* 0xFF51_AFD7_ED55_8CCD
            b = (b ^ raw.loadUnaligned(fromByteOffset: i * 4 + 8, as: UInt64.self)) &* 0xC4CE_B9FE_1A85_EC53
            i += 4
        }
        while i < n { a = (a ^ UInt64(p[i])) &* 0xFF51_AFD7_ED55_8CCD; i += 1 }
        a = (a ^ (b >> 32 | b << 32)) &* 0x9E37_79B9_7F4A_7C15
        let h = UInt32(truncatingIfNeeded: a >> 32)
        return h == 0 ? 1 : h                      // 0 marks a free slot
    }

    private func hashFrame(_ pixels: UnsafeRawPointer, bytesPerRow: Int) {
        let S = Self.strips
        for y in 0..<height {
            let row = (pixels + y * bytesPerRow + x0 * 4).assumingMemoryBound(to: UInt32.self)
            let out = fhash + y * S
            for s in 0..<S { out[s] = Self.stripHash(row + s * sw, sw) }
        }
    }

    /// Canvas row r's pixels, its hashes.
    @inline(__always) private func px(_ c: UnsafeMutablePointer<UInt32>, _ r: Int) -> UnsafeMutablePointer<UInt32> { c + (origin + r) * width }
    @inline(__always) private func hashes(_ r: Int) -> UnsafeMutablePointer<UInt32> { chash + (origin + r) * Self.strips }

    @inline(__always)
    private func slot(_ key: UInt32, epoch: UInt32) -> Int {
        let mask = tsize - 1
        var i = Int(key) & mask
        while table[i].epoch == epoch && table[i].key != key { i = (i + 1) & mask }
        return i
    }

    /// Where on the canvas this frame's top row is; nil when it cannot be told.
    private func place() -> Int? {
        let h = height, S = Self.strips
        let base = pos - h, nbin = 2 * h + 1
        let lo = max(pos - h, top), hi = min(pos + 2 * h, bottom)
        vote.update(repeating: 0, count: nbin)
        for s in 0..<S {
            curEpoch &+= 1
            if curEpoch == 0 {
                table.update(repeating: Slot(), count: tsize)
                curEpoch = 1
            }
            let ep = curEpoch
            var r = lo
            while r < hi {
                let key = hashes(r)[s]
                let i = slot(key, epoch: ep)
                if table[i].epoch != ep {
                    table[i] = Slot(epoch: ep, key: key, n: 1, r0: Int32(r))
                } else {
                    switch table[i].n {
                    case 1: table[i].r1 = Int32(r)
                    case 2: table[i].r2 = Int32(r)
                    default: break
                    }
                    table[i].n += 1
                }
                r += 1
            }
            for y in 0..<h {
                let key = fhash[y * S + s]
                if key == phash[y * S + s] { continue }  // as in the frame before: it says nothing about where
                let e = table[slot(key, epoch: ep)]
                if e.epoch != ep || e.n > 3 { continue } // not on the canvas here, or everywhere on it
                for j in 0..<Int(e.n) {
                    let row = Int(j == 0 ? e.r0 : j == 1 ? e.r1 : e.r2)
                    let bin = row - y - base
                    if bin >= 0 && bin < nbin { vote[bin] += 1 }
                }
            }
        }
        var best = -1, most: Int32 = 0, next: Int32 = 0
        for i in 0..<nbin {
            let v = vote[i]
            if v > most { next = most; most = v; best = i }
            else if v > next { next = v }
        }
        if most >= Int32(max(16, h / 8)) && most >= 2 * next { return base + best }
        // What changed is on the canvas nowhere near (something on the page changed where it
        // stands, or the page went too far). Still in place if the frame looks like the canvas there,
        // by the strips that have something (unlike the row above: plain background matches anywhere).
        var same = 0, all = 0, y = max(0, top - pos)
        while y < h && pos + y < bottom {
            let f = fhash + y * S, c = hashes(pos + y)
            for s in 0..<S where y == 0 || f[s] != f[s - S] {
                all += 1
                if f[s] == c[s] { same += 1 }
            }
            y += 1
        }
        return all > 0 && same * 4 >= all ? pos : nil
    }

    /// Rows of this frame that stayed as in the frame before, from its top (or its bottom) on, while
    /// the page moved: a header (a footer). None if they are all alike, a plain band, which would
    /// look the same however the page moved.
    private func still(fromBottom: Bool) -> Int {
        let h = height, S = Self.strips
        func row(_ i: Int) -> Int { fromBottom ? h - 1 - i : i }
        var n = 0
        while n < h / 2 && memcmp(fhash + row(n) * S, phash + row(n) * S, S * 4) == 0 { n += 1 }
        var i = 1
        while i < n && memcmp(fhash + row(i) * S, fhash + row(0) * S, S * 4) == 0 { i += 1 }
        return i < n ? n : 0
    }

    /// Room left: in the picture, and in the rows reserved below (above) the canvas, with some
    /// kept for the footer (header) the end puts there.
    private var roomBelow: Int { max(0, min(maxRows - (bottom - top), physRows - height / 2 - (origin + bottom))) }
    private var roomAbove: Int { max(0, min(maxRows - (bottom - top), origin + top - height / 2)) }

    /// `count` rows of the frame, from its row y, under the canvas.
    private func append(_ y: Int, _ count: Int) {
        guard let canvas else { return }
        let n = min(count, roomBelow)
        guard n > 0 else { full = true; return }
        px(canvas, bottom).update(from: shot + y * width, count: n * width)
        hashes(bottom).update(from: fhash + y * Self.strips, count: n * Self.strips)
        for i in 0..<n { src[origin + bottom + i] = Int16(y + i) }
        bottom += n
        full = roomBelow == 0
    }

    /// `count` rows of the frame, from its row y, above the canvas (those nearest it, if not all fit).
    private func prepend(_ y: Int, _ count: Int) {
        guard let canvas else { return }
        let n = min(count, roomAbove)
        guard n > 0 else { full = true; return }
        let from = y + count - n
        px(canvas, top - n).update(from: shot + from * width, count: n * width)
        hashes(top - n).update(from: fhash + from * Self.strips, count: n * Self.strips)
        for i in 0..<n { src[origin + top - n + i] = Int16(from + i) }
        top -= n
        full = roomAbove == 0
    }

    // MARK: frames

    private func copyShot(_ pixels: UnsafeRawPointer, bytesPerRow: Int) {
        let rowBytes = width * 4
        if bytesPerRow == rowBytes {
            UnsafeMutableRawPointer(shot).copyMemory(from: pixels, byteCount: rowBytes * height)
        } else {
            for y in 0..<height { UnsafeMutableRawPointer(shot + y * width).copyMemory(from: pixels + y * bytesPerRow, byteCount: rowBytes) }
        }
    }

    /// A frame of the area: `width` x `height` pixels, 32-bit BGRA (or any 32-bit layout, the same
    /// every time), `bytesPerRow` apart. False when it is the same as the one before.
    @discardableResult
    func add(_ pixels: UnsafeRawPointer, bytesPerRow: Int) -> Bool {
        guard canvas != nil else { return false }
        hashFrame(pixels, bytesPerRow: bytesPerRow)
        let S = Self.strips, h = height
        if started && memcmp(fhash, phash, h * S * 4) == 0 {
            return false
        }
        copyShot(pixels, bytesPerRow: bytesPerRow)
        if !started {
            started = true
            append(0, h)
            rawTop = true; rawBottom = true
        } else if let at = place() {
            lost = false
            if at != pos { moved(to: at) }
        } else {
            lost = true
        }
        swap(&fhash, &phash)
        return true
    }

    /// The page moved: the frame's top is now canvas row `at`.
    private func moved(to at: Int) {
        let h = height
        let f = still(fromBottom: true), hd = still(fromBottom: false)
        if hd > 0 { keepHeader(hd) }
        if f > 0 { keepFooter(f) }
        let fe = footRows, he = headRows
        // the page between them: what it has below the canvas goes under it, above it in front
        let low = at + h - fe, high = at + he
        if (low > bottom && bottom - at < he) || (high < top && top - at > h - fe) {
            lost = true                            // a gap between the canvas and the frame: too far at once
            return
        }
        pos = at
        repair(at, from: he, to: h - fe)
        if low > bottom { append(bottom - at, low - bottom); rawBottom = fe == 0; bottomCut = 0 }
        if high < top { prepend(he, top - high); rawTop = he == 0; topCut = 0 }
        // the frame begins or ends the canvas: refresh the full header / footer slice
        if headRows > 0 && pos + headRows == top { head.update(from: shot, count: headRows * width) }
        if footRows > 0 && pos + height - footRows == bottom { foot.update(from: shot + (height - footRows) * width, count: footRows * width) }
    }

    /// The frame's rows from..<to, placed at `at`, against the canvas rows they show again. Agreeing,
    /// both screen rows (where the canvas row was taken, where it is now) are less in doubt;
    /// disagreeing, both more, and the canvas row is taken again from here if its screen row was
    /// the more doubtful (or as doubtful and nearer an edge): what passed under an overlay is
    /// mended once it shows clear of it.
    private func repair(_ at: Int, from: Int, to: Int) {
        guard let canvas else { return }
        let S = Self.strips
        var y = max(from, top - at)
        let end = min(to, bottom - at)
        while y < end {
            let r = at + y, was = Int(src[origin + r])
            if was != y && was >= 0 && was < height {
                if memcmp(fhash + y * S, hashes(r), S * 4) == 0 {
                    if doubt[y] > 0 { doubt[y] -= 1 }
                    if doubt[was] > 0 { doubt[was] -= 1 }
                } else {
                    doubt[y] = min(doubt[y] + 1, 1000)
                    doubt[was] = min(doubt[was] + 1, 1000)
                    // even: the one further from the edges, where new rows come in and where
                    // fades and floating bars are
                    let edge = { (v: Int) in min(v - from, to - 1 - v) }
                    if doubt[was] > doubt[y] || (doubt[was] == doubt[y] && edge(y) > edge(was)) {
                        px(canvas, r).update(from: shot + y * width, count: width)
                        hashes(r).update(from: fhash + y * S, count: S)
                        src[origin + r] = Int16(y)
                    }
                }
            }
            y += 1
        }
    }

    /// A header `n` rows tall seen in this frame. Its height is the least seen: a few plain rows
    /// under it can stay put by chance (the page moved by whole lines), never the same ones each
    /// time. Seen the first time, it is taken off the canvas top if it is there as the first frame
    /// put it; seen lower later, the rows taken too many are given back (still there, if nothing
    /// has been put in front since).
    ///
    /// Rows that cannot be given back (rows went in front since) stay with the header: they are
    /// the page right above the canvas, and taken away they would be missing from the picture.
    /// So the header's copy is of the rows taken off the canvas the first time; after that only
    /// the rows seen staying (the header itself) are taken again as they look, and all of them when
    /// the frame is the canvas's first (`moved`).
    private func keepHeader(_ n: Int) {
        if headRows == 0 {
            if rawTop && top + n < bottom, let canvas {
                head.update(from: px(canvas, top), count: n * width)
                top += n; topCut = n
            } else {
                head.update(from: shot, count: n * width)
            }
            rawTop = false
            headRows = n
            return
        }
        if n < headRows {
            let k = min(headRows - n, topCut)
            top -= k; topCut -= k
            headRows -= k
        }
        head.update(from: shot, count: min(n, headRows) * width)  // as it looks now
    }

    /// The same at the bottom, for a footer.
    private func keepFooter(_ n: Int) {
        if footRows == 0 {
            if rawBottom && bottom - n > top, let canvas {
                foot.update(from: px(canvas, bottom - n), count: n * width)
                bottom -= n; bottomCut = n
            } else {
                foot.update(from: shot + (height - n) * width, count: n * width)
            }
            rawBottom = false
            footRows = n
            return
        }
        if n < footRows {
            let k = min(footRows - n, bottomCut)
            bottom += k; bottomCut -= k
            footRows -= k
        }
        let m = min(n, footRows)
        (foot + (footRows - m) * width).update(from: shot + (height - m) * width, count: m * width)
    }

    /// The end: below the canvas what the last frame has there, or the footer; above it the header.
    func finish() {
        guard let canvas, started else { return }
        // the last frame goes on from the canvas's end, its footer included: the rest of it
        // (not when the canvas ends lower than the page in it: scrolled back up)
        let rest = bottom - pos
        if !lost && rest >= 0 && rest < height && rest <= height - footRows {
            append(rest, height - rest)
        } else if footRows > 0 && roomBelow + height / 2 >= footRows {
            px(canvas, bottom).update(from: foot, count: footRows * width)
            bottom += footRows
        }
        if headRows > 0 && origin + top >= headRows {
            px(canvas, top - headRows).update(from: head, count: headRows * width)
            top -= headRows
        }
        headRows = 0; footRows = 0
    }

    private final class Mapping { let base: UnsafeMutableRawPointer, length: Int
        init(_ b: UnsafeMutableRawPointer, _ l: Int) { base = b; length = l }
        deinit { munmap(base, length) }
    }

    /// The picture, made on the canvas itself (it is then the picture's; this stitcher is done).
    func makeImage() -> CGImage? {
        guard let canvas, bottom > top else { return nil }
        let page = Int(getpagesize())
        let raw = UnsafeMutableRawPointer(canvas)
        let start = (origin + top) * width * 4, used = (bottom - top) * width * 4
        let lo = start / page * page, hi = min((start + used + page - 1) / page * page, canvasBytes)
        // the rows never written: no cost, but let go
        if lo > 0 { munmap(raw, lo) }
        if hi < canvasBytes { munmap(raw + hi, canvasBytes - hi) }
        self.canvas = nil
        let info = Unmanaged.passRetained(Mapping(raw + lo, hi - lo)).toOpaque()
        guard let provider = CGDataProvider(dataInfo: info, data: raw + start, size: used, releaseData: { info, _, _ in
            if let info { Unmanaged<Mapping>.fromOpaque(info).release() }
        }) else { Unmanaged<Mapping>.fromOpaque(info).release(); return nil }
        return CGImage(width: width, height: bottom - top, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Part of the small copy: the picture, where the frame last placed is in it (nil if lost),
    /// whether the copy goes on above it, below it.
    struct Thumb { let image: CGImage; let mark: CGRect?; let above: Bool, below: Bool }

    /// `maxRows` rows at most of the small copy, around where the page is now (on-demand 2x2 SWAR box sample).
    func thumbImage(maxRows limit: Int) -> Thumb? {
        guard let canvas, thumbWidth > 0, bottom > top, limit > 0 else { return nil }
        let tw = thumbWidth, w = width
        let pt = origin + top, pb = origin + bottom
        func start(_ t: Int) -> Int { t * w / tw }
        var tlo = pt * tw / w
        while start(tlo) < pt { tlo += 1 }
        var thi = pb * tw / w
        while start(thi) > pb { thi -= 1 }
        guard thi > tlo else { return nil }
        let m0 = (origin + pos) * tw / w, m1 = (origin + pos + height) * tw / w
        let shown = min(limit, thi - tlo)
        let from = min(max((m0 + m1) / 2 - shown / 2, tlo), thi - shown)
        let srcY0 = max(pt, start(from))
        let srcY1 = min(pb, max(srcY0 + 1, start(from + shown)))
        let srcH = srcY1 - srcY0
        let dyHalf = max(1, srcH / shown / 2)
        let dxHalf = max(1, w / tw / 2)
        var data = Data(count: shown * tw * 4)
        data.withUnsafeMutableBytes { dstRaw in
            guard let dst = dstRaw.baseAddress?.assumingMemoryBound(to: UInt32.self) else { return }
            let srcBase = canvas + srcY0 * w
            for t in 0..<shown {
                let y0 = t * srcH / shown
                let y1 = min(srcH - 1, y0 + dyHalf)
                let r0 = srcBase + y0 * w, r1 = srcBase + y1 * w
                let dRow = dst + t * tw
                for x in 0..<tw {
                    let x0 = x * w / tw
                    let x1 = min(w - 1, x0 + dxHalf)
                    let p0 = r0[x0], p1 = r0[x1], p2 = r1[x0], p3 = r1[x1]
                    let rb = ((p0 & 0x00FF_00FF) &+ (p1 & 0x00FF_00FF) &+ (p2 & 0x00FF_00FF) &+ (p3 & 0x00FF_00FF)) >> 2
                    let g  = ((p0 & 0x0000_FF00) &+ (p1 & 0x0000_FF00) &+ (p2 & 0x0000_FF00) &+ (p3 & 0x0000_FF00)) >> 2
                    dRow[x] = 0xFF00_0000 | (rb & 0x00FF_00FF) | (g & 0x0000_FF00)
                }
            }
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let img = CGImage(width: tw, height: shown, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: tw * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        var mark: CGRect?
        if !lost {
            let t = max(m0 - from, 0), b = min(m1 - from, shown)
            if b > t { mark = CGRect(x: 0, y: t, width: tw, height: b - t) }
        }
        return Thumb(image: img, mark: mark, above: from > tlo, below: from + shown < thi)
    }
}
