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
    /// The board that was open when the app closed, so the player can go on where they stopped.
    var openBoard: SavedBoard?

    init() {}

    private enum Keys: String, CodingKey {
        case seeds, sniffs, decor, favourite, tryOut, seenIntros, autoPebbles, lessMotion, strongLines, bestStreak, openBoard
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
        openBoard = try? box.decodeIfPresent(SavedBoard.self, forKey: .openBoard)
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
        try box.encodeIfPresent(openBoard, forKey: .openBoard)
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
