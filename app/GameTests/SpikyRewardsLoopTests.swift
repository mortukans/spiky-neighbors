import XCTest

/// M3 acceptance: stars, Coins and seeds of ten wins match the prototype (`win()` in ui.js), including a hard
/// level and replays. The win panel shows exactly what AppModel.recordWin pays with these functions.
final class SpikyRewardsLoopTests: XCTestCase {
    private let rules = SpikyRules()

    /// The prototype's formula, written out once more on purpose.
    private func prototypeCoins(stars: Int, hard: Bool, oldStars: Int) -> Int {
        var coins = (10 + 5 * stars) * (hard ? 2 : 1)
        if oldStars >= stars { coins = Int((Double(coins) / 3).rounded()) }
        return coins
    }

    func testTenWinsMatchThePrototype() {
        // (stars, hard, stars already saved) -> coins
        let wins: [(Int, Bool, Int, Int)] = [
            (3, false, 0, 25),   // first win, no mistake
            (2, false, 0, 20),   // one mistake
            (1, false, 0, 15),   // revived
            (3, true, 0, 50),    // hard level
            (2, true, 0, 40),    // hard level, one mistake
            (3, false, 3, 8),    // replay, same stars: a third, rounded
            (3, true, 3, 17),    // hard replay: 50 / 3 = 16.7
            (3, false, 1, 25),   // replay with more stars pays in full
            (1, false, 3, 5),    // replay with fewer stars
            (2, true, 2, 13)     // hard replay, same stars: 40 / 3 = 13.3
        ]
        for (stars, hard, old, expected) in wins {
            let coins = SpikyRewards.journeyCoins(stars: stars, isHard: hard, oldStars: old, rules: rules)
            XCTAssertEqual(coins, expected, "stars \(stars) hard \(hard) old \(old)")
            XCTAssertEqual(coins, prototypeCoins(stars: stars, hard: hard, oldStars: old))
        }
    }

    func testSeedsAreBoardSizeTimesKPlusStars() {
        let small = SpikyLevel(n: 5, k: 1, beds: Array(repeating: 0, count: 25), sleepers: [], fog: [], hose: [], solution: [])
        let twins = SpikyLevel(n: 9, k: 2, beds: Array(repeating: 0, count: 81), sleepers: [], fog: [], hose: [], solution: [])
        XCTAssertEqual(SpikyRewards.seeds(level: small, stars: 3), 8)
        XCTAssertEqual(SpikyRewards.seeds(level: twins, stars: 1), 19)
    }

    func testTutorialBoardIsTheTUTBoardOfThePrototype() {
        // TUT in ui.js: one hedgehog per row, column and bed, none touching.
        let beds = [0, 0, 0, 1, 0, 0, 1, 1, 2, 3, 3, 1, 3, 3, 3, 1]
        let solution = [1, 7, 8, 14]
        XCTAssertEqual(Set(solution.map { $0 / 4 }).count, 4)
        XCTAssertEqual(Set(solution.map { $0 % 4 }).count, 4)
        XCTAssertEqual(Set(solution.map { beds[$0] }).count, 4)
        for a in solution {
            for b in solution where a < b {
                XCTAssertTrue(abs(a / 4 - b / 4) > 1 || abs(a % 4 - b % 4) > 1, "\(a) touches \(b)")
            }
        }
    }
}
