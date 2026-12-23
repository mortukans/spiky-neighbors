import Foundation

/// Every place the app can show, one case per screen of 02_DESIGN/SCREENS.md and 06_SCREENS.
///
/// Screens replace each other on a stack (`AppModel.go`, `back`, `goHome`). Overlays (`isOverlay`) are drawn over the
/// screen that is open, which keeps running behind them: the board stays visible under Pause, Win and Fail.
/// Payloads are small value types, so a case keeps its signature when a screen needs more facts later:
/// add a field with a default value to the struct instead of a new associated value.
enum AppRoute: Hashable {
    // MARK: Screens

    /// 01. Logo and loading bar, then onboarding or home.
    case splash
    /// 02 to 04. The three played teaching steps.
    case onboarding
    /// 05.
    case home
    /// 06. Stepping stones of one chapter, 1 to 6.
    case gardenPath(chapter: Int)
    /// 07 to 12. Any board: journey level, Daily Garden or a Quick Game garden.
    case play(PlayTarget)
    /// 20. Calendar and streak.
    case daily
    /// 21. Size, difficulty, two per row.
    case quickGame
    /// 22. End of a Quick Game run.
    case runOver(RunSummary)
    /// 23 and 24.
    case myGarden(GardenTab)
    /// 25.
    case neighborCard(Neighbor)
    /// 26.
    case shop
    /// 27. `from` is the analytics place, for example "home" or "shop".
    case noAdsPass(from: String)
    /// 28.
    case settings

    // MARK: Overlays

    /// 13. The hint card. The board view draws the live card itself; this case is for opening it from outside.
    case hint
    /// 14. The card before the first level with a new twist.
    case twist(TwistIntro)
    /// 15.
    case pause
    /// 16.
    case win(WinResult)
    /// 17.
    case fail
    /// 18. Out of hints or out of sniffs.
    case outOfHints(Helper)
    /// 19.
    case howToPlay
    /// 29.
    case dailyGift

    /// Overlays are drawn over the open screen instead of replacing it.
    var isOverlay: Bool {
        switch self {
        case .hint, .twist, .pause, .win, .fail, .outOfHints, .howToPlay, .dailyGift:
            return true
        case .splash, .onboarding, .home, .gardenPath, .play, .daily, .quickGame, .runOver, .myGarden,
             .neighborCard, .shop, .noAdsPass, .settings:
            return false
        }
    }
}

/// Which board the play screen opens.
enum PlayTarget: Hashable {
    case journey(level: Int)
    /// `seed` is yyyymmdd (DayClock.seed), the same board on every phone.
    case daily(seed: UInt32)
    case quick(QuickRun)

    /// The level number the ad rules and analytics use. 0 for daily and Quick Game boards.
    var level: Int {
        if case .journey(let level) = self { return level }
        return 0
    }
}

/// One Quick Game run. Hearts carry over from garden to garden (GAME-DESIGN.md, Quick Game).
struct QuickRun: Hashable, Codable {
    var size: Int = 7
    var difficulty: BoardPlan.Difficulty = .medium
    var twoPerRow: Bool = false
    /// 1 for the first garden of the run.
    var garden: Int = 1
    var hearts: Int = 3
    /// Seed of the first garden. Garden g uses seed + g - 1.
    var seed: UInt32 = 1
    var keepGoingUsed: Int = 0

    var spec: BoardSpec {
        return BoardPlan.quick(size: size, difficulty: difficulty, twoPerRow: twoPerRow)
    }

    var gardenSeed: UInt32 {
        return seed &+ UInt32(clamping: max(0, garden - 1))
    }
}

/// What the run-over screen shows.
struct RunSummary: Hashable {
    var gardens: Int = 0
    var coins: Int = 0
    var isBest: Bool = false
}

enum GardenTab: String, Hashable, CaseIterable {
    case neighbors, decor
}

/// Out of hints (18) or out of sniffs.
enum Helper: String, Hashable {
    case hint, sniff
}

/// The twist card's subject: "confine", "sleeper", "pond", "fog", "hose" or "twins" (LevelRecord.intro).
struct TwistIntro: Hashable {
    var key: String
    var level: Int
}

/// What the win panel shows. Filled by AppModel.recordWin.
struct WinResult: Hashable {
    var target: PlayTarget
    var stars: Int
    var coins: Int = 0
    var seeds: Int = 0
    /// Hearts left at the end; Quick Game carries them to the next garden.
    var heartsLeft: Int = 3
    /// Ad seen just before the panel (for the rating rule).
    var sawAd: Bool = false
    /// The hedgehogs that stood on the board just won, filled by PlayScreen.
    var cast: [Neighbor] = []
    /// False when a journey level was finished before (a replay) or the daily garden was already done today.
    var isFirstWin: Bool = true
}
