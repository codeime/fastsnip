import AppKit
import ApplicationServices
import os

/// The parts of a window under the mouse (buttons, fields, lists, panes…) through the
/// Accessibility API, smallest first, so a capture can snap to one of them. Needs the
/// Accessibility permission; without it only whole windows are found.
final class ElementFinder {
    static let shared = ElementFinder()
    private let queue = DispatchQueue(label: "fastsnip.elements", qos: .userInteractive)
    private var latest = 0
    private var cache: [pid_t: AXUIElement] = [:]
    private let newest = OSAllocatedUnfairLock(initialState: 0)
    private static let attrs: CFArray = [
        kAXPositionAttribute as CFString,
        kAXSizeAttribute as CFString,
        kAXRoleAttribute as CFString,
        kAXParentAttribute as CFString,
    ] as CFArray

    func find(at p: CGPoint, pid: pid_t, done: @escaping ([CGRect]) -> Void) {
        guard AXIsProcessTrusted() else { return }
        latest += 1
        let id = latest
        newest.withLock { $0 = id }
        queue.async { [self] in
            // a slow app (up to 80 ms a lookup) must not build a queue behind the mouse:
            // a lookup that is no longer the newest is skipped
            guard id == newest.withLock({ $0 }) else { return }
            let rects = lookup(p, pid)
            DispatchQueue.main.async { [self] in if id == latest { done(rects) } }
        }
    }

    private func app(_ pid: pid_t) -> AXUIElement {
        if cache.count > 32 {
            cache = cache.filter { kill($0.key, 0) == 0 || errno != ESRCH }
        }
        if let a = cache[pid] { return a }
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 0.08)   // a busy app must not stall the capture
        cache[pid] = a
        return a
    }

    private func lookup(_ p: CGPoint, _ pid: pid_t) -> [CGRect] {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app(pid), Float(p.x), Float(p.y), &hit) == .success, var el = hit else { return [] }
        var out: [CGRect] = []
        for _ in 0..<16 {
            var vals: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(el, Self.attrs, [], &vals) == .success,
                  let list = vals as? [AnyObject], list.count == 4 else { break }
            if let role = list[2] as? String, role == kAXApplicationRole as String { break }
            if CFGetTypeID(list[0]) == AXValueGetTypeID(), CFGetTypeID(list[1]) == AXValueGetTypeID() {
                var o = CGPoint.zero, s = CGSize.zero
                AXValueGetValue(list[0] as! AXValue, .cgPoint, &o)
                AXValueGetValue(list[1] as! AXValue, .cgSize, &s)
                let r = CGRect(origin: o, size: s)
                if r.width >= 4, r.height >= 4, r.contains(p),
                   !out.contains(where: { abs($0.minX - r.minX) < 1 && abs($0.minY - r.minY) < 1
                                        && abs($0.width - r.width) < 1 && abs($0.height - r.height) < 1 }) {
                    out.append(r)
                }
            }
            if (list[2] as? String) == kAXWindowRole as String { break }
            guard CFGetTypeID(list[3]) == AXUIElementGetTypeID() else { break }
            el = list[3] as! AXUIElement
        }
        return out
    }
}
