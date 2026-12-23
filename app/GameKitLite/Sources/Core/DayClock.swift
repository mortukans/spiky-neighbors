import Foundation

/// Calendar-day helpers. Always Gregorian, so a phone set to another calendar still gets the same daily puzzle.
enum DayClock {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return calendar
    }

    /// "2026-12-22"
    static func key(for date: Date, calendar: Calendar = DayClock.calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 20261222. Feed it to SeededRandom for the daily puzzle.
    static func seed(for date: Date, calendar: Calendar = DayClock.calendar) -> UInt32 {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let value = (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
        return UInt32(clamping: value)
    }

    /// 1 on the install day, 2 on the next calendar day. Never below 1.
    static func dayNumber(of date: Date, installedAt: Date, calendar: Calendar = DayClock.calendar) -> Int {
        let from = calendar.startOfDay(for: installedAt)
        let to = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        return max(1, days + 1)
    }

    /// "2026-12-22" for the daily seed 20261222.
    static func key(seed: UInt32) -> String {
        let value = Int(seed)
        return String(format: "%04d-%02d-%02d", value / 10_000, value / 100 % 100, value % 100)
    }

    /// The key of the day before "2026-12-22". Nil for anything that is not a day.
    static func keyBefore(_ key: String, calendar: Calendar = DayClock.calendar) -> String? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        // Noon, so a change to summer time never skips a day.
        let noon = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
        guard let date = calendar.date(from: noon) else { return nil }
        return yesterdayKey(before: date, calendar: calendar)
    }

    /// Finished days in a row that end with `key`. 0 when that day is not finished.
    static func streak(endingOn key: String, doneKeys: [String]) -> Int {
        let done = Set(doneKeys)
        var day: String? = key
        var count = 0
        while let current = day, done.contains(current) {
            count += 1
            day = keyBefore(current)
        }
        return count
    }

    static func yesterdayKey(before date: Date, calendar: Calendar = DayClock.calendar) -> String {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        return key(for: yesterday, calendar: calendar)
    }
}
