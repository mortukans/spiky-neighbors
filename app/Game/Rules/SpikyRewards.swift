import Foundation

/// The numbers of GAME-DESIGN.md, section 9. Put the same values under "spiky" in remote_config.json,
/// and add `var spiky = SpikyRules()` to RemoteConfigValues in GameKitLite, so they can be changed without an update.
struct SpikyRules: Codable, Equatable {
    var winCoins: Int = 10
    var coinsPerStar: Int = 5
    var hardLevelFactor: Int = 2
    var dailyCoins: Int = 60
    var quickBaseCoins: Int = 8
    var quickCoinsPerGarden: Int = 2
    var quickHeartBackEvery: Int = 3
    var giftCoins: Int = 30
    var giftHints: Int = 1
    var rewardedCoins: Int = 40
    var reviveCoins: Int = 120
    var threeHintsCoins: Int = 150
    var threeSniffsCoins: Int = 240
    var shopFiveHintsCoins: Int = 250
    var shopThreeSniffsCoins: Int = 280
    var startHints: Int = 3
    var startSniffs: Int = 2
}

enum SpikyRewards {
    /// Coins for a finished journey level. `oldStars` is 0 when the level was never finished.
    static func journeyCoins(stars: Int, isHard: Bool, oldStars: Int, rules: SpikyRules) -> Int {
        let full = (rules.winCoins + rules.coinsPerStar * stars) * (isHard ? rules.hardLevelFactor : 1)
        if oldStars >= stars { return Int((Double(full) / 3).rounded()) }
        return full
    }

    static func quickCoins(garden: Int, rules: SpikyRules) -> Int {
        return rules.quickBaseCoins + garden * rules.quickCoinsPerGarden
    }

    /// Hearts at the start of the next Quick Game garden: every third garden gives one back, never more than 3.
    static func quickHearts(after garden: Int, hearts: Int, rules: SpikyRules) -> Int {
        let bonus = garden % max(1, rules.quickHeartBackEvery) == 0 ? 1 : 0
        return min(3, hearts + bonus)
    }

    /// Seeds are progress, never spent.
    static func seeds(level: SpikyLevel, stars: Int) -> Int {
        return level.n * level.k + stars
    }
}

/// The 17 hedgehogs in the order they move in.
enum Neighbor: String, CaseIterable, Codable {
    case bramble, granny, fern, drizzle, buzz, snooze, woolly, crumb, pip, pebble, clue, skipper, flurry, luna, cosmo
    case cupcake, quillam

    /// Seeds needed. Nil = comes with the No-Ads Pass.
    var seedsNeeded: Int? {
        switch self {
        case .bramble, .granny: return 0
        case .fern: return 24
        case .drizzle: return 70
        case .buzz: return 140
        case .snooze: return 220
        case .woolly: return 330
        case .crumb: return 470
        case .pip: return 640
        case .pebble: return 840
        case .clue: return 1_080
        case .skipper: return 1_360
        case .flurry: return 1_680
        case .luna: return 2_040
        case .cosmo: return 2_450
        case .cupcake, .quillam: return nil
        }
    }

    enum Face: String {
        case idle, happy, ouch
    }

    func assetName(_ face: Face) -> String { return "hog_\(rawValue)_\(face.rawValue)" }
    var nameKey: String { return "hog.\(rawValue)" }
    var lineKey: String { return "hog.\(rawValue).d" }

    static func movedIn(seeds: Int, hasPass: Bool) -> [Neighbor] {
        return allCases.filter { neighbor in
            guard let needed = neighbor.seedsNeeded else { return hasPass }
            return seeds >= needed
        }
    }

    static func next(seeds: Int) -> Neighbor? {
        return allCases.first { ($0.seedsNeeded ?? 0) > seeds }
    }

    /// Who lives on this board. Snooze is kept for the sleeper twist. Same order as `castFor` in ui.js.
    static func cast(seeds: Int, hasPass: Bool, tryOut: Neighbor?, boardSeed: UInt32) -> [Neighbor] {
        var people = movedIn(seeds: seeds, hasPass: hasPass)
        if people.count < 4 {
            for extra in [Neighbor.fern, .drizzle] where !people.contains(extra) { people.append(extra) }
        }
        if let guest = tryOut {
            return [guest] + Array(people.prefix(2)) + [guest]
        }
        people.removeAll { $0 == .snooze }
        var random = SeededRandom(seed: boardSeed)
        random.shuffle(&people)
        return people
    }
}

/// Garden decor for Coins.
enum Decor: String, CaseIterable, Codable {
    case gnome, lantern, birdbath, bench, beehive, windmill, swing, mushhouse

    var price: Int {
        switch self {
        case .gnome: return 150
        case .lantern: return 220
        case .birdbath: return 300
        case .bench: return 400
        case .beehive: return 520
        case .windmill: return 680
        case .swing: return 850
        case .mushhouse: return 1_100
        }
    }

    var assetName: String { return "decor_\(rawValue)" }
    var nameKey: String { return "decor.\(rawValue)" }
}
