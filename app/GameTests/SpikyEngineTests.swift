import XCTest

// Add these files to the unit test target together with Game/Rules and GameKitLite/Sources/Core,
// and copy levels.json, test-vectors.json and test-vectors-extra.json into the test target's resources.
// The JSON files were written by the JavaScript engine of the prototype. If a test fails, the port is wrong, not the file.

private final class BundleMarker {}

private enum Fixture {
    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: BundleMarker.self)
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw NSError(domain: "Fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name).json is not in the test bundle"])
        }
        return try Data(contentsOf: url)
    }

    static func levels() throws -> [LevelRecord] {
        return try LevelStore<LevelRecord>(data: try data("levels")).levels
    }

    static func vectors() throws -> Vectors {
        return try JSONDecoder().decode(Vectors.self, from: try data("test-vectors"))
    }

    static func extra() throws -> ExtraVectors {
        return try JSONDecoder().decode(ExtraVectors.self, from: try data("test-vectors-extra"))
    }
}

// MARK: - Shape of the files

private struct EventCase: Decodable {
    let e: String
    let c: Int?
    let hearts: Int?
    let bed: Int?
    let cells: [Int]?

    var event: SpikyEvent? {
        switch e {
        case "mark": return c.map { SpikyEvent.mark($0) }
        case "unmark": return c.map { SpikyEvent.unmark($0) }
        case "refuse": return c.map { SpikyEvent.refuse($0) }
        case "place": return c.map { SpikyEvent.place($0) }
        case "ouch":
            guard let cell = c, let left = hearts else { return nil }
            return .ouch(cell: cell, hearts: left)
        case "bed": return bed.map { SpikyEvent.bedDone($0) }
        case "fog": return cells.map { SpikyEvent.fogLifted($0) }
        case "lost": return .lost
        case "won": return .won
        case "revive": return .revive
        default: return nil
        }
    }
}

private struct StateCase: Decodable {
    let cells: String
    let hearts: Int
    let mistakes: Int
    let status: String
    let revives: Int

    func state() throws -> BoardState {
        return BoardState(
            cells: try cellValues(cells),
            hearts: hearts,
            maxHearts: 3,
            mistakes: mistakes,
            status: try XCTUnwrap(BoardState.Status(rawValue: status)),
            revives: revives
        )
    }
}

private func cellValues(_ text: String) throws -> [CellValue] {
    return try text.map { letter in
        let number = try XCTUnwrap(letter.wholeNumberValue)
        return try XCTUnwrap(CellValue(rawValue: number))
    }
}

private struct MoveCase: Decodable {
    let t: String
    let c: Int?

    func move() throws -> SpikyMove {
        if t == "revive" { return .revive }
        let cell = try XCTUnwrap(c)
        switch t {
        case "mark": return .mark(cell)
        case "unmark": return .unmark(cell)
        case "toggle": return .toggle(cell)
        default: return .place(cell)
        }
    }
}

private struct StepCase: Decodable {
    let tech: String
    let place: [Int]?
    let out: [Int]?
    let from: [String]
    let to: [String]
}

private struct HintCase: Decodable {
    let tech: String
    let place: [Int]
    let out: [Int]
    let from: [String]
    let to: [String]
    let cells: [Int]
}

private struct Vectors: Decodable {
    struct Move: Decodable {
        let level: Int
        let state: StateCase
        let move: MoveCase
        let expected: StateCase
        let events: [EventCase]
        let blockedAfter: [Int]
    }

    struct Solution: Decodable {
        let level: Int
        let moves: [MoveCase]
        let steps: [StepCase]
        let score: Int
    }

    struct Rng: Decodable {
        let seed: UInt32
        let first10: [Double]
    }

    struct Generated: Decodable {
        struct Spec: Decodable {
            let n: Int
            let k: Int
            let top: Int
            let pond: Int
        }

        let spec: Spec
        let seed: UInt32
        let level: PackedLevel
    }

    let moves: [Move]
    let solutions: [Solution]
    let rng: Rng
    let generator: Generated
}

private struct ExtraVectors: Decodable {
    struct Game: Decodable {
        struct Step: Decodable {
            let c: Int
            let events: [EventCase]
            let cells: String
            let blocked: [Int]
        }

        let level: Int
        let start: String
        let steps: [Step]
        let stars: Int
        let status: String
    }

    struct Hints: Decodable {
        struct Item: Decodable {
            let cells: String
            let auto: Bool
            let hint: HintCase?
        }

        let level: Int
        let list: [Item]
    }

    struct Board: Decodable {
        struct Spec: Decodable {
            let n: Int
            let k: Int
            let top: Int
            let sleep: Int
            let pond: Int
            let fog: Int
            let hose: Int
        }

        let name: String
        let seed: UInt32
        let spec: Spec
        let score: Int
        let level: PackedLevel
    }

    let games: [Game]
    let hints: [Hints]
    let boards: [Board]
}

private func names(_ units: [SpikySolver.Unit]) -> [String] {
    return units.map { "\($0.kind.rawValue)\($0.id)" }
}

private func indices(_ flags: [Bool]) -> [Int] {
    return flags.indices.filter { flags[$0] }
}

// MARK: - Tests

final class SpikyEngineTests: XCTestCase {

    func testLevelFile() throws {
        let records = try Fixture.levels()
        XCTAssertEqual(records.count, 300)
        for (index, record) in records.enumerated() {
            XCTAssertEqual(record.id, index + 1)
            XCTAssertEqual(record.chapter, index / 50 + 1)
            XCTAssertEqual(record.level.solution.count, record.level.n * record.level.k)
            XCTAssertEqual(record.isHard, record.id % 10 == 0, "level \(record.id)")
        }
    }

    func testMoves() throws {
        let records = try Fixture.levels()
        for (index, item) in try Fixture.vectors().moves.enumerated() {
            let level = records[item.level - 1].level
            let tables = BoardTables(level)
            let result = SpikyEngine.apply(try item.move.move(), to: try item.state.state(), level: level, tables: tables)
            XCTAssertEqual(result.state, try item.expected.state(), "move \(index), level \(item.level)")
            XCTAssertEqual(result.events, item.events.compactMap { $0.event }, "move \(index), level \(item.level)")
            XCTAssertEqual(result.events.count, item.events.count, "move \(index): unknown event")
            XCTAssertEqual(indices(SpikyEngine.blocked(level, tables, cells: result.state.cells)), item.blockedAfter, "auto pebbles \(index)")
        }
    }

    func testWholeGames() throws {
        let records = try Fixture.levels()
        for game in try Fixture.extra().games {
            let level = records[game.level - 1].level
            let tables = BoardTables(level)
            var state = SpikyEngine.createState(level)
            XCTAssertEqual(state.cells, try cellValues(game.start))
            for step in game.steps {
                let result = SpikyEngine.apply(.place(step.c), to: state, level: level, tables: tables)
                state = result.state
                XCTAssertEqual(result.events, step.events.compactMap { $0.event }, "level \(game.level), cell \(step.c)")
                XCTAssertEqual(state.cells, try cellValues(step.cells))
                XCTAssertEqual(indices(SpikyEngine.blocked(level, tables, cells: state.cells)), step.blocked)
            }
            XCTAssertEqual(state.status.rawValue, game.status)
            XCTAssertEqual(SpikyEngine.stars(state), game.stars)
        }
    }

    func testSolverSteps() throws {
        let records = try Fixture.levels()
        for solution in try Fixture.vectors().solutions {
            let level = records[solution.level - 1].level
            let result = SpikySolver.solve(level, BoardTables(level))
            XCTAssertTrue(result.solved)
            XCTAssertEqual(result.score, solution.score, "level \(solution.level)")
            XCTAssertEqual(result.order, solution.moves.compactMap { $0.c }, "level \(solution.level)")
            XCTAssertEqual(result.steps.count, solution.steps.count, "level \(solution.level)")
            for (index, pair) in zip(result.steps, solution.steps).enumerated() {
                let place = "level \(solution.level), step \(index)"
                XCTAssertEqual(pair.0.technique?.name, pair.1.tech, place)
                XCTAssertEqual(pair.0.place, pair.1.place ?? [], place)
                XCTAssertEqual(pair.0.out, pair.1.out ?? [], place)
                XCTAssertEqual(names(pair.0.from), pair.1.from, place)
                XCTAssertEqual(names(pair.0.to), pair.1.to, place)
            }
        }
    }

    func testEveryLevelIsSolvedByLogic() throws {
        for record in try Fixture.levels() {
            let result = SpikySolver.solve(record.level, BoardTables(record.level))
            XCTAssertTrue(result.solved, "level \(record.id)")
            XCTAssertEqual(result.score, record.score, "level \(record.id)")
        }
    }

    func testHints() throws {
        let records = try Fixture.levels()
        for group in try Fixture.extra().hints {
            let level = records[group.level - 1].level
            let tables = BoardTables(level)
            for (index, item) in group.list.enumerated() {
                var state = SpikyEngine.createState(level)
                state.cells = try cellValues(item.cells)
                let step = SpikySolver.hint(level, tables, state: state, autoPebbles: item.auto)
                let place = "level \(group.level), hint \(index)"
                guard let expected = item.hint else {
                    XCTAssertNil(step, place)
                    continue
                }
                let found = try XCTUnwrap(step, place)
                switch found.kind {
                case .fix:
                    XCTAssertEqual(expected.tech, "fix", place)
                    XCTAssertEqual(found.cells, expected.cells, place)
                case .space:
                    XCTAssertEqual(expected.tech, "space", place)
                    XCTAssertEqual(found.out, expected.out, place)
                case .technique(let technique):
                    XCTAssertEqual(technique.name, expected.tech, place)
                    XCTAssertEqual(found.place, expected.place, place)
                    XCTAssertEqual(found.out, expected.out, place)
                    XCTAssertEqual(names(found.from), expected.from, place)
                    XCTAssertEqual(names(found.to), expected.to, place)
                    XCTAssertEqual(found.cells, expected.cells, place)
                }
            }
        }
    }

    func testRandomNumbers() throws {
        let expected = try Fixture.vectors().rng
        var random = SeededRandom(seed: expected.seed)
        for value in expected.first10 {
            XCTAssertEqual(random.nextDouble(), value, accuracy: 1e-12)
        }
    }

    /// The daily garden is the same for everybody only if these boards are identical, cell by cell.
    func testGeneratedBoards() throws {
        let first = try Fixture.vectors().generator
        let limit = try XCTUnwrap(Technique(rawValue: first.spec.top))
        let spec = BoardSpec(n: first.spec.n, k: first.spec.k, ponds: first.spec.pond, limit: limit)
        var random = SeededRandom(seed: first.seed)
        let made = try XCTUnwrap(SpikyGenerator.generate(spec, random: &random))
        XCTAssertEqual(PackedLevel(made), first.level)

        for board in try Fixture.extra().boards {
            let top = try XCTUnwrap(Technique(rawValue: board.spec.top))
            let wanted = BoardSpec(
                n: board.spec.n, k: board.spec.k, sleepers: board.spec.sleep, ponds: board.spec.pond,
                fog: board.spec.fog, hose: board.spec.hose, limit: top
            )
            let level = try XCTUnwrap(SpikyGenerator.make(wanted, seed: board.seed), board.name)
            XCTAssertEqual(PackedLevel(level), board.level, "\(board.name), seed \(board.seed)")
            XCTAssertEqual(level.score, board.score, board.name)
        }
    }

    func testRewards() {
        let rules = SpikyRules()
        XCTAssertEqual(SpikyRewards.journeyCoins(stars: 3, isHard: false, oldStars: 0, rules: rules), 25)
        XCTAssertEqual(SpikyRewards.journeyCoins(stars: 3, isHard: true, oldStars: 0, rules: rules), 50)
        XCTAssertEqual(SpikyRewards.journeyCoins(stars: 3, isHard: false, oldStars: 3, rules: rules), 8)
        XCTAssertEqual(SpikyRewards.quickCoins(garden: 4, rules: rules), 16)
        XCTAssertEqual(SpikyRewards.quickHearts(after: 3, hearts: 3, rules: rules), 3)
        XCTAssertEqual(SpikyRewards.quickHearts(after: 3, hearts: 1, rules: rules), 2)
        XCTAssertEqual(Neighbor.movedIn(seeds: 140, hasPass: false).count, 5)
        XCTAssertEqual(Neighbor.next(seeds: 140), .snooze)
    }
}
