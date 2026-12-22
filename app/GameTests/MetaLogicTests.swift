import XCTest

// Meta logic of M4 (Game/Meta): Daily Garden calendar and streaks, Quick Game run rules, neighbors and decor.
// Compiled with Game/Rules, Game/Meta and GameKitLite/Sources/Core (SpikyRulesTests in project.yml).

final class DailyCalendarTests: XCTestCase {
    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        return DayClock.calendar.date(from: parts)!
    }

    /// M4 acceptance: Sunday gives a 9 x 9 two-by-two garden, the Monday after it a 6 x 6 one.
    func testSundayThenMonday() {
        let sunday = date(2026, 12, 20)
        let monday = date(2026, 12, 21)
        XCTAssertEqual(DayClock.calendar.component(.weekday, from: sunday), 1)

        let sundaySpec = DailyCalendar.spec(for: sunday)
        XCTAssertEqual(sundaySpec.n, 9)
        XCTAssertEqual(sundaySpec.k, 2)
        let mondaySpec = DailyCalendar.spec(for: monday)
        XCTAssertEqual(mondaySpec.n, 6)
        XCTAssertEqual(mondaySpec.k, 1)

        // The same answer from the seed alone, which is what every phone shares.
        XCTAssertEqual(DailyCalendar.spec(seed: 20261220), sundaySpec)
        XCTAssertEqual(DailyCalendar.spec(seed: 20261221), mondaySpec)
    }

    /// GAME-DESIGN.md section 8, the whole week.
    func testWeekTable() {
        // 2026-12-21 is a Monday.
        let expected: [(seed: UInt32, n: Int, k: Int, ponds: Int, sleepers: Int, hose: Int)] = [
            (20261221, 6, 1, 0, 0, 0),
            (20261222, 7, 1, 3, 0, 0),
            (20261223, 7, 1, 0, 1, 0),
            (20261224, 8, 1, 0, 0, 0),
            (20261225, 8, 1, 0, 0, 4),
            (20261226, 8, 1, 2, 1, 0),
            (20261227, 9, 2, 0, 4, 0)
        ]
        for day in expected {
            guard let spec = DailyCalendar.spec(seed: day.seed) else { return XCTFail("no spec for \(day.seed)") }
            XCTAssertEqual(spec.n, day.n, "\(day.seed)")
            XCTAssertEqual(spec.k, day.k, "\(day.seed)")
            XCTAssertEqual(spec.ponds, day.ponds, "\(day.seed)")
            XCTAssertEqual(spec.sleepers, day.sleepers, "\(day.seed)")
            XCTAssertEqual(spec.hose, day.hose, "\(day.seed)")
        }
    }

    func testWeekdayFromSeed() {
        XCTAssertEqual(DailyCalendar.weekday(seed: 20261222), 3) // Tuesday
        XCTAssertEqual(DailyCalendar.weekday(seed: 20240229), 5) // Thursday, leap day
        XCTAssertNil(DailyCalendar.weekday(seed: 20230229))
        XCTAssertNil(DailyCalendar.weekday(seed: 20261301))
    }

    /// The daily garden is the same board on every phone: the generator only sees the spec and the seed.
    func testSameBoardTwice() {
        let seed: UInt32 = 20261221
        guard let spec = DailyCalendar.spec(seed: seed) else { return XCTFail("no spec") }
        let first = SpikyGenerator.make(spec, seed: seed)
        let second = SpikyGenerator.make(spec, seed: seed)
        XCTAssertNotNil(first)
        XCTAssertEqual(first.map { PackedLevel($0) }, second.map { PackedLevel($0) })
        XCTAssertEqual(first?.n, 6)
    }

    func testMonthGrid() {
        let month = DailyCalendar.month(of: date(2026, 12, 22), doneKeys: ["2026-12-01", "2026-12-21", "2026-11-30"])
        XCTAssertEqual(month.year, 2026)
        XCTAssertEqual(month.month, 12)
        XCTAssertEqual(month.days.count, 31)
        // 1 December 2026 is a Tuesday: one empty square under Monday.
        XCTAssertEqual(month.leadingBlanks, 1)
        XCTAssertTrue(month.days[0].isDone)
        XCTAssertTrue(month.days[20].isDone)
        XCTAssertFalse(month.days[1].isDone)
        XCTAssertTrue(month.days[21].isToday)
        XCTAssertTrue(month.days[22].isFuture)
        XCTAssertFalse(month.days[20].isFuture)
        XCTAssertEqual(month.days.filter { $0.isToday }.count, 1)

        let february = DailyCalendar.month(of: date(2024, 2, 10), doneKeys: [])
        XCTAssertEqual(february.days.count, 29)
        XCTAssertEqual(february.leadingBlanks, 3) // 1 February 2024 is a Thursday
        let june = DailyCalendar.month(of: date(2026, 6, 10), doneKeys: [])
        XCTAssertEqual(june.leadingBlanks, 0) // 1 June 2026 is a Monday
        let november = DailyCalendar.month(of: date(2026, 11, 10), doneKeys: [])
        XCTAssertEqual(november.leadingBlanks, 6) // 1 November 2026 is a Sunday
    }

    func testStampIsStable() {
        XCTAssertEqual(DailyCalendar.stamp(seed: 20261222), DailyCalendar.stamp(seed: 20261222))
        let plants = Set((1...28).map { DailyCalendar.stamp(seed: DailyCalendar.seed(year: 2026, month: 2, day: $0)) })
        XCTAssertGreaterThan(plants.count, 3)
    }

    func testStreaks() {
        let keys = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-10", "2026-12-20", "2026-12-21"]
        XCTAssertEqual(DailyCalendar.bestStreak(doneKeys: keys), 3)
        XCTAssertEqual(DailyCalendar.bestStreak(doneKeys: []), 0)
        XCTAssertEqual(DailyCalendar.bestStreak(doneKeys: ["2026-12-31", "2027-01-01", "2026-12-31"]), 2)
        XCTAssertEqual(DailyCalendar.bestStreak(doneKeys: ["2024-02-28", "2024-02-29", "2024-03-01"]), 3)

        // Today not played yet: yesterday keeps the streak alive.
        XCTAssertEqual(DailyCalendar.currentStreak(doneKeys: keys, now: date(2026, 12, 22)), 2)
        // Played today.
        XCTAssertEqual(DailyCalendar.currentStreak(doneKeys: keys + ["2026-12-22"], now: date(2026, 12, 22)), 3)
        // A missed day resets it.
        XCTAssertEqual(DailyCalendar.currentStreak(doneKeys: keys, now: date(2026, 12, 23)), 0)
    }

    func testStreakMatchesEconomyRule() {
        // Economy.currentStreak counts the stored streak while today or yesterday is done; same keys, same answer.
        let keys = ["2026-12-20", "2026-12-21", "2026-12-22"]
        XCTAssertEqual(DailyCalendar.currentStreak(doneKeys: keys, now: date(2026, 12, 23, hour: 9)), 3)
    }
}

final class QuickRunRulesTests: XCTestCase {
    private let rules = SpikyRules()

    func testHeartsCarryOverAndEveryThirdGivesOneBack() {
        XCTAssertEqual(QuickRunRules.heartsForNextGarden(finished: 1, heartsLeft: 2, rules: rules), 2)
        XCTAssertEqual(QuickRunRules.heartsForNextGarden(finished: 2, heartsLeft: 1, rules: rules), 1)
        XCTAssertEqual(QuickRunRules.heartsForNextGarden(finished: 3, heartsLeft: 1, rules: rules), 2)
        XCTAssertEqual(QuickRunRules.heartsForNextGarden(finished: 6, heartsLeft: 3, rules: rules), 3) // never above 3
        XCTAssertEqual(QuickRunRules.heartsForNextGarden(finished: 9, heartsLeft: 2, rules: rules), 3)
    }

    func testOneKeepGoingPerRun() {
        XCTAssertTrue(QuickRunRules.canKeepGoing(used: 0, limit: 1))
        XCTAssertFalse(QuickRunRules.canKeepGoing(used: 1, limit: 1))
        XCTAssertFalse(QuickRunRules.canKeepGoing(used: 0, limit: 0))
    }

    func testRunCoins() {
        // 8 + 2 x garden: 10 + 12 + 14.
        XCTAssertEqual(QuickRunRules.runCoins(gardens: 3, rules: rules), 36)
        XCTAssertEqual(QuickRunRules.runCoins(gardens: 0, rules: rules), 0)
    }

    func testGardenSeeds() {
        XCTAssertEqual(QuickRunRules.gardenSeed(runSeed: 100, garden: 1), 100)
        XCTAssertEqual(QuickRunRules.gardenSeed(runSeed: 100, garden: 4), 103)
        XCTAssertEqual(QuickRunRules.gardenSeed(runSeed: UInt32.max, garden: 2), 0)
    }

    func testOptions() {
        XCTAssertFalse(QuickOptions(size: 8, difficulty: .hard, twoPerRow: true).normalized.twoPerRow)
        XCTAssertTrue(QuickOptions(size: 9, difficulty: .hard, twoPerRow: true).normalized.twoPerRow)
        XCTAssertEqual(QuickOptions(size: 14).normalized.size, 10)
        XCTAssertEqual(QuickOptions(size: 2).normalized.size, 5)
        XCTAssertEqual(QuickOptions(size: 10, difficulty: .easy, twoPerRow: true).spec.k, 2)
        XCTAssertEqual(QuickOptions(size: 8, difficulty: .easy, twoPerRow: true).spec.k, 1)

        let data = try? JSONEncoder().encode(QuickOptions(size: 9, difficulty: .easy, twoPerRow: true))
        let back = data.flatMap { try? JSONDecoder().decode(QuickOptions.self, from: $0) }
        XCTAssertEqual(back, QuickOptions(size: 9, difficulty: .easy, twoPerRow: true))
        let old = try? JSONDecoder().decode(QuickOptions.self, from: Data("{}".utf8))
        XCTAssertEqual(old, QuickOptions())
    }

    /// The next garden is made ahead and handed out from the cache: same board as making it now.
    func testCacheMakesTheNextGardenAhead() async {
        let cache = QuickBoardCache(capacity: 3)
        let spec = BoardPlan.quick(size: 6, difficulty: .easy, twoPerRow: false)
        await cache.prefetch(spec, seed: 42)
        let isPrepared = await cache.isPrepared(spec, seed: 42)
        XCTAssertTrue(isPrepared)
        let cached = await cache.board(spec, seed: 42)
        let made = await cache.made
        XCTAssertEqual(made, 1, "the prefetched board is reused, not made again")
        let direct = SpikyGenerator.make(spec, seed: 42)
        XCTAssertNotNil(cached)
        XCTAssertEqual(cached.map { PackedLevel($0) }, direct.map { PackedLevel($0) })
    }

    func testCacheStaysSmall() async {
        let cache = QuickBoardCache(capacity: 2)
        let spec = BoardPlan.quick(size: 5, difficulty: .easy, twoPerRow: false)
        for seed in UInt32(1)...4 { await cache.prefetch(spec, seed: seed) }
        let oldest = await cache.isPrepared(spec, seed: 1)
        let newest = await cache.isPrepared(spec, seed: 4)
        XCTAssertFalse(oldest)
        XCTAssertTrue(newest)
    }
}

final class GardenCatalogTests: XCTestCase {
    /// M4 acceptance: the sixth neighbor, Snooze, moves in at 220 seeds.
    func testSnoozeIsSixthAt220() {
        XCTAssertEqual(Neighbor.allCases.firstIndex(of: .snooze), 5)
        XCTAssertEqual(GardenCatalog.status(of: .snooze, seeds: 219, hasPass: false), .locked(seeds: 220))
        XCTAssertEqual(GardenCatalog.status(of: .snooze, seeds: 220, hasPass: false), .movedIn)
        XCTAssertFalse(Neighbor.movedIn(seeds: 219, hasPass: false).contains(.snooze))
        XCTAssertEqual(Neighbor.movedIn(seeds: 220, hasPass: false).count, 6)
        XCTAssertEqual(Neighbor.movedIn(seeds: 220, hasPass: false).last, .snooze)
        XCTAssertEqual(GardenCatalog.arrivals(from: 210, to: 230), [.snooze])
    }

    func testThresholds() {
        let seeds = Neighbor.allCases.compactMap { $0.seedsNeeded }
        XCTAssertEqual(seeds, [0, 0, 24, 70, 140, 220, 330, 470, 640, 840, 1_080, 1_360, 1_680, 2_040, 2_450])
        XCTAssertEqual(Neighbor.allCases.count, 17)
        XCTAssertEqual(Neighbor.movedIn(seeds: 0, hasPass: false), [.bramble, .granny])
        XCTAssertEqual(Neighbor.movedIn(seeds: 10_000, hasPass: false).count, 15)
        XCTAssertEqual(Neighbor.movedIn(seeds: 0, hasPass: true).count, 4)
        XCTAssertEqual(GardenCatalog.status(of: .cupcake, seeds: 10_000, hasPass: false), .pass)
        XCTAssertEqual(GardenCatalog.status(of: .quillam, seeds: 0, hasPass: true), .movedIn)
    }

    func testArrivals() {
        XCTAssertEqual(GardenCatalog.arrivals(from: 0, to: 23), [])
        XCTAssertEqual(GardenCatalog.arrivals(from: 0, to: 24), [.fern])
        XCTAssertEqual(GardenCatalog.arrivals(from: 20, to: 150), [.fern, .drizzle, .buzz])
        XCTAssertEqual(GardenCatalog.arrivals(from: 2_450, to: 9_000), [])
    }

    func testNextProgress() {
        let start = GardenCatalog.nextProgress(seeds: 0)
        XCTAssertEqual(start.next, .fern)
        XCTAssertEqual(start.seedsLeft, 24)
        XCTAssertEqual(start.fraction, 0, accuracy: 0.0001)
        let middle = GardenCatalog.nextProgress(seeds: 180)
        XCTAssertEqual(middle.next, .snooze)
        XCTAssertEqual(middle.from, 140)
        XCTAssertEqual(middle.to, 220)
        XCTAssertEqual(middle.fraction, 0.5, accuracy: 0.0001)
        let done = GardenCatalog.nextProgress(seeds: 3_000)
        XCTAssertNil(done.next)
        XCTAssertEqual(done.fraction, 1, accuracy: 0.0001)
    }

    func testDecor() {
        XCTAssertEqual(Decor.allCases.map { $0.price }, [150, 220, 300, 400, 520, 680, 850, 1_100])
        XCTAssertEqual(GardenCatalog.check(.gnome, owned: [], coins: 150), .canBuy)
        XCTAssertEqual(GardenCatalog.check(.gnome, owned: [], coins: 100), .needsCoins(50))
        XCTAssertEqual(GardenCatalog.check(.gnome, owned: [.gnome], coins: 1_000), .owned)
    }

    func testSpots() {
        XCTAssertEqual(GardenCatalog.spots.count, Neighbor.allCases.count)
        for spot in GardenCatalog.spots {
            XCTAssertTrue((0...1).contains(spot.x) && (0...1).contains(spot.y))
        }
    }

    func testMetaProgressReadsOldSaves() {
        let empty = try? JSONDecoder().decode(MetaProgress.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, MetaProgress())
        var meta = MetaProgress()
        meta.met.append(.fern)
        meta.quick = QuickOptions(size: 10, difficulty: .hard, twoPerRow: true)
        let data = try? JSONEncoder().encode(meta)
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(MetaProgress.self, from: $0) }, meta)
    }
}
