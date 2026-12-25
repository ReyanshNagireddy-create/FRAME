import Foundation

/// FRILLION's daily rhythm: reel numbers, the once-a-day opening, the tab's reel indicator.
enum FrillionCalendar {
    /// Reel 1 is FRILLION's first day.
    static let firstDay = DateComponents(year: 2026, month: 12, day: 19)

    static func reelNumber(on date: Date, calendar: Calendar) -> Int {
        guard let first = calendar.date(from: firstDay) else { return 1 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: date)).day ?? 0
        return max(1, days + 1)
    }

    /// The curtains open the first time each day; after that the tab goes straight to the landing.
    static func shouldPlayOpening(lastShown: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let lastShown else { return true }
        return !calendar.isDate(lastShown, inSameDayAs: now)
    }

    static func isReelAvailable(completedOn: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let completedOn else { return true }
        return !calendar.isDate(completedOn, inSameDayAs: now)
    }

    /// The player's local day, "2026-12-21": a reel's identity.
    static func dayID(_ date: Date, calendar: Calendar) -> String {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        let c = local.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Noon on a day, in the player's calendar.
    static func date(_ dayID: String, calendar: Calendar) -> Date? {
        let parts = dayID.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        return local.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// A day's place in an unbroken count of days, so streaks don't depend on time zones.
    static func ordinal(_ dayID: String) -> Int? {
        let parts = dayID.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return Int(date.timeIntervalSince1970 / 86_400)
    }

    /// "21 Dec 2026" from a day's id.
    static func readable(_ dayID: String) -> String {
        guard let n = ordinal(dayID) else { return dayID }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "d MMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: Double(n) * 86_400))
    }

    /// "SAT 19 DEC 2026".
    static func dateLabel(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE d MMM yyyy"
        return formatter.string(from: date).uppercased()
    }
}

/// When saving a title shows "Saved to Watchlist · View".
enum SaveConfirmation {
    /// One new title: a save. A jump of several (signing in, restoring) isn't confirmed.
    static func shouldConfirm(previous: Int, current: Int) -> Bool { current == previous + 1 }
}
