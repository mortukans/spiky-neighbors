import Foundation

/// Finds or makes the board for a play session.
enum BoardLoader {
    struct Loaded {
        let level: SpikyLevel
        let record: LevelRecord?
        let chapter: Chapter
        let plantSeed: UInt32
    }

    static func journey(_ number: Int, store: LevelStore<LevelRecord>) -> Loaded? {
        guard let record = store.level(number: number) else { return nil }
        return Loaded(
            level: record.level,
            record: record,
            chapter: Chapter(rawValue: record.chapter) ?? .grandma,
            plantSeed: UInt32(number * 31)
        )
    }

    /// `seed` is yyyymmdd in local time (DayClock.seed). The board is the same on every phone.
    static func daily(date: Date, seed: UInt32) async -> Loaded? {
        let weekday = DayClock.calendar.component(.weekday, from: date)
        let day = DayClock.calendar.component(.day, from: date)
        let chapters = Chapter.allCases
        return await generate(BoardPlan.daily(weekday: weekday), seed: seed, chapter: chapters[day % chapters.count])
    }

    /// Start making garden 2 while garden 1 is being played, so nobody waits.
    static func quick(spec: BoardSpec, garden: Int, seed: UInt32) async -> Loaded? {
        let chapters = Chapter.allCases
        return await generate(spec, seed: seed, chapter: chapters[garden % chapters.count])
    }

    private static func generate(_ spec: BoardSpec, seed: UInt32, chapter: Chapter) async -> Loaded? {
        let level = await Task.detached(priority: .userInitiated) {
            SpikyGenerator.make(spec, seed: seed)
        }.value
        guard let made = level else { return nil }
        return Loaded(level: made, record: nil, chapter: chapter, plantSeed: seed)
    }
}
