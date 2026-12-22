import os
import ScreenCaptureKit

/// ScreenCaptureKit's calls, through their completion handlers. Their `async` forms, made by Swift
/// from those handlers, stop the app when a handler brings neither a result nor an error, as
/// macOS does now and then (seen while the Mac woke briefly in its sleep). Here that is a failure
/// like any other, and so is a handler that is not called at all for `timeout` seconds. That is
/// long, since macOS may be asking the user about Screen Recording meanwhile; a capture that
/// waits does not keep out a new one (`CaptureSession.isStuck`). A handler called a second time,
/// or too late, is let go.
enum SCK {
    struct Empty: Error {}
    struct TimedOut: Error {}

    /// The display list.
    static func shareableContent() async throws -> SCShareableContent {
        try await bridge { SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true, completionHandler: $0) }
    }

    /// An area of the screen, in global display coordinates (macOS 15.2 and later); nil if it failed.
    @available(macOS 15.2, *)
    static func image(in rect: CGRect) async -> CGImage? {
        do {
            let img = try await bridge({ SCScreenshotManager.captureImage(in: rect, completionHandler: $0) })
            // the hold macOS would keep for good, let go; only for an image that comes as the measured one did
            let kc = keptCount.withLock { $0 }
            if kc > 0, CFGetRetainCount(img) == kc { Unmanaged.passUnretained(img).release() }
            return img
        } catch {
            Log.write("SCK area capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// The area capture keeps a hold on every image it hands out that it never lets go (macOS 27
    /// does): the image, and the screen-sized IOSurface under it, then stay for as long as the app
    /// runs, held by the system outside the app's own memory (some 10 MB a capture on a Retina
    /// display). When `measureAreaCapture` finds it does, this is the reference count such an image
    /// has as it comes (0: it does not, or not known yet), and `image(in:)` lets that hold go.
    private static let keptCount = OSAllocatedUnfairLock(initialState: 0)

    /// Captures a small area and finds out whether macOS keeps a hold on it: once any hold of its
    /// own is over, the image has one reference more than an image made here and brought through
    /// the same steps. Measured twice, a second apart, so a hold that is only slow to end is not
    /// taken for one kept. Also the warm-up capture.
    @available(macOS 15.2, *)
    static func measureAreaCapture() async {
        guard let img = try? await bridge({ SCScreenshotManager.captureImage(in: CGRect(x: 0, y: 0, width: 16, height: 16),
                                                                            completionHandler: $0) }) else { return }
        let asItCame = CFGetRetainCount(img)
        guard let own = try? await bridge({ $0(ownImage(), nil) }) else { return }
        try? await Task.sleep(nanoseconds: 300_000_000)
        let first = CFGetRetainCount(img)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        let second = CFGetRetainCount(img), mine = CFGetRetainCount(own)
        let kept = first == second && second == mine + 1
        if kept { Unmanaged.passUnretained(img).release() }
        keptCount.withLock { $0 = kept ? asItCame : 0 }
        Log.write("Area capture keeps its images: \(kept) (\(second) against \(mine), \(asItCame) as it came)")
    }
    private static func ownImage() -> CGImage? {
        CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }

    /// One display, as a filter and a configuration say; nil if it failed.
    static func image(_ filter: SCContentFilter, _ cfg: SCStreamConfiguration) async -> CGImage? {
        do {
            return try await bridge { SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg, completionHandler: $0) }
        } catch {
            Log.write("SCK capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Turns a call that answers once, with a value or an error, into a value or a thrown error.
    static func bridge<T>(timeout: TimeInterval = 60, _ call: (@escaping @Sendable (T?, Error?) -> Void) -> Void) async throws -> T {
        let once = Once()
        let box: UncheckedBox<T> = try await withCheckedThrowingContinuation { c in
            let late = DispatchWorkItem { if once.first() { c.resume(throwing: TimedOut()) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: late)
            call { value, error in
                guard once.first() else { return }
                late.cancel()
                if let value { c.resume(returning: UncheckedBox(value)) } else { c.resume(throwing: error ?? Empty()) }
            }
        }
        return box.value
    }
    /// True the first time only, from any thread.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func first() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }
    struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
}
