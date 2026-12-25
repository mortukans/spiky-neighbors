import Combine
import Foundation

enum HintSource: String {
    case passFree = "pass_free"
    case inventory
    case coins
}

/// Coins, boosters, gifts, hints and the daily puzzle streak. All amounts come from RemoteConfig.
@MainActor
final class Economy: ObservableObject {
    static let hintKey = "hint"

    /// Coins of the pass gift that the player has not been shown yet. Home shows "+50" and calls `passGiftShown()`.
    @Published private(set) var unseenPassGift = 0

    private let save: SaveStore
    private let config: RemoteConfig
    private let analytics: AnalyticsLogging
    private var saveWatcher: AnyCancellable?

    init(save: SaveStore, config: RemoteConfig, analytics: AnalyticsLogging) {
        self.save = save
        self.config = config
        self.analytics = analytics
        saveWatcher = save.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if !save.data.startCoinsGiven {
            let start = config.values.economy.startCoins
            save.update { data in
                data.startCoinsGiven = true
                data.coins += start
            }
        }
    }

    private var rules: EconomyRules { return config.values.economy }

    // MARK: Coins

    var coins: Int { return save.data.coins }

    func addCoins(_ amount: Int, source: String) {
        guard amount > 0 else { return }
        save.update { $0.coins += amount }
        analytics.log(.coinsEarned(amount: amount, source: source))
    }

    func canAfford(_ amount: Int) -> Bool {
        return save.data.coins >= amount
    }

    /// Returns false and changes nothing if there are not enough coins.
    @discardableResult
    func spendCoins(_ amount: Int, item: String) -> Bool {
        guard amount >= 0, save.data.coins >= amount else { return false }
        save.update { $0.coins -= amount }
        analytics.log(.coinsSpent(amount: amount, item: item))
        return true
    }

    /// Coins for a win. The first win pays in full; a replay pays only for stars that are new.
    func coinsForWin(level: Int, stars: Int) -> Int {
        let oldStars = save.data.stars[level]
        let newStars = max(0, stars - (oldStars ?? 0))
        let base = oldStars == nil ? rules.winCoins : 0
        return base + newStars * rules.coinsPerStar
    }

    /// Saves the win and returns the coins earned, so the result screen can offer to double them.
    @discardableResult
    func recordJourneyWin(level: Int, stars: Int) -> Int {
        let earned = coinsForWin(level: level, stars: stars)
        save.update { data in
            data.stars[level] = max(stars, data.stars[level] ?? 0)
            data.highestLevelFinished = max(level, data.highestLevelFinished)
        }
        addCoins(earned, source: "level_win")
        return earned
    }

    /// Returns true for a new best score.
    @discardableResult
    func recordEndlessRun(mode: String, score: Int) -> Bool {
        let isBest = score > (save.data.bestScores[mode] ?? 0)
        save.update { data in
            data.endlessRunsFinished += 1
            if isBest { data.bestScores[mode] = score }
        }
        analytics.log(.endlessFinished(score: score))
        return isBest
    }

    /// Keeps the best score of a run that is still going on, so leaving or closing the app never loses it (R01 B-005).
    func keepBest(mode: String, score: Int) {
        guard score > (save.data.bestScores[mode] ?? 0) else { return }
        save.update { $0.bestScores[mode] = score }
    }

    // MARK: Boosters and hints

    func count(of booster: String) -> Int {
        return save.data.boosters[booster] ?? 0
    }

    func addBooster(_ booster: String, count: Int = 1) {
        guard count > 0 else { return }
        save.update { $0.boosters[booster, default: 0] += count }
    }

    @discardableResult
    func useBooster(_ booster: String, level: Int) -> Bool {
        guard count(of: booster) > 0 else { return false }
        save.update { $0.boosters[booster, default: 0] -= 1 }
        analytics.log(.boosterUsed(name: booster, level: level))
        return true
    }

    func freeHintsLeft(isPass: Bool, now: Date = Date()) -> Int {
        guard isPass else { return 0 }
        // Keys are "2026-12-22": later days compare as greater. A clock set back brings nothing (R01 B-041).
        let usedToday = save.data.freeHintsKey >= DayClock.key(for: now) ? save.data.freeHintsUsed : 0
        return max(0, rules.passFreeHintsPerDay - usedToday)
    }

    /// Takes a hint from the best source. Returns nil when the player has none and cannot pay: then offer a rewarded ad.
    func useHint(level: Int, isPass: Bool, now: Date = Date()) -> HintSource? {
        let source: HintSource
        if freeHintsLeft(isPass: isPass, now: now) > 0 {
            let today = DayClock.key(for: now)
            save.update { data in
                if today > data.freeHintsKey {
                    data.freeHintsKey = today
                    data.freeHintsUsed = 0
                }
                data.freeHintsUsed += 1
            }
            source = .passFree
        } else if count(of: Economy.hintKey) > 0 {
            save.update { $0.boosters[Economy.hintKey, default: 0] -= 1 }
            source = .inventory
        } else if spendCoins(rules.hintCost, item: "hint") {
            source = .coins
        } else {
            return nil
        }
        analytics.log(.hintUsed(level: level, source: source.rawValue))
        return source
    }

    // MARK: Gifts

    func isDailyGiftReady(now: Date = Date()) -> Bool {
        return DayClock.key(for: now) > save.data.lastGiftKey
    }

    var nextGiftCoins: Int {
        let gifts = rules.dailyGiftCoins
        guard !gifts.isEmpty else { return 0 }
        return gifts[save.data.giftIndex % gifts.count]
    }

    /// Pays today's gift once. Returns the amount, or 0 if it was already taken.
    /// For "gift x2" pay the same amount again with addCoins after the rewarded ad.
    func claimDailyGift(now: Date = Date()) -> Int {
        guard isDailyGiftReady(now: now) else { return 0 }
        let amount = nextGiftCoins
        let today = DayClock.key(for: now)
        save.update { data in
            data.lastGiftKey = today
            data.giftIndex += 1
        }
        addCoins(amount, source: "daily_gift")
        return amount
    }

    /// The pass holder's daily coins. Returns 0 if not a pass holder or already paid today.
    func claimPassGift(isPass: Bool, now: Date = Date()) -> Int {
        let today = DayClock.key(for: now)
        guard isPass, today > save.data.lastPassGiftKey else { return 0 }
        save.update { $0.lastPassGiftKey = today }
        addCoins(rules.passDailyCoins, source: "pass_gift")
        unseenPassGift += rules.passDailyCoins
        return rules.passDailyCoins
    }

    /// True when today's pass Coins are already in the player's pocket.
    func isPassGiftPaid(now: Date = Date()) -> Bool {
        return save.data.lastPassGiftKey >= DayClock.key(for: now)
    }

    func passGiftShown() {
        unseenPassGift = 0
    }

    /// The clock was once far ahead and gifts were taken: without this nothing would be paid until that day. Days later
    /// than tomorrow become today, so a clock set back still brings nothing today (R01 B-041). Tomorrow stays: it is
    /// what a flight to the west looks like.
    /// Or the phone's date is far back now and the saved days are the real ones. So they are set aside, not forgotten:
    /// when their date is reached they count again, and nothing is paid twice.
    func repairFutureDays(now: Date = Date()) {
        let today = DayClock.key(for: now)
        let limit = DayClock.key(for: DayClock.calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        save.update { data in
            data.lastGiftKey = Economy.repaired(data.lastGiftKey, "gift", &data.daysSetAside, today: today, limit: limit)
            data.lastPassGiftKey = Economy.repaired(data.lastPassGiftKey, "pass", &data.daysSetAside, today: today, limit: limit)
            let hints = Economy.repaired(
                data.freeHintsKey, "hints", &data.daysSetAside, used: data.freeHintsUsed, today: today, limit: limit)
            if let used = hints.used { data.freeHintsUsed = used }
            data.freeHintsKey = hints.key
        }
    }

    private static func repaired(
        _ key: String, _ kind: String, _ aside: inout [String: [String: Int]], today: String, limit: String
    ) -> String {
        return repaired(key, kind, &aside, used: 0, today: today, limit: limit).key
    }

    /// The day to go on with. `used` is set when a day that was set aside is back.
    private static func repaired(
        _ key: String, _ kind: String, _ aside: inout [String: [String: Int]], used: Int, today: String, limit: String
    ) -> (key: String, used: Int?) {
        var days = aside[kind] ?? [:]
        var result: (key: String, used: Int?) = (key, nil)
        if let back = days.filter({ $0.key <= today }).max(by: { $0.key < $1.key }) {
            if back.key > key { result = (back.key, back.value) }
            days = days.filter { $0.key > today }
        }
        if result.key > limit {
            days[result.key] = used
            result = (today, nil)
        }
        aside[kind] = days.isEmpty ? nil : days
        return result
    }

    // MARK: Daily puzzle

    func isDailyDone(now: Date = Date()) -> Bool {
        return isDailyDone(key: DayClock.key(for: now))
    }

    func isDailyDone(key: String) -> Bool {
        return save.data.dailyDoneKeys.contains(key)
    }

    /// The streak to show: finished days in a row that end today or yesterday. Counted from the calendar, so the
    /// order in which days were finished does not matter (R01 B-042).
    func currentStreak(now: Date = Date()) -> Int {
        let done = save.data.dailyDoneKeys
        let today = DayClock.key(for: now)
        let last = done.contains(today) ? today : DayClock.yesterdayKey(before: now)
        return DayClock.streak(endingOn: last, doneKeys: done)
    }

    @discardableResult
    func recordDailyWin(now: Date = Date()) -> Int {
        return recordDailyWin(key: DayClock.key(for: now))
    }

    /// `key` is the day of the garden, not of the clock: a garden finished after midnight counts for its own day
    /// (R01 B-004).
    @discardableResult
    func recordDailyWin(key: String) -> Int {
        guard !isDailyDone(key: key) else { return DayClock.streak(endingOn: key, doneKeys: save.data.dailyDoneKeys) }
        save.update { data in
            data.dailyDoneKeys.append(key)
            data.dailyStreak = DayClock.streak(endingOn: key, doneKeys: data.dailyDoneKeys)
        }
        analytics.log(.dailyFinished(streak: save.data.dailyStreak))
        return save.data.dailyStreak
    }

    // MARK: Purchases

    /// Pays out a coin pack exactly once. Returns true when the coins are safely on disk.
    func grantPurchasedCoins(_ amount: Int, transactionID: String) -> Bool {
        if save.data.grantedTransactions.contains(transactionID) {
            return save.flush()
        }
        save.update { data in
            data.grantedTransactions.append(transactionID)
            data.coins += amount
        }
        analytics.log(.coinsEarned(amount: amount, source: "purchase"))
        return save.flush()
    }
}
