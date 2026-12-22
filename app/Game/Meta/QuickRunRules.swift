import Foundation

/// The rules of a Quick Game run (GAME-DESIGN.md section 8). Pure logic, unit tested in SpikyRulesTests.
/// The `QuickRun` route payload uses these through `QuickRun+Rules.swift` in Game/Screens.
enum QuickRunRules {
    static let sizes = Array(5...10)
    /// Two per row exists only on 9 x 9 and 10 x 10.
    static let twoPerRowSizes = 9...10
    static let maxHearts = 3
    /// Key in SaveData.bestScores for the best run (gardens finished).
    static let bestScoreKey = "quick"

    static func allowsTwoPerRow(size: Int) -> Bool {
        return twoPerRowSizes.contains(size)
    }

    /// Hearts at the start of the next garden: the hearts left now, plus one after every third garden, never above 3.
    static func heartsForNextGarden(finished garden: Int, heartsLeft: Int, rules: SpikyRules) -> Int {
        return min(maxHearts, max(0, SpikyRewards.quickHearts(after: garden, hearts: heartsLeft, rules: rules)))
    }

    /// One "Keep going" per run (remote config `ads.endlessContinuesPerRun`, 1 by default).
    static func canKeepGoing(used: Int, limit: Int) -> Bool {
        return used < max(0, limit)
    }

    /// The seed of garden `garden` (1 = first) of a run that started with `seed`. Same rule as QuickRun.gardenSeed.
    static func gardenSeed(runSeed: UInt32, garden: Int) -> UInt32 {
        return runSeed &+ UInt32(clamping: max(0, garden - 1))
    }

    /// Coins paid for the gardens 1...gardens of one run.
    static func runCoins(gardens: Int, rules: SpikyRules) -> Int {
        guard gardens > 0 else { return 0 }
        return (1...gardens).reduce(0) { $0 + SpikyRewards.quickCoins(garden: $1, rules: rules) }
    }

    /// A seed for a new run. Never 0, so `seed &+ garden` never wraps into the same garden twice in a normal run.
    static func newRunSeed() -> UInt32 {
        return UInt32.random(in: 1...(UInt32.max - 10_000))
    }
}

/// What the Quick Game screen remembers between runs.
struct QuickOptions: Codable, Equatable {
    var size: Int = 7
    var difficulty: BoardPlan.Difficulty = .medium
    var twoPerRow: Bool = false

    init(size: Int = 7, difficulty: BoardPlan.Difficulty = .medium, twoPerRow: Bool = false) {
        self.size = size
        self.difficulty = difficulty
        self.twoPerRow = twoPerRow
    }

    /// Size inside 5...10; two per row only where it exists.
    var normalized: QuickOptions {
        var copy = self
        copy.size = min(QuickRunRules.sizes.last ?? 10, max(QuickRunRules.sizes.first ?? 5, size))
        if !QuickRunRules.allowsTwoPerRow(size: copy.size) { copy.twoPerRow = false }
        return copy
    }

    var spec: BoardSpec {
        let clean = normalized
        return BoardPlan.quick(size: clean.size, difficulty: clean.difficulty, twoPerRow: clean.twoPerRow)
    }

    private enum Keys: String, CodingKey {
        case size, difficulty, twoPerRow
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        size = try box.decodeIfPresent(Int.self, forKey: .size) ?? 7
        difficulty = (try? box.decodeIfPresent(BoardPlan.Difficulty.self, forKey: .difficulty)) ?? .medium
        twoPerRow = try box.decodeIfPresent(Bool.self, forKey: .twoPerRow) ?? false
    }
}
