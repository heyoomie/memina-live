import Foundation

/// Occupied fraction of each local-clock hour, split across confirmed participants.
/// Shared and overlapping conversations divide their interval equally between the
/// active people. This is encounter time, not an estimate of individual speech time.
struct MeminaHomePeopleDay {
    struct Series: Identifiable {
        let id: String
        let name: String
    }
    struct Hour: Identifiable {
        let id: Int
        let clockHour: Int
        let clockMinute: Int
        let label: String
        let seconds: [TimeInterval]
        var fractions: [Double] { seconds.map { $0 / 3600 } }
        var total: Double { seconds.reduce(0, +) / 3600 }
    }
    private struct Event {
        let interval: DateInterval
        let people: Set<String>
    }
    let interval: DateInterval
    let window: DateInterval
    let now: Date
    let series: [Series]
    let hours: [Hour]
    var date: Date { interval.start }
    var canGoBack: Bool { interval.start > window.start }
    var canGoForward: Bool { interval.end < window.end && interval.end <= now }

    init(data: MeminaHomeDashboardSnapshot, date: Date? = nil, calendar: Calendar = .current) {
        now = data.now
        window = data.interval
        let lastDay = calendar.startOfDay(for: min(data.now, data.interval.end.addingTimeInterval(-1)))
        let start = max(data.interval.start, min(calendar.startOfDay(for: date ?? lastDay), lastDay))
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        interval = DateInterval(start: start, end: end)
        let elapsed = DateInterval(start: start, end: max(start, min(end, data.now)))
        let events = data.records.compactMap { record -> Event? in
            guard record.duration.isFinite, record.duration > 0, record.seconds(in: elapsed) > 0 else { return nil }
            let ids = Set((data.peopleByTalk[record.id] ?? []).map { $0.id.uuidString })
            return Event(interval: DateInterval(start: max(start, record.start), end: min(elapsed.end, record.end)),
                         people: ids.isEmpty ? ["unlinked"] : ids)
        }
        // Use elapsed-hour slots, preserving both occurrences of a repeated DST
        // hour. Every column is at most 3600 seconds, not an average of two hours.
        var buckets: [DateInterval] = []
        var values: [[String: Double]] = []
        var cursor = start
        while cursor < end {
            guard let next = calendar.date(byAdding: .hour, value: 1, to: cursor), next > cursor else { break }
            let bucket = DateInterval(start: cursor, end: min(next, end))
            let hour = buckets.count
            buckets.append(bucket)
            values.append([:])
            let active = events.filter { $0.interval.start < bucket.end && $0.interval.end > bucket.start }
            let boundaries = Set([bucket.start, bucket.end] + active.flatMap {
                [max(bucket.start, $0.interval.start), min(bucket.end, $0.interval.end)]
            }).sorted()
            for (a, b) in zip(boundaries, boundaries.dropFirst()) where b > a {
                let identities = active.filter { $0.interval.start < b && $0.interval.end > a }
                    .reduce(into: Set<String>()) { $0.formUnion($1.people) }
                guard !identities.isEmpty else { continue }
                let share = b.timeIntervalSince(a) / Double(identities.count)
                for id in identities { values[hour][id, default: 0] += share }
            }
            cursor = bucket.end
        }
        let totals = values.reduce(into: [String: Double]()) { totals, hour in
            for (id, value) in hour { totals[id, default: 0] += value }
        }
        let names = Dictionary(data.participants.map { ($0.id.uuidString, $0.person.fullName) },
                               uniquingKeysWith: { first, _ in first })
        let top = totals.keys.filter { $0 != "unlinked" && names[$0] != nil }.sorted {
            if totals[$0] != totals[$1] { return totals[$0, default: 0] > totals[$1, default: 0] }
            return $0 < $1
        }.prefix(3)
        var series = top.map { Series(id: $0, name: names[$0]!) }
        let topIDs = Set(top)
        if totals.keys.contains(where: { !topIDs.contains($0) }) {
            series.append(Series(id: "others", name: String(memina: "Others")))
        }
        self.series = series
        let clockHours = buckets.map { calendar.component(.hour, from: $0.start) }
        hours = buckets.enumerated().map { hour, bucket in
            let seconds = series.map { item in
                if item.id == "others" {
                    return values[hour].filter { !topIDs.contains($0.key) }.values.reduce(0, +)
                }
                return values[hour][item.id, default: 0]
            }
            let clockHour = clockHours[hour]
            let minute = calendar.component(.minute, from: bucket.start)
            let repeated = clockHours.filter { $0 == clockHour }.count > 1
            let zone = repeated ? " " + (calendar.timeZone.abbreviation(for: bucket.start) ?? "") : ""
            return Hour(id: hour, clockHour: clockHour, clockMinute: minute,
                label: String(format: "%02d:%02d", clockHour, minute) + zone, seconds: seconds)
        }
    }
}
