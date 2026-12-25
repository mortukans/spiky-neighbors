import XCTest
@testable import SpikyNeighbors

/// The owner's rule of 26 December 2026, played through the real AdDirector with pretended ads.
@MainActor
final class AdDirectorTests: XCTestCase {
    private var ads: MockAdsManager!
    private var save: SaveStore!
    private var director: AdDirector!

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        save = SaveStore(folder: folder)
        ads = MockAdsManager()
        ads.adSeconds = 0
        director = makeDirector(try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
    }

    private func makeDirector(_ defaults: UserDefaults) -> AdDirector {
        let analytics = ConsoleAnalytics()
        let config = RemoteConfig(hostedURL: nil)
        // The levels of this test take no time, so the gap in seconds must not hide the count.
        return AdDirector(
            ads: ads, store: Store(productPrefix: "test.ads", analytics: analytics), config: config, save: save,
            analytics: analytics, defaults: defaults, clock: { [unowned self] in self.now })
    }

    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    private func win(_ level: Int) async -> Bool {
        director.notePlay()
        now.addTimeInterval(61)
        save.update { $0.highestLevelFinished = max(level, $0.highestLevelFinished) }
        return await director.levelEnded(.levelWon, level: level)
    }

    func testLevels1To62() async {
        var seen: [Int] = []
        for level in 1...62 {
            let shown = await win(level)
            if shown { seen.append(level) }
        }
        XCTAssertEqual(seen, [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 53, 56, 59, 62])
    }

    func testLostLevelsShowNothingAndDoNotCount() async {
        for level in 1...4 { _ = await win(level) }
        for _ in 1...10 {
            director.notePlay()
            now.addTimeInterval(61)
            let shown = await director.levelEnded(.levelFailed, level: 5)
            XCTAssertFalse(shown)
        }
        let shown = await win(5)
        XCTAssertTrue(shown)
    }

    func testAnAdThatWasNotThereComesWithTheNextWin() async {
        for level in 1...4 { _ = await win(level) }
        ads.isAdAvailable = false
        let without = await win(5)
        XCTAssertFalse(without)
        ads.isAdAvailable = true
        let with = await win(6)
        XCTAssertTrue(with)
        let next = await win(7)
        XCTAssertFalse(next)
    }

    func testQuickGameGardensCountAndTheAdWaitsForTheEndOfTheRun() async {
        save.update { $0.highestLevelFinished = 20 }
        for _ in 1...4 { director.noteLevelWon() }
        now.addTimeInterval(61)
        let early = await director.levelEnded(.endlessGameOver, level: nil)
        XCTAssertFalse(early)
        director.noteLevelWon()
        let shown = await director.levelEnded(.endlessGameOver, level: nil)
        XCTAssertTrue(shown)
    }

    func testTheCountSurvivesARelaunch() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        director = makeDirector(defaults)
        for level in 1...4 { _ = await win(level) }
        director = makeDirector(defaults)
        let shown = await win(5)
        XCTAssertTrue(shown)
    }
}
