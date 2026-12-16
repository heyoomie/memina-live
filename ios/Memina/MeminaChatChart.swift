import Foundation

/// The numbers behind a chart in Mi's reply. Claude only picks the kind and, for a day or for topics, sorts
/// talks into named groups; the phone counts everything from its own talks and tasks when the reply
/// arrives and keeps the result with the reply, so an earlier answer keeps the picture it was given.
nonisolated struct MeminaChatChart: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable, CaseIterable { case week, compare, people, day, topics, tasks }

    struct Day: Codable, Sendable, Equatable {
        let start: Date
        let minutes: Double
        /// The same weekday a week earlier, when two weeks are compared.
        var before: Double?
    }

    struct Person: Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let avatar: AvatarRecipe
        let minutes: Double
    }

    struct Talk: Codable, Sendable, Equatable {
        let id: UUID
        let title: String
        let start: Date
        let minutes: Double
        /// Its place in `groups`, when Claude sorted it into one.
        let group: Int?
    }

    struct Group: Codable, Sendable, Equatable {
        let name: String
        let minutes: Double
    }

    struct OpenTask: Codable, Sendable, Equatable {
        let title: String
        let due: Date?
    }

    let kind: Kind
    /// When the reply arrived and the zone its days were counted in.
    let now: Date
    let timeZone: String
    /// Week and compare: the last 7 days, oldest first. Day: the one day shown.
    var days: [Day] = []
    var people: [Person] = []
    var talks: [Talk] = []
    var groups: [Group] = []
    var done = 0
    var total = 0
    var open: [OpenTask] = []

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .current
        return calendar
    }
}

extension MeminaChatChart {
    @MainActor static func make(_ chart: PersonalAgentResponse.Chart, store: PeopleStore, now: Date,
                                timeZone: TimeZone = .current) -> MeminaChatChart? {
        make(chart, talks: store.profileTalks, plans: store.activeProfilePlans, people: store.visiblePeople,
             now: now, timeZone: timeZone)
    }

    /// Nil when the user's data has nothing to draw for the chart Claude chose; the reply then keeps its text.
    static func make(_ chart: PersonalAgentResponse.Chart, talks: [ProfileTalk], plans: [ProfilePlan],
                     people: [PersonProfile], now: Date, timeZone: TimeZone) -> MeminaChatChart? {
        guard let kind = Kind(rawValue: chart.kind) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let past = talks.filter { $0.startedAt <= now }
        func minutes(_ talks: [ProfileTalk]) -> Double { talks.reduce(0) { $0 + max(0, $1.duration) } / 60 }
        func minutes(from start: Date, to end: Date) -> Double {
            minutes(past.filter { $0.startedAt >= start && $0.startedAt < end })
        }
        var result = MeminaChatChart(kind: kind, now: now, timeZone: timeZone.identifier)
        switch kind {
        case .week, .compare:
            result.days = (-6...0).map { offset in
                Day(start: day(offset), minutes: minutes(from: day(offset), to: day(offset + 1)),
                    before: kind == .compare ? minutes(from: day(offset - 7), to: day(offset - 6)) : nil)
            }
            guard result.days.contains(where: { $0.minutes > 0 }) else { return nil }
        case .people:
            let week = past.filter { $0.startedAt >= day(-6) }
            result.people = Array(people.compactMap { person in
                let total = minutes(week.filter { $0.includes(person) })
                return total > 0 ? Person(id: person.id, name: person.fullName, avatar: person.avatar, minutes: total) : nil
            }.sorted { $0.minutes > $1.minutes }.prefix(5))
            guard !result.people.isEmpty else { return nil }
        case .day:
            let shown = chart.day.flatMap { date($0, calendar: calendar) } ?? today
            guard shown >= day(-6), shown <= today else { return nil }
            let dayTalks = past.filter { calendar.isDate($0.startedAt, inSameDayAs: shown) }
                .sorted { $0.startedAt < $1.startedAt }
            guard !dayTalks.isEmpty else { return nil }
            // Groups without a talk on this day are left out, and the rest keep Claude's order.
            let named = chart.groups.map { group in (group.name, Set(group.talkIDs)) }
                .filter { group in dayTalks.contains { group.1.contains($0.id) } }
            result.talks = dayTalks.map { talk in
                Talk(id: talk.id, title: talk.title, start: talk.startedAt, minutes: max(0, talk.duration) / 60,
                     group: named.firstIndex { $0.1.contains(talk.id) })
            }
            result.groups = named.indices.map { index in
                Group(name: named[index].0, minutes: result.talks.filter { $0.group == index }.reduce(0) { $0 + $1.minutes })
            }
            result.days = [Day(start: shown, minutes: minutes(dayTalks))]
        case .topics:
            let byID = Dictionary(past.filter { $0.startedAt >= day(-6) }.map { ($0.id, $0) }) { first, _ in first }
            var counted = Set<UUID>()
            result.groups = chart.groups.compactMap { group in
                let members = group.talkIDs.filter { counted.insert($0).inserted }.compactMap { byID[$0] }
                let total = minutes(members)
                return total > 0 ? Group(name: group.name, minutes: total) : nil
            }.sorted { $0.minutes > $1.minutes }
            guard result.groups.count >= 2 else { return nil }
        case .tasks:
            let saved = plans.filter { $0.kind == .task && $0.isConfirmed && $0.dismissedAt == nil }
            guard !saved.isEmpty else { return nil }
            result.total = saved.count
            result.done = saved.filter(\.isDone).count
            result.open = Array(saved.filter { !$0.isDone }
                .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
                .prefix(3).map { OpenTask(title: $0.title, due: $0.date) })
        }
        return result
    }

    private static func date(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
