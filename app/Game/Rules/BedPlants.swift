import Foundation

/// The ten plants. Each bed of a board gets one, so colour is never the only signal.
enum Plant: String, CaseIterable {
    case lavender, tomato, sunflower, lettuce, tulip, moss, strawberry, mushroom, pumpkin, blueberry

    /// tokens.json "bed". Also used by the picker below to keep similar colours apart.
    var hex: UInt32 {
        switch self {
        case .lavender: return 0xC7ABFF
        case .tomato: return 0xFF9684
        case .sunflower: return 0xFFDF66
        case .lettuce: return 0xB7E97C
        case .tulip: return 0xFFACD3
        case .moss: return 0x74D8BC
        case .strawberry: return 0xFFF1DC
        case .mushroom: return 0xD3AE86
        case .pumpkin: return 0xFFB05A
        case .blueberry: return 0x86B9FF
        }
    }

    var assetName: String { return "plant_\(rawValue)" }
    var nameKey: String { return "bed.\(rawValue)" }

    /// A rough feeling for the colour: brightness, red against green, yellow against blue.
    fileprivate var feel: (Double, Double, Double) {
        let r = Double((hex >> 16) & 255)
        let g = Double((hex >> 8) & 255)
        let b = Double(hex & 255)
        return (r * 0.3 + g * 0.59 + b * 0.11, r - g, (r + g) / 2 - b)
    }
}

/// Picks which plant grows in which bed, so that beds that touch look as different as possible.
/// Port of `plantBeds` in board.js. The same level and seed always give the same garden.
/// Seeds: journey = level id * 31, daily = yyyymmdd, Quick Game = the board seed.
enum BedPlanner {
    static func plants(for level: SpikyLevel, tables: BoardTables, seed: UInt32) -> [Plant] {
        var random = SeededRandom(seed: seed)
        var pairs: [(Int, Int)] = []
        var known = Set<Int>()
        for cell in 0..<level.cellCount where level.beds[cell] >= 0 {
            for side in tables.orth[cell] where level.beds[side] > level.beds[cell] {
                let key = level.beds[cell] * 16 + level.beds[side]
                if known.insert(key).inserted { pairs.append((level.beds[cell], level.beds[side])) }
            }
        }
        var best: [Plant] = Array(Plant.allCases.prefix(level.n))
        var bestValue = -Double.infinity
        for _ in 0..<160 {
            var all = Plant.allCases
            random.shuffle(&all)
            let pick = Array(all.prefix(level.n))
            var closest = 1e9
            var sum = 0.0
            for (first, second) in pairs {
                let a = pick[first].feel
                let b = pick[second].feel
                let light = (a.0 - b.0) * 1.1
                let red = a.1 - b.1
                let yellow = (a.2 - b.2) * 0.8
                let distance = (light * light + red * red + yellow * yellow).squareRoot()
                closest = min(closest, distance)
                sum += distance
            }
            let value = closest * 4 + sum / Double(max(1, pairs.count))
            if value > bestValue {
                bestValue = value
                best = pick
            }
        }
        return best
    }
}
