import Testing
import Foundation
@testable import SnipLite

/// Completion handlers as ScreenCaptureKit calls them, the odd ways included.
@Test func aHandlerWithNothingIsAFailure() async {
    await #expect(throws: SCK.Empty.self) { try await SCK.bridge { (done: @escaping @Sendable (Int?, Error?) -> Void) in done(nil, nil) } }
}

@Test func aHandlerWithAnErrorThrowsIt() async {
    struct E: Error {}
    await #expect(throws: E.self) { try await SCK.bridge { (done: @escaping @Sendable (Int?, Error?) -> Void) in done(nil, E()) } }
}

@Test func aHandlerCalledTwiceAnswersOnce() async throws {
    let v = try await SCK.bridge { (done: @escaping @Sendable (Int?, Error?) -> Void) in
        DispatchQueue.global().async { done(7, nil); done(nil, nil); done(8, nil) }
    }
    #expect(v == 7)
    try await Task.sleep(nanoseconds: 50_000_000)
}

/// A handler that is never called would keep a capture open for good, and every later one out.
@Test func aHandlerNeverCalledIsAFailure() async throws {
    await #expect(throws: SCK.TimedOut.self) {
        try await SCK.bridge(timeout: 0.05) { (_: @escaping @Sendable (Int?, Error?) -> Void) in }
    }
    // one that comes after that is let go
    await #expect(throws: SCK.TimedOut.self) {
        try await SCK.bridge(timeout: 0.05) { (done: @escaping @Sendable (Int?, Error?) -> Void) in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { done(1, nil) }
        }
    }
    try await Task.sleep(nanoseconds: 200_000_000)
}
