import Foundation

/// What this game saves on top of GameKitLite's SaveData. Stored under one key in `SaveStore.blobs`.
struct SpikyProgress: Codable, Equatable {
    static let key = "spiky"

    var seeds: Int = 0
    var sniffs: Int = 2
    var decor: [Decor] = []
    var favourite: Neighbor = .bramble
    var tryOut: Neighbor?
    var seenIntros: [String] = []
    var autoPebbles: Bool = true
    var lessMotion: Bool = false
    var strongLines: Bool = false
    var bestStreak: Int = 0
    /// Half-finished boards, the last one played at the end (R01 B-011). One Quick Game run, one Daily Garden,
    /// and the last few journey levels.
    var boards: [SavedBoard] = []
    /// A Quick Game run that was left between two gardens (R01 B-005): the garden that comes next.
    var nextRun: QuickRun?
    /// Best run before the run that is going on now, so "New best run!" is still right at its end.
    var quickBestBefore: Int = 0

    static let maxJourneyBoards = 5

    /// The board that was open last. Setting nil forgets all of them.
    var openBoard: SavedBoard? {
        get { return boards.last }
        set {
            if let board = newValue {
                keep(board)
            } else {
                boards = []
                nextRun = nil
            }
        }
    }

    mutating func keep(_ board: SavedBoard) {
        boards.removeAll { old in
            guard old.kind == board.kind else { return false }
            return board.kind != .journey || old.number == board.number
        }
        boards.append(board)
        while boards.filter({ $0.kind == .journey }).count > SpikyProgress.maxJourneyBoards,
              let oldest = boards.firstIndex(where: { $0.kind == .journey }) {
            boards.remove(at: oldest)
        }
        if board.kind == .quick { nextRun = nil }
    }

    init() {}

    private enum Keys: String, CodingKey {
        case seeds, sniffs, decor, favourite, tryOut, seenIntros, autoPebbles, lessMotion, strongLines, bestStreak, openBoard
        case boards, nextRun, quickBestBefore
    }

    /// Missing keys get their default, so old saves keep working when a field is added. Add new fields here too.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        let start = SpikyProgress()
        seeds = try box.decodeIfPresent(Int.self, forKey: .seeds) ?? start.seeds
        sniffs = try box.decodeIfPresent(Int.self, forKey: .sniffs) ?? start.sniffs
        decor = try box.decodeIfPresent([Decor].self, forKey: .decor) ?? start.decor
        favourite = try box.decodeIfPresent(Neighbor.self, forKey: .favourite) ?? start.favourite
        tryOut = try box.decodeIfPresent(Neighbor.self, forKey: .tryOut)
        seenIntros = try box.decodeIfPresent([String].self, forKey: .seenIntros) ?? start.seenIntros
        autoPebbles = try box.decodeIfPresent(Bool.self, forKey: .autoPebbles) ?? start.autoPebbles
        lessMotion = try box.decodeIfPresent(Bool.self, forKey: .lessMotion) ?? start.lessMotion
        strongLines = try box.decodeIfPresent(Bool.self, forKey: .strongLines) ?? start.strongLines
        bestStreak = try box.decodeIfPresent(Int.self, forKey: .bestStreak) ?? start.bestStreak
        boards = (try? box.decodeIfPresent([SavedBoard].self, forKey: .boards)) ?? []
        // Saves of version 0.1 had one board for everything.
        if boards.isEmpty, let old = try? box.decodeIfPresent(SavedBoard.self, forKey: .openBoard) { boards = [old] }
        nextRun = try? box.decodeIfPresent(QuickRun.self, forKey: .nextRun)
        quickBestBefore = try box.decodeIfPresent(Int.self, forKey: .quickBestBefore) ?? start.quickBestBefore
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Keys.self)
        try box.encode(seeds, forKey: .seeds)
        try box.encode(sniffs, forKey: .sniffs)
        try box.encode(decor, forKey: .decor)
        try box.encode(favourite, forKey: .favourite)
        try box.encodeIfPresent(tryOut, forKey: .tryOut)
        try box.encode(seenIntros, forKey: .seenIntros)
        try box.encode(autoPebbles, forKey: .autoPebbles)
        try box.encode(lessMotion, forKey: .lessMotion)
        try box.encode(strongLines, forKey: .strongLines)
        try box.encode(bestStreak, forKey: .bestStreak)
        try box.encode(boards, forKey: .boards)
        try box.encodeIfPresent(nextRun, forKey: .nextRun)
        try box.encode(quickBestBefore, forKey: .quickBestBefore)
    }
}

struct SavedBoard: Codable, Equatable {
    enum Kind: String, Codable {
        case journey, daily, quick
    }

    var kind: Kind
    /// Level number for the journey, the seed for the other two.
    var number: Int
    /// Quick Game only.
    var garden: Int = 1
    var board: PackedLevel
    var cells: [CellValue]
    var hearts: Int
    var mistakes: Int
    var revives: Int
    /// Quick Game only: the run's difficulty, so a resumed run goes on with the same gardens. Nil in older saves.
    var difficulty: BoardPlan.Difficulty?
    /// Quick Game only: "Keep going" already used in earlier gardens of the run (R01 B-013). Nil in older saves.
    var keepGoingUsed: Int?
    /// For the statistics (B-044). Nil in older saves.
    var hintsUsed: Int?
    var sniffsUsed: Int?
    /// A paid hint was open. It opens again for free (R01 B-012). Nil in older saves.
    var hasOpenHint: Bool?

    init(kind: Kind, number: Int, garden: Int = 1, level: SpikyLevel, state: BoardState) {
        self.kind = kind
        self.number = number
        self.garden = garden
        board = PackedLevel(level)
        cells = state.cells
        hearts = state.hearts
        mistakes = state.mistakes
        revives = state.revives
    }

    var state: BoardState {
        return BoardState(cells: cells, hearts: hearts, maxHearts: 3, mistakes: mistakes, status: .playing, revives: revives)
    }
}
