import Combine
import Foundation

enum GameMode: String {
    case journey, daily, endless
}

/// The contract between a game board and the shell around it.
/// The board reads `mode`, `level` and `seed`, calls the three report methods, and continues when `revives` goes up.
@MainActor
final class PlaySession: ObservableObject {
    enum Report: Equatable {
        case won(stars: Int, score: Int)
        /// Journey and daily: failed. Endless: game over.
        case failed(score: Int)
    }

    let mode: GameMode
    let level: Int
    /// For daily and endless boards: feed it to SeededRandom.
    let seed: UInt32
    let startedAt = Date()

    @Published private(set) var report: Report?
    /// Goes up by one after each revive. The board then gives back a heart, frees a pad, and so on.
    @Published private(set) var revives = 0

    var onMove: (() -> Void)?

    /// - Parameter revives: the ones already used on a board that is resumed, so "once per board" stays true.
    init(mode: GameMode, level: Int, seed: UInt32, revives: Int = 0) {
        self.revives = revives
        self.mode = mode
        self.level = level
        self.seed = seed
    }

    /// The board is won or lost. From this moment nothing may open over it but the result.
    var isOver: Bool { return report != nil }

    /// Call on every accepted move.
    func reportMove() {
        onMove?()
    }

    func reportWin(stars: Int, score: Int = 0) {
        guard report == nil else { return }
        report = .won(stars: stars, score: score)
    }

    func reportFail(score: Int = 0) {
        guard report == nil else { return }
        report = .failed(score: score)
    }

    func revive() {
        guard case .some(.failed) = report else { return }
        report = nil
        revives += 1
    }

    var secondsPlayed: Int {
        return max(0, Int(Date().timeIntervalSince(startedAt)))
    }

    /// The journey level for the ad rules. Daily and endless go by overall progress instead.
    var journeyLevel: Int? {
        return mode == .journey ? level : nil
    }
}
