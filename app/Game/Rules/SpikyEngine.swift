import Foundation

/// The rules of the game as pure functions: no screen, no clock, no random numbers.
/// The screen plays the events it gets back and never decides a rule itself.
enum SpikyEngine {

    static func touches(n: Int, _ a: Int, _ b: Int) -> Bool {
        return abs(a / n - b / n) <= 1 && abs(a % n - b % n) <= 1
    }

    /// Cells still under fog. Fog lifts from a cell when a hedgehog lives on it or on one of its 8 touching cells.
    static func fogged(_ level: SpikyLevel, _ tables: BoardTables, isHedgehog: (Int) -> Bool) -> [Bool] {
        var out = [Bool](repeating: false, count: level.cellCount)
        for cell in level.fog {
            let lifted = isHedgehog(cell) || tables.touch[cell].contains(where: isHedgehog)
            out[cell] = !lifted
        }
        return out
    }

    static func fogged(_ level: SpikyLevel, _ tables: BoardTables, cells: [CellValue]) -> [Bool] {
        return fogged(level, tables) { cells[$0] == .hedgehog }
    }

    /// The auto pebbles: cells nobody can live in because of the hedgehogs already placed.
    /// A bed never blocks a cell that is still under fog, because that would give away its colour.
    static func blocked(_ level: SpikyLevel, _ tables: BoardTables, cells: [CellValue]) -> [Bool] {
        let n = level.n
        let count = level.cellCount
        let fog = fogged(level, tables, cells: cells)
        var row = [Int](repeating: 0, count: n)
        var col = [Int](repeating: 0, count: n)
        var bed = [Int](repeating: 0, count: n)
        var onHose = 0
        for cell in 0..<count where cells[cell] == .hedgehog {
            row[cell / n] += 1
            col[cell % n] += 1
            if level.beds[cell] >= 0 { bed[level.beds[cell]] += 1 }
            if tables.isHoseCell[cell] { onHose += 1 }
        }
        var out = [Bool](repeating: false, count: count)
        for cell in 0..<count {
            let bedID = level.beds[cell]
            if cells[cell] == .hedgehog || bedID < 0 { continue }
            let rowFull = row[cell / n] >= level.k
            let colFull = col[cell % n] >= level.k
            let bedFull = !fog[cell] && bed[bedID] >= level.k
            let hoseFull = tables.isHoseCell[cell] && onHose >= 1
            if rowFull || colFull || bedFull || hoseFull {
                out[cell] = true
            } else if tables.touch[cell].contains(where: { cells[$0] == .hedgehog }) {
                out[cell] = true
            }
        }
        return out
    }

    /// `hearts` other than 3 is only used by Quick Game, where hearts carry over from garden to garden.
    static func createState(_ level: SpikyLevel, hearts: Int = 3) -> BoardState {
        var cells = [CellValue](repeating: .empty, count: level.cellCount)
        for cell in 0..<cells.count where level.beds[cell] < 0 { cells[cell] = .pond }
        for cell in level.sleepers { cells[cell] = .hedgehog }
        return BoardState(cells: cells, hearts: hearts, maxHearts: hearts, mistakes: 0, status: .playing, revives: 0)
    }

    /// Applies one move and returns the new state and what happened. The state passed in is not changed.
    /// `safe` is true on the practice levels 1 to 5: a mistake costs no heart.
    static func apply(
        _ move: SpikyMove,
        to state: BoardState,
        level: SpikyLevel,
        tables: BoardTables,
        safe: Bool = false
    ) -> (state: BoardState, events: [SpikyEvent]) {
        var next = state
        var events: [SpikyEvent] = []

        let cell: Int
        switch move {
        case .revive:
            if next.status == .lost {
                next.status = .playing
                next.hearts = 1
                next.revives += 1
                events.append(.revive)
            }
            return (next, events)
        case .mark(let c), .unmark(let c), .toggle(let c), .place(let c):
            cell = c
        }

        guard next.status == .playing, next.cells.indices.contains(cell) else { return (next, events) }
        if next.cells[cell] == .hedgehog || next.cells[cell] == .pond { return (next, events) }

        switch move {
        case .revive:
            break
        case .toggle:
            if next.cells[cell] == .pebble {
                next.cells[cell] = .empty
                events.append(.unmark(cell))
            } else {
                next.cells[cell] = .pebble
                events.append(.mark(cell))
            }
        case .mark:
            if next.cells[cell] == .empty {
                next.cells[cell] = .pebble
                events.append(.mark(cell))
            }
        case .unmark:
            if next.cells[cell] == .pebble {
                next.cells[cell] = .empty
                events.append(.unmark(cell))
            }
        case .place:
            place(cell, in: &next, events: &events, level: level, tables: tables, safe: safe)
        }
        return (next, events)
    }

    private static func place(
        _ cell: Int,
        in state: inout BoardState,
        events: inout [SpikyEvent],
        level: SpikyLevel,
        tables: BoardTables,
        safe: Bool
    ) {
        if blocked(level, tables, cells: state.cells)[cell] {
            events.append(.refuse(cell))
            return
        }
        if !level.solution.contains(cell) {
            state.mistakes += 1
            state.cells[cell] = .pebble
            if !safe { state.hearts -= 1 }
            events.append(.ouch(cell: cell, hearts: state.hearts))
            if state.hearts <= 0 {
                state.status = .lost
                events.append(.lost)
            }
            return
        }
        let before = fogged(level, tables, cells: state.cells)
        state.cells[cell] = .hedgehog
        events.append(.place(cell))
        let after = fogged(level, tables, cells: state.cells)
        let cleared = after.indices.filter { before[$0] && !after[$0] }
        if !cleared.isEmpty { events.append(.fogLifted(cleared)) }

        let bed = level.beds[cell]
        let homes = level.solution.filter { level.beds[$0] == bed }
        if homes.allSatisfy({ state.cells[$0] == .hedgehog }) { events.append(.bedDone(bed)) }
        if level.solution.allSatisfy({ state.cells[$0] == .hedgehog }) {
            state.status = .won
            events.append(.won)
        }
    }

    /// 3 = no mistake, 2 = one, 1 = two or more, or revived.
    static func stars(_ state: BoardState) -> Int {
        return state.revives > 0 ? 1 : max(1, 3 - state.mistakes)
    }

    // MARK: Why is this spot not possible?

    enum RefusalReason: Equatable {
        case pond, touching, rowFull, columnFull, hoseTaken
        case bedFull(Int)
    }

    /// The text Bramble says when a blocked spot is tapped (strings "why.*"). Same order of checks as `why` in board.js.
    static func refusalReason(_ cell: Int, state: BoardState, level: SpikyLevel, tables: BoardTables) -> RefusalReason {
        let cells = state.cells
        let n = level.n
        if cells[cell] == .pond { return .pond }
        if tables.touch[cell].contains(where: { cells[$0] == .hedgehog }) { return .touching }
        var inRow = 0
        var inCol = 0
        for i in 0..<n {
            if cells[(cell / n) * n + i] == .hedgehog { inRow += 1 }
            if cells[i * n + cell % n] == .hedgehog { inCol += 1 }
        }
        if inRow >= level.k { return .rowFull }
        if inCol >= level.k { return .columnFull }
        if tables.isHoseCell[cell], level.hose.contains(where: { cells[$0] == .hedgehog }) { return .hoseTaken }
        return .bedFull(level.beds[cell])
    }
}
