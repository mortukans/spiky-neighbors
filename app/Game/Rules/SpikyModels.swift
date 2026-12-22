import Foundation

// Port of 03_PLAYABLE_PROTOTYPE/src/engine.js. Same names, same order, same results.
// A cell number is row * n + column, from the top left, starting at 0.

enum CellValue: Int, Codable, Equatable {
    case empty = 0
    case pebble = 1
    case hedgehog = 2
    case pond = 4
}

/// One garden. `beds` holds the bed number of every cell, -1 for a pond.
struct SpikyLevel: Equatable {
    var n: Int
    /// Hedgehogs per row, column and bed: 1, or 2 on "two by two" boards.
    var k: Int
    var beds: [Int]
    var sleepers: [Int]
    var fog: [Int]
    /// Cells of the hose in order from the tap to the nozzle.
    var hose: [Int]
    /// The only solution, sorted.
    var solution: [Int]
    /// Filled in by the generator.
    var score: Int = 0
    var topTechnique: Int = -1

    var cellCount: Int { return n * n }
    var hasHose: Bool { return !hose.isEmpty }
    var hasFog: Bool { return !fog.isEmpty }
}

struct BoardState: Equatable {
    enum Status: String, Codable {
        case playing, won, lost
    }

    var cells: [CellValue]
    var hearts: Int
    var maxHearts: Int
    var mistakes: Int
    var status: Status
    var revives: Int
}

enum SpikyMove: Equatable {
    case mark(Int)
    case unmark(Int)
    case toggle(Int)
    case place(Int)
    case revive
}

enum SpikyEvent: Equatable {
    case mark(Int)
    case unmark(Int)
    /// The spot is visibly blocked: a friendly shake, no heart lost.
    case refuse(Int)
    case ouch(cell: Int, hearts: Int)
    case lost
    case place(Int)
    case fogLifted([Int])
    case bedDone(Int)
    case won
    case revive
}

enum Technique: Int, CaseIterable, Comparable {
    case single = 0, confine, squeeze, crowd, pair, triple

    var weight: Int {
        switch self {
        case .single: return 1
        case .confine: return 3
        case .squeeze: return 4
        case .crowd: return 4
        case .pair: return 8
        case .triple: return 13
        }
    }

    var name: String {
        switch self {
        case .single: return "single"
        case .confine: return "confine"
        case .squeeze: return "squeeze"
        case .crowd: return "crowd"
        case .pair: return "pair"
        case .triple: return "triple"
        }
    }

    static func < (left: Technique, right: Technique) -> Bool {
        return left.rawValue < right.rawValue
    }
}

/// Lookup tables that depend only on the shape of a level. Build them once per level and keep them.
struct BoardTables {
    let n: Int
    /// The up to 8 touching cells.
    let touch: [[Int]]
    /// The up to 4 side-by-side cells, in the order up, left, right, down.
    let orth: [[Int]]
    let rows: [[Int]]
    let cols: [[Int]]
    let beds: [[Int]]
    let isFogCell: [Bool]
    let isHoseCell: [Bool]

    init(_ level: SpikyLevel) {
        let n = level.n
        let count = n * n
        var touch: [[Int]] = []
        var orth: [[Int]] = []
        touch.reserveCapacity(count)
        orth.reserveCapacity(count)
        for cell in 0..<count {
            let row = cell / n
            let col = cell % n
            var near: [Int] = []
            var side: [Int] = []
            for dr in -1...1 {
                for dc in -1...1 {
                    if dr == 0 && dc == 0 { continue }
                    let r = row + dr
                    let c = col + dc
                    if r < 0 || c < 0 || r >= n || c >= n { continue }
                    near.append(r * n + c)
                    if dr == 0 || dc == 0 { side.append(r * n + c) }
                }
            }
            touch.append(near)
            orth.append(side)
        }
        var rows = [[Int]](repeating: [], count: n)
        var cols = [[Int]](repeating: [], count: n)
        var beds = [[Int]](repeating: [], count: n)
        for cell in 0..<count where level.beds[cell] >= 0 {
            rows[cell / n].append(cell)
            cols[cell % n].append(cell)
            beds[level.beds[cell]].append(cell)
        }
        var fogCells = [Bool](repeating: false, count: count)
        var hoseCells = [Bool](repeating: false, count: count)
        for cell in level.fog { fogCells[cell] = true }
        for cell in level.hose { hoseCells[cell] = true }
        self.n = n
        self.touch = touch
        self.orth = orth
        self.rows = rows
        self.cols = cols
        self.beds = beds
        self.isFogCell = fogCells
        self.isHoseCell = hoseCells
    }
}

/// A set of cells for boards up to 11 x 11, small enough to be fast in the solver.
struct CellMask: Equatable {
    var low: UInt64 = 0
    var high: UInt64 = 0

    init() {}

    init(_ cells: [Int]) {
        for cell in cells { insert(cell) }
    }

    mutating func insert(_ cell: Int) {
        if cell < 64 { low |= UInt64(1) << UInt64(cell) } else { high |= UInt64(1) << UInt64(cell - 64) }
    }

    func contains(_ cell: Int) -> Bool {
        if cell < 64 { return (low >> UInt64(cell)) & 1 == 1 }
        return (high >> UInt64(cell - 64)) & 1 == 1
    }

    mutating func formUnion(_ other: CellMask) {
        low |= other.low
        high |= other.high
    }

    /// True when every cell of self is also in `other`.
    func isSubset(of other: CellMask) -> Bool {
        return (low & ~other.low) == 0 && (high & ~other.high) == 0
    }
}
