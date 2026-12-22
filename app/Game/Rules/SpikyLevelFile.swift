import Foundation

/// One entry of levels.json. The format is explained in 04_LEVELS/schema.md.
struct LevelRecord: Decodable {
    enum Twist: String, Decodable {
        case sleeper, pond, fog, hose, twins
    }

    let id: Int
    let chapter: Int
    let isHard: Bool
    /// Card to show before this level the first time: confine, sleeper, pond, fog, hose, twins. "home" and nil mean none.
    let intro: String?
    let twists: [Twist]
    let score: Int
    let technique: String
    let level: SpikyLevel

    private enum Keys: String, CodingKey {
        case id, ch, hard, intro, tw, score, tech, n, k, b, s, f, h, q
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        id = try box.decode(Int.self, forKey: .id)
        chapter = try box.decode(Int.self, forKey: .ch)
        isHard = try box.decode(Bool.self, forKey: .hard)
        intro = try box.decodeIfPresent(String.self, forKey: .intro)
        twists = try box.decode([Twist].self, forKey: .tw)
        score = try box.decode(Int.self, forKey: .score)
        technique = try box.decode(String.self, forKey: .tech)
        level = try PackedLevel(from: decoder).unpacked()
    }

    /// Mistakes cost no heart on the first five levels.
    var isPractice: Bool { return id <= 5 }
}

/// The compact board format shared by levels.json and the test vectors.
struct PackedLevel: Codable, Equatable {
    let n: Int
    let k: Int
    let b: String
    let s: [Int]
    let f: [Int]
    let h: [Int]
    let q: [Int]

    enum FormatError: Error {
        case badBed(Character)
        case wrongLength(Int)
    }

    private static let letters: [Character] = Array(".abcdefghij")

    init(_ level: SpikyLevel) {
        n = level.n
        k = level.k
        b = String(level.beds.map { PackedLevel.letters[$0 + 1] })
        s = level.sleepers
        f = level.fog
        h = level.hose
        q = level.solution
    }

    func unpacked() throws -> SpikyLevel {
        let beds: [Int] = try b.map { letter in
            guard let index = PackedLevel.letters.firstIndex(of: letter) else { throw FormatError.badBed(letter) }
            return index - 1
        }
        guard beds.count == n * n else { throw FormatError.wrongLength(beds.count) }
        return SpikyLevel(n: n, k: k, beds: beds, sleepers: s, fog: f, hose: h, solution: q)
    }
}

enum Chapter: Int, CaseIterable {
    case grandma = 1, pumpkin, winter, zen, rooftop, moonlight

    static let levelsPerChapter = 50

    /// The part of the file names: scene_grandma, map_grandma, and the key in tokens.json "world".
    var assetName: String {
        switch self {
        case .grandma: return "grandma"
        case .pumpkin: return "pumpkin"
        case .winter: return "winter"
        case .zen: return "zen"
        case .rooftop: return "rooftop"
        case .moonlight: return "moonlight"
        }
    }

    init(level: Int) {
        let number = min(6, max(1, (level - 1) / Chapter.levelsPerChapter + 1))
        self = Chapter(rawValue: number) ?? .grandma
    }
}

/// Which board to make for a day or a Quick Game run. Same tables as `dailySpec` and `quickSpec` in ui.js.
enum BoardPlan {
    enum Difficulty: Int, CaseIterable, Codable {
        case easy, medium, hard
    }

    /// `weekday` as in Calendar: 1 = Sunday ... 7 = Saturday.
    static func daily(weekday: Int) -> BoardSpec {
        switch weekday {
        case 1: return BoardSpec(n: 9, k: 2, sleepers: 4, limit: .crowd)
        case 2: return BoardSpec(n: 6, limit: .crowd)
        case 3: return BoardSpec(n: 7, ponds: 3, limit: .crowd)
        case 4: return BoardSpec(n: 7, sleepers: 1, limit: .crowd)
        case 5: return BoardSpec(n: 8, limit: .crowd)
        case 6: return BoardSpec(n: 8, hose: 4, limit: .pair)
        default: return BoardSpec(n: 8, sleepers: 1, ponds: 2, limit: .pair)
        }
    }

    static func quick(size: Int, difficulty: Difficulty, twoPerRow: Bool) -> BoardSpec {
        let step = difficulty.rawValue
        if twoPerRow && size >= 9 {
            let limits: [Technique] = [.crowd, .pair, .triple]
            return BoardSpec(n: size, k: 2, sleepers: [4, 3, 2][step], limit: limits[step])
        }
        let limits: [Technique] = [.confine, .crowd, .triple]
        let sleepers = difficulty == .easy && size > 7 ? 2 : 0
        return BoardSpec(n: size, sleepers: sleepers, limit: limits[step])
    }
}
