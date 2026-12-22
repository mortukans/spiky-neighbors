import Foundation

/// Rebuilding a board from `SpikyProgress.openBoard`, so a killed app shows the same garden again.
extension BoardLoader {
    /// The saved board itself is stored (PackedLevel), so a daily or Quick Game garden does not have to be made again.
    /// A journey board must still match levels.json, otherwise the save is from an older version and is dropped.
    static func resumed(_ saved: SavedBoard, levels: LevelStore<LevelRecord>) -> Loaded? {
        guard let level = try? saved.board.unpacked() else { return nil }
        let chapters = Chapter.allCases
        switch saved.kind {
        case .journey:
            guard let record = levels.level(number: saved.number), PackedLevel(record.level) == saved.board else { return nil }
            return journey(saved.number, store: levels)
        case .daily:
            // The daily seed is yyyymmdd, so the day of the month is seed % 100, as in `daily(date:seed:)`.
            let chapter = chapters[(saved.number % 100) % chapters.count]
            return Loaded(level: level, record: nil, chapter: chapter, plantSeed: UInt32(truncatingIfNeeded: saved.number))
        case .quick:
            let seed = UInt32(truncatingIfNeeded: saved.number) &+ UInt32(clamping: max(0, saved.garden - 1))
            return Loaded(level: level, record: nil, chapter: chapters[saved.garden % chapters.count], plantSeed: seed)
        }
    }

    /// The world of a board before it is made, for the scene picture behind it. Same choice as the loaders above.
    static func chapter(for target: PlayTarget, levels: LevelStore<LevelRecord>) -> Chapter {
        let chapters = Chapter.allCases
        switch target {
        case .journey(let number):
            guard let record = levels.level(number: number) else { return Chapter(level: number) }
            return Chapter(rawValue: record.chapter) ?? Chapter(level: number)
        case .daily(let seed):
            return chapters[Int(seed % 100) % chapters.count]
        case .quick(let run):
            return chapters[run.garden % chapters.count]
        }
    }
}

extension SavedBoard {
    /// What to save for the board of `target`.
    init(target: PlayTarget, level: SpikyLevel, state: BoardState) {
        switch target {
        case .journey(let number):
            self.init(kind: .journey, number: number, level: level, state: state)
        case .daily(let seed):
            self.init(kind: .daily, number: Int(seed), level: level, state: state)
        case .quick(let run):
            self.init(kind: .quick, number: Int(run.seed), garden: run.garden, level: level, state: state)
        }
    }
}
