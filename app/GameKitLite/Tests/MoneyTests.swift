import XCTest

/// M5 money, one test per QA line of 01_PROMPTS/10-QA-AGENT.md that is pure logic (A-01 to A-18, P-01 to P-14).
/// Lines that need a phone (the SDK, StoreKit sandbox, layout, audio) are listed in Game/Money/README.md.
@MainActor
final class MoneyTests: XCTestCase {
    private let now: TimeInterval = 2_000_000
    private let rules = AdRules()

    // MARK: Helpers

    private func interstitial(
        _ trigger: AdTrigger = .levelWon,
        level: Int,
        history: AdHistory = AdHistory(),
        pass: Bool = false,
        removeAds: Bool = false
    ) -> AdDecision {
        let context = AdContext(progressLevel: level, now: now, isPass: pass, hasRemoveAds: removeAds)
        return AdPacer.interstitial(trigger: trigger, context: context, history: history, rules: rules)
    }

    /// The last full-screen ad was an interstitial `secondsAgo`, and the player has played since.
    private func lastAd(_ secondsAgo: TimeInterval) -> AdHistory {
        var history = AdHistory()
        history.recordInterstitial(at: now - secondsAgo)
        history.recordPlay()
        return history
    }

    private func appOpen(day: Int, away: TimeInterval?, level: Int = 10, removeAds: Bool = false) -> AdDecision {
        return AdPacer.appOpen(
            awaySeconds: away,
            dayNumber: day,
            context: AdContext(progressLevel: level, now: now, hasRemoveAds: removeAds),
            history: AdHistory(),
            rules: rules
        )
    }

    private func makeEconomy() -> (SaveStore, Economy) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let save = SaveStore(folder: folder)
        let economy = Economy(save: save, config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics())
        return (save, economy)
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    /// The app folder, found from this file: app/GameKitLite/Tests/MoneyTests.swift.
    private func appFile(_ path: String) -> URL {
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
    }

    private func strings() throws -> [String: Any] {
        let data = try Data(contentsOf: appFile("Resources/strings.en.json"))
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Ads, A-01 to A-18

    func testA01NoAdInLevels1To3() {
        for level in 1...3 {
            XCTAssertEqual(interstitial(level: level), .skip(.goodwillLevels), "level \(level)")
            XCTAssertEqual(interstitial(.levelFailed, level: level), .skip(.goodwillLevels), "level \(level)")
        }
    }

    func testA02Level4ShowsTheFirstAd() {
        XCTAssertEqual(interstitial(level: 4), .show)
    }

    func testA03Level5Within60Seconds() {
        XCTAssertEqual(interstitial(level: 5, history: lastAd(45)), .skip(.tooSoon))
    }

    func testA04Level6After60Seconds() {
        XCTAssertEqual(interstitial(level: 6, history: lastAd(61)), .show)
    }

    func testA05FromLevel15After45Seconds() {
        XCTAssertEqual(interstitial(level: 15, history: lastAd(45)), .show)
    }

    func testA06FromLevel15After30Seconds() {
        XCTAssertEqual(interstitial(level: 15, history: lastAd(30)), .skip(.tooSoon))
    }

    func testA07FailLevel20TryAgain() {
        XCTAssertEqual(interstitial(.levelFailed, level: 20, history: lastAd(90)), .show)
        XCTAssertEqual(interstitial(.levelFailed, level: 20, history: lastAd(20)), .skip(.tooSoon))
    }

    func testA08ExtraHeartThenWin50SecondsLater() {
        // Taking the heart goes on without an ad.
        XCTAssertEqual(interstitial(.levelRevived, level: 20), .skip(.levelContinues))
        var history = AdHistory()
        history.recordRewarded(at: now - 50)
        history.recordPlay()
        XCTAssertEqual(interstitial(level: 20, history: history), .skip(.afterRewarded))
    }

    func testA09ReplayLevel2AtLevel40UsesLevel40() {
        let progress = AdPacer.progressLevel(
            currentLevel: 2, highestLevelFinished: 40, endlessRunsFinished: 0, rules: rules)
        XCTAssertEqual(progress, 40)
        XCTAssertEqual(interstitial(level: progress, history: lastAd(45)), .show, "level 40 has the 40 s gap")
    }

    func testA10PauseHomePlayHasNoAdTrigger() {
        XCTAssertEqual(interstitial(.midLevel, level: 30), .skip(.midLevel))
    }

    func testA11NeverOnLaunch() {
        XCTAssertEqual(interstitial(.appLaunch, level: 30), .skip(.appLaunch))
        for day in 1...10 {
            XCTAssertEqual(appOpen(day: day, away: nil), .skip(.appLaunch))
        }
    }

    func testA12Day1FiveHoursAway() {
        XCTAssertEqual(appOpen(day: 1, away: 5 * 3_600), .skip(.tooEarlyInLife))
    }

    func testA13Day2FiveHoursAway() {
        XCTAssertEqual(appOpen(day: 2, away: 5 * 3_600), .show)
        XCTAssertEqual(appOpen(day: 2, away: 1 * 3_600), .skip(.notAwayLongEnough))
    }

    func testA14BannerFromLevel6SpaceFromLevel1() {
        let level5 = AdContext(progressLevel: 5, now: now)
        let level6 = AdContext(progressLevel: 6, now: now)
        XCTAssertEqual(AdPacer.banner(context: level5, rules: rules), .skip(.belowBannerLevel))
        XCTAssertEqual(AdPacer.banner(context: level6, rules: rules), .show)
        // The same space on both levels, so the board does not move.
        XCTAssertTrue(AdPacer.reservesBannerSpace(isPass: false, hasRemoveAds: false))
    }

    func testA15AndA16NoAdMeansNoRewardAndAFriendlyLine() throws {
        XCTAssertNil(MoneyRules.grant(for: .extraHeart, outcome: .notAvailable, rules: SpikyRules()))
        let key = try XCTUnwrap(MoneyRules.messageKey(for: RewardedOutcome.notAvailable))
        XCTAssertEqual(try strings()[key] as? String, "No ad is available right now.")
    }

    func testA17ClosingARewardAdEarlyGivesNothing() throws {
        let offers: [RewardOffer] = [
            .extraHeart, .hint, .sniff, .doubleCoins(30), .dailyGiftDouble, .shopCoins, .skinTryOut, .keepGoing
        ]
        for offer in offers {
            XCTAssertNil(MoneyRules.grant(for: offer, outcome: .closedEarly, rules: SpikyRules()), "\(offer)")
            XCTAssertNotNil(MoneyRules.grant(for: offer, outcome: .earned, rules: SpikyRules()), "\(offer)")
        }
        let key = try XCTUnwrap(MoneyRules.messageKey(for: RewardedOutcome.closedEarly))
        XCTAssertNotNil(try strings()[key] as? String)
    }

    func testA18NoTwoFullScreenAdsWithoutPlay() {
        var history = AdHistory()
        history.recordInterstitial(at: now - 500)
        XCTAssertEqual(interstitial(level: 30, history: history), .skip(.twoInARow))
        history.recordPlay()
        XCTAssertEqual(interstitial(level: 30, history: history), .show)
    }

    func testAdHistorySurvivesARelaunch() throws {
        let history = lastAd(10)
        let data = try JSONEncoder().encode(history)
        let back = try JSONDecoder().decode(AdHistory.self, from: data)
        XCTAssertEqual(back, history)
        XCTAssertEqual(interstitial(level: 30, history: back), .skip(.tooSoon))
    }

    // MARK: Reward placements, MONETIZATION.md section 3

    func testRewardAmounts() {
        let spiky = SpikyRules()
        XCTAssertEqual(MoneyRules.grant(for: .hint, outcome: .earned, rules: spiky), RewardGrant(hints: 1))
        XCTAssertEqual(MoneyRules.grant(for: .sniff, outcome: .earned, rules: spiky), RewardGrant(sniffs: 1))
        XCTAssertEqual(MoneyRules.grant(for: .doubleCoins(35), outcome: .earned, rules: spiky), RewardGrant(coins: 35))
        XCTAssertEqual(MoneyRules.grant(for: .shopCoins, outcome: .earned, rules: spiky), RewardGrant(coins: 40))
        // "60 Coins and 2 hints instead of 30 and 1": the gift once more.
        XCTAssertEqual(
            MoneyRules.grant(for: .dailyGiftDouble, outcome: .earned, rules: spiky), RewardGrant(coins: 30, hints: 1))
        XCTAssertEqual(
            MoneyRules.grant(for: .extraHeart, outcome: .earned, rules: spiky), RewardGrant(callerApplies: true))
        XCTAssertEqual(RewardOffer.keepGoing.placement, .endlessContinue)
        XCTAssertEqual(RewardOffer.extraHeart.placement, .revive)
    }

    func testKeepGoingOncePerRun() {
        XCTAssertTrue(AdPacer.endlessContinue(usedThisRun: 0, rules: rules).shouldShow)
        XCTAssertEqual(AdPacer.endlessContinue(usedThisRun: 1, rules: rules), .skip(.continueLimit))
    }

    func testQuickGameEndsWithTheOnlyInterstitial() {
        XCTAssertEqual(interstitial(.endlessGameOver, level: 10), .show)
    }

    // MARK: Purchases, P-01 to P-14

    func testP01AndP02TrialTextOnlyWhenEligible() {
        XCTAssertTrue(MoneyRules.showsTrial(trialDays: 7, isEligible: true))
        XCTAssertFalse(MoneyRules.showsTrial(trialDays: 7, isEligible: false))
        XCTAssertFalse(MoneyRules.showsTrial(trialDays: nil, isEligible: true))
        XCTAssertEqual(MoneyRules.days(value: 1, unit: 1), 7)
        XCTAssertEqual(MoneyRules.monthlyShare(ofYearly: Decimal(string: "19.99")!), Decimal(string: "1.66")!)
    }

    func testP03PassStopsForcedAdsAtOnce() {
        let pass = Entitlements(isPass: true)
        XCTAssertTrue(pass.hasNoForcedAds)
        XCTAssertEqual(interstitial(level: 30, pass: true), .skip(.pass))
        XCTAssertEqual(AdPacer.banner(context: AdContext(progressLevel: 30, now: now, isPass: true), rules: rules),
                       .skip(.pass))
        XCTAssertTrue(AdPacer.rewarded(rules: rules).shouldShow, "reward ads stay")
    }

    func testP04ThreeFreeHintsADayDoNotAddUp() {
        let (_, economy) = makeEconomy()
        let monday = date("2026-12-21 10:00")
        let tuesday = date("2026-12-22 10:00")
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: monday), 3)
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: tuesday), 3, "not 6 on the second day")
        XCTAssertEqual(economy.useHint(level: 1, isPass: true, now: tuesday), .passFree)
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: tuesday), 2)
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: date("2026-12-23 10:00")), 3)
    }

    func testP05PassCoins50OnceADay() {
        let (_, economy) = makeEconomy()
        let start = economy.coins
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: date("2026-12-21 09:00")), 50)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: date("2026-12-21 20:00")), 0)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: date("2026-12-22 09:00")), 50)
        XCTAssertEqual(economy.claimPassGift(isPass: false, now: date("2026-12-23 09:00")), 0)
        XCTAssertEqual(economy.coins, start + 100)
        XCTAssertEqual(economy.unseenPassGift, 100)
        economy.passGiftShown()
        XCTAssertEqual(economy.unseenPassGift, 0)
    }

    func testP06AndP07PassSkinsComeAndGoWithThePass() {
        XCTAssertTrue(Entitlements(isPass: true).hasPassSkins)
        XCTAssertFalse(Entitlements(isPass: false, hasRemoveAds: true).hasPassSkins)
        // The pass ran out: forced ads come back.
        XCTAssertEqual(interstitial(level: 30, pass: false), .show)
    }

    func testP08RemoveAdsForeverKeepsRewardAdsAndHasNoDailyExtras() {
        let forever = Entitlements(isPass: false, hasRemoveAds: true)
        XCTAssertTrue(forever.hasNoForcedAds)
        XCTAssertFalse(forever.hasDailyExtras)
        XCTAssertEqual(interstitial(level: 30, removeAds: true), .skip(.removeAds))
        XCTAssertEqual(appOpen(day: 5, away: 5 * 3_600, removeAds: true), .skip(.removeAds))
        XCTAssertTrue(AdPacer.rewarded(rules: rules).shouldShow)
        let (_, economy) = makeEconomy()
        XCTAssertEqual(economy.freeHintsLeft(isPass: forever.hasDailyExtras), 0)
        XCTAssertEqual(economy.claimPassGift(isPass: forever.hasDailyExtras), 0)
    }

    func testP09PocketfulPays600ExactlyOnce() {
        let economyRules = EconomyRules()
        XCTAssertEqual(economyRules.coins(for: .coinsSmall), 600)
        XCTAssertEqual(economyRules.coins(for: .coinsMedium), 1_800)
        XCTAssertEqual(economyRules.coins(for: .coinsLarge), 4_500)
        XCTAssertEqual(economyRules.coins(for: .passYearly), 0)
        let (_, economy) = makeEconomy()
        let start = economy.coins
        XCTAssertTrue(economy.grantPurchasedCoins(600, transactionID: "2000000123"))
        // StoreKit sends the unfinished transaction again after the app was killed.
        XCTAssertTrue(economy.grantPurchasedCoins(600, transactionID: "2000000123"))
        XCTAssertEqual(economy.coins, start + 600)
    }

    func testP11ToP13PurchaseLines() throws {
        let text = try strings()
        XCTAssertEqual(text[MoneyRules.restoreMessageKey(found: false)] as? String, "No earlier purchase was found.")
        XCTAssertNotNil(text[MoneyRules.restoreMessageKey(found: true)] as? String)
        XCTAssertNil(MoneyRules.messageKey(for: PurchaseOutcome.cancelled), "a cancel shows nothing")
        XCTAssertNil(MoneyRules.messageKey(for: PurchaseOutcome.success))
        let pending = try XCTUnwrap(MoneyRules.messageKey(for: PurchaseOutcome.pending))
        XCTAssertTrue((text[pending] as? String ?? "").contains("waiting for approval"))
        XCTAssertNotNil(text[MoneyRules.messageKey(for: PurchaseOutcome.failed) ?? ""] as? String)
    }

    func testP14PaywallTextsExist() throws {
        let text = try strings()
        let keys = [
            "money.offline", "money.retry", "money.per.year", "money.per.month", "money.year.share",
            "money.trial.tag", "money.cta.trial", "money.cta.subscribe", "money.terms.year.trial", "money.terms.year",
            "money.terms.month", "money.once", "money.once.note", "money.once.owned", "money.pack.coins",
            "money.pass.gift", "pay.title", "pay.sub", "pay.b1", "pay.b2", "pay.b3", "pay.b4", "pay.year",
            "pay.month", "pay.month.sub", "pay.restore", "pay.tos", "pay.privacy", "pay.active", "pay.optional",
            "shop.pack.1", "shop.pack.2", "shop.pack.3", "common.close", "common.gotit"
        ]
        for key in keys {
            XCTAssertNotNil(text[key] as? String, key)
        }
        for kind in ProductKind.allCases {
            XCTAssertNotNil(text[kind.nameKey] as? String, kind.nameKey)
        }
    }

    // MARK: The shipped files say the same as MONETIZATION.md

    func testBundledRemoteConfigMatchesMonetization() throws {
        let data = try Data(contentsOf: appFile("Resources/remote_config.json"))
        let object = try XCTUnwrap(RemoteConfig.dictionary(from: data))
        let values = try XCTUnwrap(RemoteConfig.decode(object))
        XCTAssertEqual(values.ads, AdRules(), "the ad rules of MONETIZATION.md section 2")
        XCTAssertEqual(values.consentAfterLevel, 3)
        XCTAssertEqual(values.economy.coinPackSmall, 600)
        XCTAssertEqual(values.economy.coinPackMedium, 1_800)
        XCTAssertEqual(values.economy.coinPackLarge, 4_500)
        XCTAssertEqual(values.economy.passDailyCoins, 50)
        XCTAssertEqual(values.economy.passFreeHintsPerDay, 3)
        XCTAssertEqual(values.spiky.rewardedCoins, 40)
        XCTAssertEqual(values.spiky.reviveCoins, 120)
    }

    func testStoreKitFileHasTheProductsOfMonetization() throws {
        let text = try String(contentsOf: appFile("Products.storekit"), encoding: .utf8)
        for kind in ProductKind.allCases {
            XCTAssertTrue(text.contains("\"lv.spikyneighbors.app.\(kind.rawValue)\""), kind.rawValue)
        }
        for name in ["Pocketful", "Basketful", "Barrowful", "600 Coins", "1,800 Coins", "4,500 Coins",
                     "\"19.99\"", "\"3.99\"", "\"7.99\"", "\"P1W\""] {
            XCTAssertTrue(text.contains(name), name)
        }
    }
}
