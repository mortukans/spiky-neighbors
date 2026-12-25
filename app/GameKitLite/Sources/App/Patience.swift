import UIKit

/// Waits for an answer of iOS or an SDK, but not for ever. Some windows never call back, and the button that waits for
/// them would keep its whole panel locked (B-021).
@MainActor
enum Patience {
    /// The answer of `work`, or nil once the app was in front for `seconds` in a row while nothing was open. A system
    /// window (tracking question, App Store) makes the app inactive, so the player may take any time to answer it.
    /// - Parameter isOpen: true while a window of the SDK covers the game.
    static func answer<Answer>(
        within seconds: Double,
        isOpen: @escaping @MainActor () -> Bool = { false },
        of work: @escaping @MainActor () async -> Answer
    ) async -> Answer? {
        return await withCheckedContinuation { (continuation: CheckedContinuation<Answer?, Never>) in
            let once = Once(continuation)
            Task { @MainActor in once.give(await work()) }
            Task { @MainActor in
                var quiet = 0.0
                while !once.isGiven {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    quiet = UIApplication.shared.applicationState == .active && !isOpen() ? quiet + 0.25 : 0
                    if quiet >= seconds { once.give(nil) }
                }
            }
        }
    }

    /// Never returns: what the tests use for a window that does not call back.
    static func silence() async {
        await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
    }

    @MainActor
    private final class Once<Answer> {
        private var continuation: CheckedContinuation<Answer?, Never>?

        init(_ continuation: CheckedContinuation<Answer?, Never>) {
            self.continuation = continuation
        }

        var isGiven: Bool { return continuation == nil }

        func give(_ answer: Answer?) {
            continuation?.resume(returning: answer)
            continuation = nil
        }
    }
}
