import XCTest

/// What is kept of half-finished boards (R01 B-005, B-011, B-012, B-013).
final class SavedBoardTests: XCTestCase {
    private let level = SpikyLevel(
        n: 4, k: 1, beds: [0, 0, 0, 1, 0, 0, 1, 1, 2, 3, 3, 1, 3, 3, 3, 1], sleepers: [], fog: [], hose: [], solution: [1, 7, 8, 14])

    private func board(_ target: PlayTarget, hedgehogs: [Int] = []) -> SavedBoard {
        var state = SpikyEngine.createState(level, hearts: 2)
        for cell in hedgehogs { state.cells[cell] = .hedgehog }
        return SavedBoard(target: target, level: level, state: state)
    }

    private func copy(_ progress: SpikyProgress) throws -> SpikyProgress {
        return try JSONDecoder().decode(SpikyProgress.self, from: JSONEncoder().encode(progress))
    }

    func testOldSaveWithOneBoardStillOpensIt() throws {
        let old = board(.journey(level: 45), hedgehogs: [1, 7])
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old))
        let data = try JSONSerialization.data(withJSONObject: ["seeds": 300, "sniffs": 1, "openBoard": object])
        let progress = try JSONDecoder().decode(SpikyProgress.self, from: data)
        XCTAssertEqual(progress.seeds, 300)
        XCTAssertEqual(progress.boards, [old])
        XCTAssertTrue(progress.boards[0].belongs(to: .journey(level: 45)))
        // And after the first save in the new form.
        XCTAssertEqual(try copy(progress).boards, [old])
    }

    func testSixJourneyBoardsKeepTheLastFive() throws {
        var progress = SpikyProgress()
        progress.keep(board(.daily(seed: 20_261_223)))
        for number in 1...6 { progress.keep(board(.journey(level: number))) }
        let kept = try copy(progress).boards
        XCTAssertEqual(kept.filter { $0.kind == .journey }.map { $0.number }, [2, 3, 4, 5, 6])
        XCTAssertEqual(kept.filter { $0.kind == .daily }.count, 1, "the Daily Garden is not pushed out by levels")
        // Playing level 3 again moves it to the end and adds none.
        progress.keep(board(.journey(level: 3), hedgehogs: [1]))
        XCTAssertEqual(progress.boards.filter { $0.kind == .journey }.map { $0.number }, [2, 4, 5, 6, 3])
        XCTAssertEqual(progress.openBoard?.number, 3)
    }

    func testQuickGameBoardKeepsKeepGoing() throws {
        var run = QuickRun(size: 5, difficulty: .hard, garden: 2, hearts: 1, seed: 77)
        run.keepGoingUsed = 1
        var progress = SpikyProgress()
        progress.keep(board(.quick(run)))
        let saved = try XCTUnwrap(copy(progress).boards.first)
        XCTAssertEqual(saved.keepGoingUsed, 1)
        XCTAssertEqual(saved.difficulty, .hard)
        XCTAssertEqual(saved.garden, 2)
    }

    func testRunBetweenTwoGardensIsKeptUntilTheNextGardenOpens() throws {
        var progress = SpikyProgress()
        progress.nextRun = QuickRun(size: 5, difficulty: .easy, garden: 3, hearts: 2, seed: 9)
        progress = try copy(progress)
        XCTAssertEqual(progress.nextRun?.garden, 3)
        XCTAssertEqual(progress.nextRun?.hearts, 2)
        progress.keep(board(.journey(level: 8)))
        XCTAssertNotNil(progress.nextRun, "a journey level does not end the run")
        progress.keep(board(.quick(QuickRun(size: 5, difficulty: .easy, garden: 3, hearts: 2, seed: 9))))
        XCTAssertNil(progress.nextRun)
    }

    func testOpenHintIsRemembered() throws {
        var saved = board(.journey(level: 12))
        saved.hasOpenHint = true
        var progress = SpikyProgress()
        progress.keep(saved)
        XCTAssertEqual(try copy(progress).openBoard?.hasOpenHint, true)
    }
}
