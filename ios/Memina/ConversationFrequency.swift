import Foundation

/// A rolling four-week average of distinct recorded conversations, independent of the date filter.
struct ConversationFrequency {
    let count: Int

    init(talks: [ProfileTalk], now: Date = .now, calendar: Calendar = .current) {
        let start = calendar.date(byAdding: .day, value: -28, to: now) ?? now
        var recent: Set<UUID> = []
        for index in talks.indices {
            let date = talks[index].startedAt
            if date > start && date <= now { recent.insert(talks[index].id) }
        }
        count = recent.count
    }

    var compactText: String {
        if count > 0 && count < 4 { return "<1 / week" }
        return "\(PersonMetricFormat.count(Int((Double(count) / 4).rounded()))) / week"
    }

    var explanation: String {
        String(memina: "Weekly average over the last 4 weeks\n\(count) recorded talks")
    }

    var accessibleText: String {
        if count > 0 && count < 4 { return String(memina: "Less than one talks per week, \(count) recorded talks in the last four weeks") }
        return String(memina: "About \(Int((Double(count) / 4).rounded())) talks per week, \(count) recorded talks in the last four weeks")
    }
}
