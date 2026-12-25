import XCTest

/// Save file, days, economy, remote values, levels and the rating rule.
@MainActor
final class CoreTests: XCTestCase {

    private func makeFolder() -> URL {
        return FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func makeEconomy(_ save: SaveStore) -> Economy {
        return Economy(save: save, config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics())
    }

    func testOldSaveWithMissingKeysStillLoads() throws {
        let old = Data("{\"coins\": 77, \"highestLevelFinished\": 12}".utf8)
        let save = try JSONDecoder().decode(SaveData.self, from: old)
        XCTAssertEqual(save.coins, 77)
        XCTAssertEqual(save.highestLevelFinished, 12)
        XCTAssertEqual(save.settings, GameSettings())
    }

    func testSaveSurvivesARestart() {
        let folder = makeFolder()
        let first = SaveStore(folder: folder)
        first.update { data in
            data.coins = 250
            data.stars = [1: 3, 2: 2]
        }
        XCTAssertTrue(first.flush())
        let second = SaveStore(folder: folder)
        XCTAssertEqual(second.data.coins, 250)
        XCTAssertEqual(second.data.stars[1], 3)
    }

    func testMergeKeepsTheBestOfTwoDevices() {
        var phone = SaveData()
        phone.updatedAt = Date(timeIntervalSince1970: 200)
        phone.coins = 10
        phone.stars = [1: 3]
        var tablet = SaveData()
        tablet.updatedAt = Date(timeIntervalSince1970: 100)
        tablet.coins = 500
        tablet.stars = [1: 1, 2: 2]
        tablet.highestLevelFinished = 2
        let result = SaveData.merged(phone, tablet)
        XCTAssertEqual(result.coins, 500)
        XCTAssertEqual(result.stars, [1: 3, 2: 2])
        XCTAssertEqual(result.highestLevelFinished, 2)
    }

    func testCoinPackIsPaidOnce() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let before = economy.coins
        XCTAssertTrue(economy.grantPurchasedCoins(1_000, transactionID: "t1"))
        XCTAssertTrue(economy.grantPurchasedCoins(1_000, transactionID: "t1"))
        XCTAssertEqual(economy.coins, before + 1_000)
    }

    func testReplayPaysOnlyNewStars() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        XCTAssertEqual(economy.recordJourneyWin(level: 1, stars: 2), 20)
        XCTAssertEqual(economy.recordJourneyWin(level: 1, stars: 2), 0)
        XCTAssertEqual(economy.recordJourneyWin(level: 1, stars: 3), 5)
    }

    func testPassHintsComeFirstAndRunOut() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        for _ in 0..<3 {
            XCTAssertEqual(economy.useHint(level: 1, isPass: true), .passFree)
        }
        XCTAssertEqual(economy.useHint(level: 1, isPass: true), .coins)
    }

    func testDailyStreak() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let today = Date()
        let calendar = DayClock.calendar
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let muchLater = calendar.date(byAdding: .day, value: 5, to: today) ?? today
        XCTAssertEqual(economy.recordDailyWin(now: today), 1)
        XCTAssertEqual(economy.recordDailyWin(now: today), 1)
        XCTAssertEqual(economy.recordDailyWin(now: tomorrow), 2)
        XCTAssertEqual(economy.currentStreak(now: muchLater), 0)
        XCTAssertEqual(economy.recordDailyWin(now: muchLater), 1)
    }

    /// R01 B-004: opened at 23:58, finished after midnight.
    func testDailyFinishedAfterMidnightCountsForItsOwnDay() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        for day in 18...21 { economy.recordDailyWin(key: "2026-12-\(day)") }
        XCTAssertEqual(economy.recordDailyWin(key: DayClock.key(seed: 20_261_222)), 5)
        XCTAssertFalse(economy.isDailyDone(key: "2026-12-23"))
        XCTAssertTrue(economy.isDailyDone(key: "2026-12-22"))
    }

    /// R01 B-042: a missed day finished later joins the days around it.
    func testStreakIsCountedFromTheCalendar() {
        XCTAssertEqual(DayClock.streak(endingOn: "2027-01-01", doneKeys: ["2027-01-01", "2026-12-30", "2026-12-31"]), 3)
        XCTAssertEqual(DayClock.streak(endingOn: "2026-12-31", doneKeys: ["2026-12-30"]), 0)
        XCTAssertEqual(DayClock.keyBefore("2024-03-01"), "2024-02-29")
        XCTAssertNil(DayClock.keyBefore("today"))
    }

    /// R01 B-041: the date set one day back.
    func testGiftIsNotPaidAgainWhenTheClockGoesBack() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let now = Date()
        let dayBefore = DayClock.calendar.date(byAdding: .day, value: -1, to: now) ?? now
        XCTAssertGreaterThan(economy.claimDailyGift(now: now), 0)
        XCTAssertEqual(economy.claimDailyGift(now: dayBefore), 0)
        XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: now), 0)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: dayBefore), 0)
    }

    /// R03: the clock was a year ahead once. Today brings nothing more, tomorrow is a normal day again.
    func testAClockThatWasFarAheadDoesNotLockTheGifts() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let now = Date()
        func day(_ offset: Int) -> Date { return DayClock.calendar.date(byAdding: .day, value: offset, to: now) ?? now }
        XCTAssertGreaterThan(economy.claimDailyGift(now: day(365)), 0)
        XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: day(365)), 0)
        for _ in 0..<3 { XCTAssertEqual(economy.useHint(level: 1, isPass: true, now: day(365)), .passFree) }
        economy.repairFutureDays(now: now)
        XCTAssertEqual(economy.claimDailyGift(now: now), 0)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: now), 0)
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: now), 0)
        XCTAssertGreaterThan(economy.claimDailyGift(now: day(1)), 0)
        XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: day(1)), 0)
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: day(1)), 3)
        // One day ahead is a flight to the west, not a wrong clock: nothing is changed.
        economy.repairFutureDays(now: now)
        XCTAssertEqual(economy.claimDailyGift(now: day(1)), 0)
    }

    /// The other way round: the phone's date is far back for a while, then right again. Nothing is paid twice, also not
    /// after the app was closed, and the streak stays.
    func testADateFarBackAndRightAgainPaysNothingTwice() {
        for back in [8, 400] {
            let folder = makeFolder()
            var save = SaveStore(folder: folder)
            var economy = makeEconomy(save)
            let now = Date()
            func day(_ offset: Int) -> Date { return DayClock.calendar.date(byAdding: .day, value: offset, to: now) ?? now }
            func openAgain(_ date: Date) {
                save.flush()
                save = SaveStore(folder: folder)
                economy = makeEconomy(save)
                economy.repairFutureDays(now: date)
            }
            for offset in -4...0 { economy.recordDailyWin(now: day(offset)) }
            XCTAssertGreaterThan(economy.claimDailyGift(now: now), 0)
            XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: now), 0)
            for _ in 0..<2 { XCTAssertEqual(economy.useHint(level: 1, isPass: true, now: now), .passFree) }
            let coins = economy.coins

            openAgain(day(-back))
            openAgain(day(-back))
            XCTAssertEqual(economy.claimDailyGift(now: day(-back)), 0)
            XCTAssertEqual(economy.claimPassGift(isPass: true, now: day(-back)), 0)

            openAgain(now)
            XCTAssertEqual(economy.claimDailyGift(now: now), 0, "\(back) days back: the gift")
            XCTAssertEqual(economy.claimPassGift(isPass: true, now: now), 0, "\(back) days back: the pass Coins")
            XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: now), 1, "\(back) days back: the free hints")
            XCTAssertEqual(economy.coins, coins)
            XCTAssertEqual(economy.currentStreak(now: now), 5)
            XCTAssertTrue(save.data.daysSetAside.isEmpty)
            XCTAssertGreaterThan(economy.claimDailyGift(now: day(1)), 0)
            XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: day(1)), 0)
        }
    }

    func testBestOfAnUnfinishedRunIsKept() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        economy.keepBest(mode: "quick", score: 2)
        economy.keepBest(mode: "quick", score: 1)
        XCTAssertEqual(save.data.bestScores["quick"], 2)
        XCTAssertEqual(save.data.endlessRunsFinished, 0)
    }

    func testDayNumbers() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Riga"))
        let late = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 50)))
        let next = late.addingTimeInterval(1_200)
        XCTAssertEqual(DayClock.dayNumber(of: late, installedAt: late, calendar: calendar), 1)
        XCTAssertEqual(DayClock.dayNumber(of: next, installedAt: late, calendar: calendar), 2)
        XCTAssertEqual(DayClock.key(for: next, calendar: calendar), "2026-12-23")
        XCTAssertEqual(DayClock.seed(for: late, calendar: calendar), 20261222)
    }

    func testHostedConfigMayHoldOnlyAFewKeys() throws {
        let base = try XCTUnwrap(RemoteConfig.dictionary(from: JSONEncoder().encode(RemoteConfigValues())))
        let merged = RemoteConfig.merge(base, with: ["ads": ["minGapSeconds": 75]])
        let values = try XCTUnwrap(RemoteConfig.decode(merged))
        XCTAssertEqual(values.ads.minGapSeconds, 75)
        XCTAssertEqual(values.ads.firstAdLevel, 4)
    }

    private struct TinyLevel: Decodable, Equatable {
        let id: Int
    }

    func testLevelFileShapes() throws {
        let list = try LevelStore<TinyLevel>(data: Data("[{\"id\": 1}, {\"id\": 2}]".utf8))
        let object = try LevelStore<TinyLevel>(data: Data("{\"version\": 1, \"levels\": [{\"id\": 1}]}".utf8))
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(object.level(number: 1), TinyLevel(id: 1))
        XCTAssertNil(object.level(number: 2))
        XCTAssertThrowsError(try LevelStore<TinyLevel>(data: Data("[]".utf8)))
    }

    func testReviewOnlyAfterAGoodWin() {
        var facts = ReviewPrompt.Facts(
            didWin: true, stars: 3, level: 10, dayNumber: 3, adWasJustShown: false,
            lastAskedAt: nil, lastAskedVersion: "", currentVersion: "1.0", now: Date())
        let rules = ReviewRules()
        XCTAssertTrue(ReviewPrompt.shouldAsk(facts, rules: rules))
        facts.adWasJustShown = true
        XCTAssertFalse(ReviewPrompt.shouldAsk(facts, rules: rules))
        facts.adWasJustShown = false
        facts.didWin = false
        XCTAssertFalse(ReviewPrompt.shouldAsk(facts, rules: rules))
    }
}
