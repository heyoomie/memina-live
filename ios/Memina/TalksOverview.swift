import Foundation

/// Library statistics describe saved conversations, never inferred speaking time
struct TalksOverview {
    struct Day: Identifiable {
        let date: Date
        var seconds: TimeInterval = 0
        var count = 0
        var id: Date { date }
    }
    let talks: [ProfileTalk]
    init(talks: [ProfileTalk], matching: (ProfileTalk) -> Bool = { _ in true }) {
        var seen = Set<UUID>()
        self.talks = talks.filter { seen.insert($0.id).inserted && matching($0) }.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt > $1.startedAt
        }
    }

    func activity(days: Int, now: Date = .now, calendar: Calendar = .current) -> [Day] {
        guard days > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: .day, value: -offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
            let records = talks.filter { $0.startedAt >= start && $0.startedAt < end && $0.startedAt <= now }
            return Day(date: start, seconds: records.reduce(0) { $0 + Self.validDuration($1.duration) }, count: records.count)
        }
    }

    nonisolated static func validDuration(_ value: TimeInterval) -> TimeInterval { value.isFinite ? max(0, value) : 0 }
}
