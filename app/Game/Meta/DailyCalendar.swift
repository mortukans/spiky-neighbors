import Foundation

/// The Daily Garden calendar (screen 20): which garden a day gets, the month grid, the streaks and the plant stamps.
/// Pure logic on top of DayClock and BoardPlan, so it is unit tested in SpikyRulesTests.
enum DailyCalendar {
    /// One square of the month grid.
    struct Day: Hashable {
        /// 1 to 31.
        let day: Int
        /// DayClock key, "2026-12-22".
        let key: String
        let seed: UInt32
        let isToday: Bool
        let isDone: Bool
        let isFuture: Bool
        /// The plant drawn on a finished day.
        let stamp: Plant
    }

    struct Month: Equatable {
        let year: Int
        /// 1 to 12.
        let month: Int
        /// Empty squares before day 1 in a week that starts on Monday.
        let leadingBlanks: Int
        let days: [Day]
    }

    // MARK: Which garden

    /// The garden of a day: GAME-DESIGN.md section 8. Sunday 9 x 9 two by two, Monday 6 x 6, ...
    static func spec(for date: Date, calendar: Calendar = DayClock.calendar) -> BoardSpec {
        return BoardPlan.daily(weekday: calendar.component(.weekday, from: date))
    }

    /// The garden of a seed (yyyymmdd). Same answer on every phone, whatever its time zone.
    static func spec(seed: UInt32) -> BoardSpec? {
        guard let weekday = weekday(seed: seed) else { return nil }
        return BoardPlan.daily(weekday: weekday)
    }

    /// 1 = Sunday ... 7 = Saturday, from a yyyymmdd seed.
    static func weekday(seed: UInt32) -> Int? {
        guard let date = noon(seed: seed) else { return nil }
        return utc.component(.weekday, from: date)
    }

    // MARK: Month grid

    static func month(of date: Date, doneKeys: [String], calendar: Calendar = DayClock.calendar) -> Month {
        let done = Set(doneKeys)
        let parts = calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 2026
        let month = parts.month ?? 1
        let todaySeed = DayClock.seed(for: date, calendar: calendar)
        let count = daysIn(year: year, month: month)
        let firstSeed = seed(year: year, month: month, day: 1)
        // Calendar weekday 1 = Sunday; Monday-first column = (weekday + 5) % 7.
        let firstWeekday = weekday(seed: firstSeed) ?? 2
        let blanks = (firstWeekday + 5) % 7
        var days: [Day] = []
        for day in 1...count {
            let seed = self.seed(year: year, month: month, day: day)
            let key = String(format: "%04d-%02d-%02d", year, month, day)
            days.append(Day(
                day: day,
                key: key,
                seed: seed,
                isToday: seed == todaySeed,
                isDone: done.contains(key),
                isFuture: seed > todaySeed,
                stamp: stamp(seed: seed)
            ))
        }
        return Month(year: year, month: month, leadingBlanks: blanks, days: days)
    }

    /// The plant sticker of a day. Seeded by the date, so a finished day keeps its plant.
    static func stamp(seed: UInt32) -> Plant {
        var random = SeededRandom(seed: seed &* 2_654_435_761)
        return Plant.allCases[random.nextInt(Plant.allCases.count)]
    }

    // MARK: Streaks

    /// The longest run of finished days in a row, ever.
    static func bestStreak(doneKeys: [String]) -> Int {
        let days = Set(doneKeys.compactMap(dayNumber)).sorted()
        var best = 0
        var run = 0
        var previous: Int?
        for day in days {
            if let last = previous, day == last + 1 {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            previous = day
        }
        return best
    }

    /// The streak to show today: finished days in a row that end today or yesterday. 0 when a day was missed.
    static func currentStreak(doneKeys: [String], now: Date, calendar: Calendar = DayClock.calendar) -> Int {
        let days = Set(doneKeys.compactMap(dayNumber))
        guard let today = dayNumber(DayClock.key(for: now, calendar: calendar)) else { return 0 }
        var day = days.contains(today) ? today : today - 1
        var streak = 0
        while days.contains(day) {
            streak += 1
            day -= 1
        }
        return streak
    }

    // MARK: Dates

    static func seed(year: Int, month: Int, day: Int) -> UInt32 {
        return UInt32(clamping: year * 10_000 + month * 100 + day)
    }

    static func daysIn(year: Int, month: Int) -> Int {
        guard let first = noon(seed: seed(year: year, month: month, day: 1)),
              let range = utc.range(of: .day, in: .month, for: first) else { return 30 }
        return range.count
    }

    /// Days since 1970 for a DayClock key, "2026-12-22". Nil for anything else.
    static func dayNumber(_ key: String) -> Int? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        guard let date = noon(seed: seed(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    /// Gregorian calendar in UTC: date arithmetic on yyyymmdd without daylight-saving surprises.
    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        return calendar
    }

    private static func noon(seed: UInt32) -> Date? {
        let value = Int(seed)
        let year = value / 10_000
        let month = value / 100 % 100
        let day = value % 100
        guard year > 0, (1...12).contains(month), (1...31).contains(day) else { return nil }
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = 12
        guard let date = utc.date(from: parts) else { return nil }
        // Reject 31 February and friends, which Calendar would roll over.
        guard utc.component(.day, from: date) == day else { return nil }
        return date
    }
}
