import Foundation

/// Fixed fixture clock for UI tests: `-memina-fixed-now <ISO8601>` (DEBUG only).
/// Sample fixtures are generated as of the fixed instant and then moved by whole days onto the
/// device's today. Screens that open on Today therefore still show them, while their content,
/// times of day and quiet days are the same on every run date and at every run time.
/// Without the argument, and always in Release, fixtures use the real clock.
nonisolated enum MeminaTestClock {
    static let argument = "-memina-fixed-now"

    /// The fixed instant from the launch arguments, if any.
    static let fixedNow: Date? = {
        #if DEBUG
        parse(ProcessInfo.processInfo.arguments)
        #else
        nil
        #endif
    }()

    /// Reads `-memina-fixed-now` followed by an ISO 8601 date and time. A value without a time
    /// zone, such as `2026-10-14T12:00:00`, is read in the device's time zone.
    static func parse(_ arguments: [String], timeZone: TimeZone = .current) -> Date? {
        guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1) else { return nil }
        let text = arguments[index + 1]
        let zoned = ISO8601DateFormatter()
        zoned.formatOptions = [.withInternetDateTime]
        if let date = zoned.date(from: text) { return date }
        let local = ISO8601DateFormatter()
        local.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        local.timeZone = timeZone
        return local.date(from: text)
    }

    /// Whole calendar days from the fixed instant's day to the day of `now`.
    static func dayOffset(from fixed: Date, to now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: fixed), to: calendar.startOfDay(for: now)).day ?? 0
    }

    /// Moves a fixture date by whole days, keeping its wall-clock time across daylight saving changes.
    static func shift(_ date: Date, days: Int, calendar: Calendar) -> Date {
        days == 0 ? date : calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    /// The instant fixtures treat as now: the fixed time of day on the day of `now`.
    static func fixtureNow(_ now: Date = .now, fixed: Date? = fixedNow, calendar: Calendar = .current) -> Date {
        guard let fixed else { return now }
        return shift(fixed, days: dayOffset(from: fixed, to: now, calendar: calendar), calendar: calendar)
    }
}
