import Foundation

/// The logic solver, which is also the brain behind the hints.
/// It works only with what the player can see and always takes the easiest step there is. It never guesses.
enum SpikySolver {

    enum UnitKind: String {
        case row, col, bed, hose
    }

    /// A row, column, bed or the hose that still misses hedgehogs.
    struct Unit: Equatable {
        let kind: UnitKind
        let id: Int
        /// Hedgehogs still missing.
        let need: Int
        /// Every spot that could serve it. For a bed this includes fogged cells the bed could reach.
        let possible: [Int]
        /// Spots that certainly belong to it.
        let certain: [Int]
    }

    struct Step: Equatable {
        enum Kind: Equatable {
            case technique(Technique)
            /// A pebble of the player lies on a solution cell.
            case fix
            /// Auto pebbles are off and a hedgehog still has free cells around it.
            case space
        }

        let kind: Kind
        /// Hedgehogs that must live here.
        var place: [Int] = []
        /// Cells where nobody can live.
        var out: [Int] = []
        /// The units that give the reason.
        var from: [Unit] = []
        /// The units the conclusion is about.
        var to: [Unit] = []
        /// The cells to outline in white.
        var cells: [Int] = []

        var technique: Technique? {
            if case .technique(let value) = kind { return value }
            return nil
        }
    }

    struct Result {
        var solved: Bool
        var steps: [Step]
        var score: Int
        /// Raw value of the hardest technique used, -1 for none.
        var top: Int
        /// Placements in logical order. Sniff takes the first one that is not on the board yet.
        var order: [Int]
        /// Number of cells that are decided.
        var known: Int
        /// Cells still undecided.
        var open: [Int]
    }

    private struct View {
        let free: [Bool]
        let fog: [Bool]
        let units: [Unit]
    }

    // MARK: What the player can see

    private static func view(_ level: SpikyLevel, _ tables: BoardTables, hedgehogs: [Bool], outs: [Bool]) -> View {
        let n = level.n
        let count = level.cellCount
        let fog = SpikyEngine.fogged(level, tables) { hedgehogs[$0] }
        var free = [Bool](repeating: false, count: count)
        var rowNeed = [Int](repeating: level.k, count: n)
        var colNeed = [Int](repeating: level.k, count: n)
        var bedNeed = [Int](repeating: level.k, count: n)
        var hoseNeed = level.hasHose ? 1 : 0
        for cell in 0..<count where hedgehogs[cell] {
            rowNeed[cell / n] -= 1
            colNeed[cell % n] -= 1
            if level.beds[cell] >= 0 { bedNeed[level.beds[cell]] -= 1 }
            if tables.isHoseCell[cell] { hoseNeed -= 1 }
        }
        for cell in 0..<count {
            let bed = level.beds[cell]
            if hedgehogs[cell] || outs[cell] || bed < 0 { continue }
            if rowNeed[cell / n] <= 0 || colNeed[cell % n] <= 0 { continue }
            if !fog[cell] && bedNeed[bed] <= 0 { continue }
            if tables.isHoseCell[cell] && hoseNeed <= 0 { continue }
            free[cell] = !tables.touch[cell].contains { hedgehogs[$0] }
        }

        var units: [Unit] = []
        for i in 0..<n where rowNeed[i] > 0 {
            let spots = tables.rows[i].filter { free[$0] }
            units.append(Unit(kind: .row, id: i, need: rowNeed[i], possible: spots, certain: spots))
        }
        for i in 0..<n where colNeed[i] > 0 {
            let spots = tables.cols[i].filter { free[$0] }
            units.append(Unit(kind: .col, id: i, need: colNeed[i], possible: spots, certain: spots))
        }
        let reach: [Int] = level.hasFog ? fogReach(level, tables, fog: fog) : []
        for i in 0..<n where bedNeed[i] > 0 {
            let certain = tables.beds[i].filter { free[$0] && !fog[$0] }
            var possible = certain
            if !reach.isEmpty {
                for cell in level.fog where fog[cell] && free[cell] && (reach[cell] & (1 << i)) != 0 {
                    possible.append(cell)
                }
            }
            units.append(Unit(kind: .bed, id: i, need: bedNeed[i], possible: possible, certain: certain))
        }
        if level.hasHose && hoseNeed > 0 {
            let spots = level.hose.filter { free[$0] }
            units.append(Unit(kind: .hose, id: 0, need: 1, possible: spots, certain: spots))
        }
        return View(free: free, fog: fog, units: units)
    }

    /// For each fogged cell, a bit mask of the beds that could stretch into it. Beds are always in one piece.
    private static func fogReach(_ level: SpikyLevel, _ tables: BoardTables, fog: [Bool]) -> [Int] {
        var mask = [Int](repeating: 0, count: level.cellCount)
        for cell in level.fog where fog[cell] {
            for side in tables.orth[cell] where !fog[side] && level.beds[side] >= 0 {
                mask[cell] |= 1 << level.beds[side]
            }
        }
        var changed = true
        while changed {
            changed = false
            for cell in level.fog where fog[cell] {
                for side in tables.orth[cell] where fog[side] {
                    let joined = mask[cell] | mask[side]
                    if joined != mask[cell] {
                        mask[cell] = joined
                        changed = true
                    }
                }
            }
        }
        return mask
    }

    /// Can `need` hedgehogs (1 or 2) still fit in these cells without touching?
    private static func fits(n: Int, _ cells: [Int], need: Int) -> Bool {
        if need <= 0 { return true }
        if cells.count < need { return false }
        if need == 1 { return true }
        for i in 0..<cells.count {
            for j in (i + 1)..<max(i + 1, cells.count) where !SpikyEngine.touches(n: n, cells[i], cells[j]) {
                return true
            }
        }
        return false
    }

    private static func contains(_ unit: Unit, _ cell: Int, level: SpikyLevel, tables: BoardTables, fog: [Bool]) -> Bool {
        switch unit.kind {
        case .row: return cell / level.n == unit.id
        case .col: return cell % level.n == unit.id
        case .hose: return tables.isHoseCell[cell]
        case .bed: return level.beds[cell] == unit.id && !fog[cell]
        }
    }

    // MARK: The next logical step

    /// The easiest next step, or nil. `limit` is the hardest technique allowed.
    static func nextStep(
        _ level: SpikyLevel,
        _ tables: BoardTables,
        hedgehogs: [Bool],
        outs: [Bool],
        limit: Technique = .triple
    ) -> Step? {
        let seen = view(level, tables, hedgehogs: hedgehogs, outs: outs)
        let units = seen.units
        let n = level.n

        // 1 single: as many free spots as hedgehogs missing
        var best: Unit?
        for unit in units where unit.possible.count == unit.need {
            if let current = best, unit.possible.count >= current.possible.count { continue }
            best = unit
            if unit.kind == .bed { break }
        }
        if let unit = best {
            return Step(kind: .technique(.single), place: unit.possible, from: [unit], cells: unit.possible)
        }
        if limit < .confine { return nil }

        // 2 confine: every free spot of A lies inside B and both miss the same number, so the rest of B is out
        for bedsFirst in [true, false] {
            for a in units where (a.kind == .bed) == bedsFirst {
                if a.possible.count >= n * 2 { continue }
                for b in units {
                    if a.kind == b.kind || a.need != b.need { continue }
                    if b.certain.count <= a.possible.count { continue }
                    let inside = a.possible.allSatisfy { contains(b, $0, level: level, tables: tables, fog: seen.fog) }
                    if !inside { continue }
                    let keep = CellMask(a.possible)
                    let out = b.certain.filter { !keep.contains($0) }
                    if !out.isEmpty {
                        return Step(kind: .technique(.confine), out: out, from: [a], to: [b], cells: a.possible)
                    }
                }
            }
        }
        if limit < .squeeze { return nil }

        // 3 squeeze (two per bed): without this spot the unit could not fit its hedgehogs any more
        for unit in units where unit.need >= 2 {
            for cell in unit.possible where !fits(n: n, unit.possible.filter({ $0 != cell }), need: unit.need) {
                return Step(kind: .technique(.squeeze), place: [cell], from: [unit], cells: unit.possible)
            }
        }
        if limit < .crowd { return nil }

        // 4 crowd: a hedgehog here would leave some unit without enough room
        let breaks = crowdTable(level, tables, seen)
        var bestIndex = -1
        for i in units.indices where !breaks[i].isEmpty {
            if bestIndex < 0 || units[i].possible.count < units[bestIndex].possible.count { bestIndex = i }
        }
        if bestIndex >= 0 {
            let unit = units[bestIndex]
            return Step(kind: .technique(.crowd), out: breaks[bestIndex], from: [unit], cells: unit.possible)
        }
        if limit < .pair { return nil }

        // 5 and 6 groups: m units of one kind only have free spots inside m units of another kind
        if let step = group(level, units, size: 2) { return step }
        if limit < .triple { return nil }
        return group(level, units, size: 3)
    }

    /// For every unit: the free cells that would leave it without enough room.
    private static func crowdTable(_ level: SpikyLevel, _ tables: BoardTables, _ seen: View) -> [[Int]] {
        let units = seen.units
        let possible = units.map { CellMask($0.possible) }
        let certain = units.map { CellMask($0.certain) }
        var result = [[Int]](repeating: [], count: units.count)
        for cell in 0..<level.cellCount where seen.free[cell] {
            var gone = CellMask(tables.touch[cell])
            gone.insert(cell)
            for i in units.indices where units[i].need == 1 && certain[i].contains(cell) {
                gone.formUnion(certain[i])
            }
            for i in units.indices {
                let need = units[i].need - (possible[i].contains(cell) ? 1 : 0)
                if need <= 0 { continue }
                if need == 1 {
                    if possible[i].isSubset(of: gone) { result[i].append(cell) }
                } else {
                    let left = units[i].possible.filter { !gone.contains($0) }
                    if !fits(n: level.n, left, need: need) { result[i].append(cell) }
                }
            }
        }
        return result
    }

    private static func group(_ level: SpikyLevel, _ units: [Unit], size: Int) -> Step? {
        let kinds: [(UnitKind, UnitKind)] = [(.bed, .row), (.bed, .col), (.row, .bed), (.col, .bed)]
        for (kindA, kindB) in kinds {
            let groupA = units.filter { $0.kind == kindA }
            let groupB = units.filter { $0.kind == kindB }
            var owner = [Int](repeating: -1, count: level.cellCount)
            for (index, unit) in groupB.enumerated() {
                for cell in unit.certain { owner[cell] = index }
            }
            // One bit per unit of B that A's free spots lie in, or -1 when a spot belongs to none of them.
            let masks: [Int] = groupA.map { unit in
                var mask = 0
                for cell in unit.possible {
                    if owner[cell] < 0 { return -1 }
                    mask |= 1 << owner[cell]
                }
                return mask
            }
            let candidates = groupA.indices.filter { masks[$0] >= 0 && masks[$0].nonzeroBitCount <= size }
            if let step = pick(level, groupA, groupB, masks, candidates, size: size, start: 0, chosen: [], mask: 0) {
                return step
            }
        }
        return nil
    }

    private static func pick(
        _ level: SpikyLevel,
        _ groupA: [Unit],
        _ groupB: [Unit],
        _ masks: [Int],
        _ candidates: [Int],
        size: Int,
        start: Int,
        chosen: [Int],
        mask: Int
    ) -> Step? {
        if chosen.count == size {
            if mask.nonzeroBitCount != size { return nil }
            let from = chosen.map { groupA[$0] }
            let to = groupB.indices.filter { (mask >> $0) & 1 == 1 }.map { groupB[$0] }
            let needA = from.reduce(0) { $0 + $1.need }
            let needB = to.reduce(0) { $0 + $1.need }
            if needA != needB { return nil }
            let cells = from.flatMap { $0.possible }
            let keep = CellMask(cells)
            let out = to.flatMap { $0.certain }.filter { !keep.contains($0) }
            if out.isEmpty { return nil }
            return Step(kind: .technique(size == 2 ? .pair : .triple), out: out, from: from, to: to, cells: cells)
        }
        var index = start
        while index < candidates.count {
            let joined = mask | masks[candidates[index]]
            if joined.nonzeroBitCount <= size {
                let next = chosen + [candidates[index]]
                if let step = pick(level, groupA, groupB, masks, candidates, size: size, start: index + 1, chosen: next, mask: joined) {
                    return step
                }
            }
            index += 1
        }
        return nil
    }

    // MARK: Whole board

    static func solve(_ level: SpikyLevel, _ tables: BoardTables, limit: Technique = .triple) -> Result {
        let count = level.cellCount
        var hedgehogs = [Bool](repeating: false, count: count)
        var outs = [Bool](repeating: false, count: count)
        for cell in level.sleepers { hedgehogs[cell] = true }
        var steps: [Step] = []
        var order: [Int] = []
        var score = 0
        var top = -1
        var left = level.n * level.k - level.sleepers.count
        var guardCount = 0

        while left > 0 && guardCount < 400 {
            guardCount += 1
            guard let step = nextStep(level, tables, hedgehogs: hedgehogs, outs: outs, limit: limit),
                  let technique = step.technique else { break }
            if !step.place.isEmpty {
                var bad = false
                for cell in step.place {
                    if hedgehogs[cell] {
                        bad = true
                        continue
                    }
                    hedgehogs[cell] = true
                    order.append(cell)
                    left -= 1
                }
                if bad { break }
            } else {
                for cell in step.out { outs[cell] = true }
            }
            steps.append(step)
            score += technique.weight * (step.place.isEmpty ? 1 : step.place.count)
            top = max(top, technique.rawValue)
        }

        var open: [Int] = []
        if left > 0 {
            let seen = view(level, tables, hedgehogs: hedgehogs, outs: outs)
            open = (0..<count).filter { seen.free[$0] }
        }
        return Result(solved: left == 0, steps: steps, score: score, top: top, order: order, known: count - open.count, open: open)
    }

    // MARK: Hint

    /// What to tell the player now. A wrong pebble comes first and is free of charge.
    static func hint(_ level: SpikyLevel, _ tables: BoardTables, state: BoardState, autoPebbles: Bool) -> Step? {
        let count = level.cellCount
        var hedgehogs = [Bool](repeating: false, count: count)
        var outs = [Bool](repeating: false, count: count)
        var wrong: Int?
        for cell in 0..<count {
            switch state.cells[cell] {
            case .hedgehog:
                hedgehogs[cell] = true
            case .pebble:
                if level.solution.contains(cell) {
                    if wrong == nil { wrong = cell }
                } else {
                    outs[cell] = true
                }
            case .empty, .pond:
                break
            }
        }
        if let cell = wrong {
            return Step(kind: .fix, cells: [cell])
        }
        if !autoPebbles {
            let taken = SpikyEngine.blocked(level, tables, cells: state.cells)
            for home in 0..<count where hedgehogs[home] {
                let near = tables.touch[home].filter { taken[$0] && !outs[$0] && level.beds[$0] >= 0 }
                if !near.isEmpty { return Step(kind: .space, out: near, cells: [home]) }
            }
        }
        return nextStep(level, tables, hedgehogs: hedgehogs, outs: outs)
    }

    /// Bramble's nose: the next hedgehog in logical order that is not on the board yet.
    static func sniff(_ level: SpikyLevel, _ tables: BoardTables, state: BoardState) -> Int? {
        return solve(level, tables).order.first { state.cells[$0] != .hedgehog }
    }
}
