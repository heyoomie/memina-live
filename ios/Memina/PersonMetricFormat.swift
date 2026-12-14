import Foundation

/// The one duration vocabulary of the app.
/// Standard reads in full, "45 min" or "1 h 5 min", and is also what VoiceOver hears.
/// Compact fits narrow metric columns, "45m" or "1h 5m". Precise counts seconds inside one hour.
nonisolated enum MeminaDurationFormat {
    static func standard(_ seconds: TimeInterval, in language: MeminaAppLanguage = MeminaLanguage.shared.current) -> String {
        guard seconds.isFinite, seconds > 0 else { return String(memina: "\(0) min", in: language) }
        if seconds < 60 { return String(memina: "<1 min", in: language) }
        let minutes = Int(min(seconds / 60, Double(Int.max / 120)))
        if minutes < 60 { return String(memina: "\(minutes) min", in: language) }
        let hours = minutes / 60, remainder = minutes % 60
        return remainder > 0 ? String(memina: "\(hours) h \(remainder) min", in: language) : String(memina: "\(hours) h", in: language)
    }

    static func compact(_ seconds: TimeInterval, in language: MeminaAppLanguage = MeminaLanguage.shared.current) -> String {
        guard seconds.isFinite, seconds > 0 else { return String(memina: "\(0)m", in: language) }
        if seconds < 60 { return String(memina: "<1m", in: language) }
        if seconds >= 86_400 { return String(memina: "\(PersonMetricFormat.count(Int(min(seconds / 86_400, 999_999))))d", in: language) }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return String(memina: "\(minutes)m", in: language) }
        let hours = minutes / 60, remainder = minutes % 60
        return remainder == 0 ? String(memina: "\(hours)h", in: language) : String(memina: "\(hours)h \(remainder)m", in: language)
    }

    /// Up to one hour, rounded to whole seconds.
    static func precise(_ seconds: TimeInterval, in language: MeminaAppLanguage = MeminaLanguage.shared.current) -> String {
        guard seconds.isFinite, seconds > 0 else { return String(memina: "\(0) min", in: language) }
        if seconds < 0.5 { return String(memina: "<1 s", in: language) }
        let rounded = Int(min(3600, seconds).rounded())
        let minutes = rounded / 60, remainder = rounded % 60
        if minutes == 0 { return String(memina: "\(remainder) s", in: language) }
        if remainder == 0 { return String(memina: "\(minutes) min", in: language) }
        return String(memina: "\(minutes) min \(remainder) s", in: language)
    }
}

/// Bounded values keep the four metric columns stable without hiding exact accessible values
nonisolated enum PersonMetricFormat {
    static func count(_ count: Int) -> String {
        let count = max(0, count)
        if count >= 1_000_000_000 { return String(memina: "1B+") }
        if count >= 1_000_000 { return String(memina: "\(count / 1_000_000)M+") }
        if count >= 1_000 { return String(memina: "\(count / 1_000)k+") }
        return String(count)
    }
    static func duration(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return String(memina: "None") }
        return MeminaDurationFormat.compact(seconds)
    }
    static func recency(_ date: Date?, now: Date) -> String {
        guard let date else { return String(memina: "None") }
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return String(memina: "Now") }
        if seconds < 3600 { return String(memina: "\(Int(seconds / 60))m ago") }
        if seconds < 86_400 { return String(memina: "\(Int(seconds / 3600))h ago") }
        if seconds < 365 * 86_400 { return String(memina: "\(Int(seconds / 86_400))d ago") }
        return String(memina: "\(count(Int(min(seconds / (365 * 86_400), 999_999))))y ago")
    }
    static func shortDuration(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 3600, seconds < 86_400 else { return duration(seconds) }
        let hours = Int(seconds / 3600)
        return String(memina: "\(hours)h") + (seconds > Double(hours * 3600) ? "+" : "")
    }

    /// English keeps the iPhone's own region formats, as before; the other languages format in their own.
    static var locale: Locale { MeminaLanguage.shared.current == .english ? .autoupdatingCurrent : MeminaLanguage.shared.locale }

    /// A date and time that follow the app language.
    static func dateTime(_ date: Date, _ dateStyle: Date.FormatStyle.DateStyle, _ timeStyle: Date.FormatStyle.TimeStyle = .shortened) -> String {
        date.formatted(Date.FormatStyle(date: dateStyle, time: timeStyle).locale(locale))
    }
}
