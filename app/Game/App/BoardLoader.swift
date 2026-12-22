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
        // From the seed, not the clock: a garden opened just before midnight stays that day's garden.
        let weekday = DailyCalendar.weekday(seed: seed) ?? DayClock.calendar.component(.weekday, from: date)
        let day = DailyCalendar.weekday(seed: seed) == nil ? DayClock.calendar.component(.day, from: date) : Int(seed % 100)
        let chapters = Chapter.allCases
        return await generate(BoardPlan.daily(weekday: weekday), seed: seed, chapter: chapters[day % chapters.count])
    }

    /// Start making garden 2 while garden 1 is being played, so nobody waits.
    static func quick(spec: BoardSpec, garden: Int, seed: UInt32) async -> Loaded? {
        let chapters = Chapter.allCases
        // QuickBoardCache (Game/Meta) hands out the garden made ahead and starts the next one in the background.
        let made = await QuickBoardCache.shared.board(spec, seed: seed)
        await QuickBoardCache.shared.prefetch(spec, seed: seed &+ 1)
        guard let level = made else { return nil }
        return Loaded(level: level, record: nil, chapter: chapters[garden % chapters.count], plantSeed: seed)
    }

    private static func generate(_ spec: BoardSpec, seed: UInt32, chapter: Chapter) async -> Loaded? {
        let level = await Task.detached(priority: .userInitiated) {
            SpikyGenerator.make(spec, seed: seed)
        }.value
        guard let made = level else { return nil }
        return Loaded(level: made, record: nil, chapter: chapter, plantSeed: seed)
    }
}
