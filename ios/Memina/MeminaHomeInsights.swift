import Foundation

/// Time with confirmed contacts. Group recordings are split equally, so one minute stays one minute.
struct MeminaHomePeopleShare: Identifiable {
    let id: String
    let person: PersonProfile?
    let seconds: Double
    let percent: Int
    var name: String { person?.fullName ?? String(memina: "Others") }

    static func make(_ data: MeminaHomeDashboardSnapshot) -> [Self] {
        var seconds: [UUID: Double] = [:]
        let elapsed = DateInterval(start: data.interval.start, end: max(data.interval.start, min(data.now, data.interval.end)))
        for record in data.records {
            let people = data.peopleByTalk[record.id] ?? []
            guard !people.isEmpty else { continue }
            for person in people { seconds[person.id, default: 0] += record.seconds(in: elapsed) / Double(people.count) }
        }
        let sorted = data.participants.map(\.person).filter { seconds[$0.id, default: 0] > 0 }.sorted {
            let a = seconds[$0.id, default: 0], b = seconds[$1.id, default: 0]
            return a == b ? $0.id.uuidString < $1.id.uuidString : a > b
        }
        var values: [(String, PersonProfile?, Double)] = sorted.prefix(3).map { ($0.id.uuidString, $0, seconds[$0.id]!) }
        if sorted.count > 3 { values.append(("others", nil, sorted.dropFirst(3).reduce(0) { $0 + seconds[$1.id, default: 0] })) }
        let total = values.reduce(0) { $0 + $1.2 }
        guard total > 0 else { return [] }
        let exact = values.map { $0.2 / total * 100 }
        var percentages = exact.map { Int($0.rounded(.down)) }
        let order = exact.indices.sorted {
            let a = exact[$0] - Double(percentages[$0]), b = exact[$1] - Double(percentages[$1])
            return a == b ? $0 < $1 : a > b
        }
        for index in order.prefix(100 - percentages.reduce(0, +)) { percentages[index] += 1 }
        return values.indices.map { .init(id: values[$0].0, person: values[$0].1, seconds: values[$0].2, percent: percentages[$0]) }
    }
}

struct MeminaHomeComparison {
    struct Metric: Identifiable {
        let id: String
        let name: LocalizedStringResource
        let value: Double
        let average: Double
        let isTime: Bool
        var title: String { String(memina: name) }
        var formatted: String { isTime ? MeminaDurationFormat.standard(value) : value.formatted(.number.precision(.fractionLength(0))) }
        var compact: String { isTime ? MeminaDurationFormat.compact(value) : formatted }
        var baseline: String { isTime ? MeminaDurationFormat.standard(average) : average.formatted(.number.precision(.fractionLength(0...1))) }
        // Fixed comparison scale: zero, average at the midpoint, twice the average at the end.
        // Larger days fill the arc; their exact value remains inside it.
        var gaugeValue: Double {
            guard value.isFinite, value > 0 else { return 0 }
            guard gaugeAverage != nil else { return 1 }
            return min(1, (value / average) * 0.5)
        }
        var gaugeAverage: Double? { average.isFinite && average > 0 ? 0.5 : nil }
        var change: String? {
            guard average > 0 else { return nil }
            let delta = (value / average - 1) * 100
            return "\(delta > 0 ? "+" : "")\(Int(delta.rounded()))%"
        }
    }
    let days: Int
    let metrics: [Metric]
    init(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending], people: [PersonProfile], date: Date,
         now: Date = .now, calendar: Calendar = .current) {
        self.init(overview: HomeOverview(talks: talks, pending: pending, now: now, calendar: calendar), people: people, date: date)
    }

    /// `current` may be the Home snapshot when it already covers exactly this day, which avoids a second projection.
    init(overview: HomeOverview, people: [PersonProfile], date: Date, current reused: MeminaHomeDashboardSnapshot? = nil) {
        let calendar = overview.calendar, now = overview.now
        let end = min(calendar.startOfDay(for: date), calendar.startOfDay(for: now))
        let first = overview.records.first.map { calendar.startOfDay(for: $0.start) } ?? end
        let start = min(end, max(first, calendar.date(byAdding: .day, value: -7, to: end)!))
        days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        let day = calendar.startOfDay(for: date)
        let current = reused.flatMap { $0.singleDay && $0.interval.start == day ? $0 : nil }
            ?? MeminaHomeDashboardSnapshot(overview: overview, people: people, filter: .init(range: date...date))
        var counts = 0.0, time = 0.0, contacts = 0.0
        if days > 0 {
            let history = MeminaHomeDashboardSnapshot(overview: overview, people: people,
                filter: .init(range: start...calendar.date(byAdding: .day, value: -1, to: end)!))
            for offset in 0..<days {
                let day = overview.day(calendar.date(byAdding: .day, value: offset, to: start)!)
                counts += Double(day.records.count); time += day.seconds
                contacts += Double(Set(day.records.flatMap { history.peopleByTalk[$0.id, default: []].map(\.id) }).count)
            }
        }
        let divisor = Double(max(1, days))
        metrics = [.init(id: "talks", name: "Talks", value: Double(current.records.count), average: counts / divisor, isTime: false),
            .init(id: "time", name: "Recorded", value: current.seconds, average: time / divisor, isTime: true),
            .init(id: "people", name: "People", value: Double(current.participants.count), average: contacts / divisor, isTime: false)]
    }
}
