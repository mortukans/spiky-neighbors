import Foundation

/// My Garden (screens 23 to 25): who has moved in, who comes next, decor for Coins, and where everybody stands.
/// The thresholds and prices live in Game/Rules (Neighbor.seedsNeeded, Decor.price). Pure logic, unit tested.
enum GardenCatalog {
    enum Status: Equatable {
        case movedIn
        /// Moves in at this many seeds.
        case locked(seeds: Int)
        /// Sprinkles and Sir Quillam: with the No-Ads Pass, or for one level with a reward ad.
        case pass
    }

    static func status(of neighbor: Neighbor, seeds: Int, hasPass: Bool) -> Status {
        guard let needed = neighbor.seedsNeeded else { return hasPass ? .movedIn : .pass }
        return seeds >= needed ? .movedIn : .locked(seeds: needed)
    }

    /// Progress bar to the next neighbor: seeds of the last arrival, seeds of the next, and 0...1 in between.
    struct NextProgress: Equatable {
        let next: Neighbor?
        let from: Int
        let to: Int
        let seedsLeft: Int
        let fraction: Double
    }

    static func nextProgress(seeds: Int) -> NextProgress {
        let steps = Neighbor.allCases.compactMap { $0.seedsNeeded }
        guard let next = Neighbor.next(seeds: seeds), let to = next.seedsNeeded else {
            return NextProgress(next: nil, from: steps.max() ?? 0, to: steps.max() ?? 0, seedsLeft: 0, fraction: 1)
        }
        let from = steps.filter { $0 <= seeds }.max() ?? 0
        let span = max(1, to - from)
        let fraction = min(1, max(0, Double(seeds - from) / Double(span)))
        return NextProgress(next: next, from: from, to: to, seedsLeft: max(0, to - seeds), fraction: fraction)
    }

    /// Neighbors who move in when the seeds go from `old` to `new` (a win). Pass neighbors never move in by seeds.
    static func arrivals(from old: Int, to new: Int) -> [Neighbor] {
        return Neighbor.allCases.filter { neighbor in
            guard let needed = neighbor.seedsNeeded else { return false }
            return needed > old && needed <= new
        }
    }

    // MARK: Decor

    enum DecorCheck: Equatable {
        case canBuy
        case owned
        case needsCoins(Int)
    }

    static func check(_ decor: Decor, owned: [Decor], coins: Int) -> DecorCheck {
        if owned.contains(decor) { return .owned }
        return coins >= decor.price ? .canBuy : .needsCoins(decor.price - coins)
    }

    // MARK: Places on the lawn

    /// Where a neighbor stands, as a fraction of the garden picture: x and y of the feet (ui.js SPOTS, in percent).
    /// The n-th neighbor who moved in takes the n-th spot.
    static let spots: [(x: Double, y: Double)] = spotPercents.map { (x: $0.0 / 100, y: $0.1 / 100) }

    private static let spotPercents: [(Double, Double)] = [
        (50, 52), (26, 46), (76, 45.5), (36, 60), (67, 59.5), (13, 54), (88, 54), (52, 41), (36, 38.5),
        (65, 37.5), (14, 40), (87, 39), (21, 63), (82, 63.5), (51, 64.5), (22, 34), (78, 33)
    ]

    /// ui.js DSPOT.
    static func spot(of decor: Decor) -> (x: Double, y: Double) {
        switch decor {
        case .gnome: return (0.08, 0.47)
        case .lantern: return (0.93, 0.47)
        case .birdbath: return (0.44, 0.475)
        case .bench: return (0.70, 0.315)
        case .beehive: return (0.09, 0.33)
        case .windmill: return (0.91, 0.325)
        case .swing: return (0.31, 0.315)
        case .mushhouse: return (0.53, 0.34)
        }
    }

    /// Size factor by depth: things further back (smaller y) are drawn smaller (ui.js `--s`).
    static func neighborScale(y: Double) -> Double {
        return 0.60 + (y * 100 - 33) / 72
    }

    static func decorScale(y: Double) -> Double {
        return 0.72 + (y * 100 - 31) / 60
    }
}

/// The meta screens' own save data, stored under its own key next to SpikyProgress.
struct MetaProgress: Codable, Equatable {
    static let key = "spiky.meta"

    var quick = QuickOptions()
    /// Neighbors whose card the player has opened, so new arrivals can wear a "New" tag.
    var met: [Neighbor] = [.bramble, .granny]

    init() {}

    private enum Keys: String, CodingKey {
        case quick, met
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        quick = (try? box.decodeIfPresent(QuickOptions.self, forKey: .quick)) ?? QuickOptions()
        met = (try? box.decodeIfPresent([Neighbor].self, forKey: .met)) ?? [.bramble, .granny]
    }
}
