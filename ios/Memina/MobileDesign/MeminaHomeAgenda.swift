import SwiftUI

struct MeminaAgendaEntry: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date?
    let allDay: Bool
    let source: String
    let location: String
    let planID: UUID?
    var attendeeNames: [String] = []
    var notes: String = ""
    var url: URL?

    var joinURL: URL? {
        Self.meetingJoinURL(location: location, eventURL: url)
    }

    static func meetingJoinURL(location: String, eventURL: URL? = nil) -> URL? {
        [URL(string: location.trimmingCharacters(in: .whitespacesAndNewlines)), eventURL].compactMap { $0 }.first { url in
            guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
            if host == "meet.google.com" {
                return url.path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}/?$"#, options: .regularExpression) != nil
            }
            if host == "zoom.us" || host.hasSuffix(".zoom.us") {
                return ["/j/", "/my/", "/s/", "/w/"].contains { url.path.hasPrefix($0) }
            }
            if ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft"].contains(host) {
                return url.path.hasPrefix("/l/meetup-join/") || url.path.hasPrefix("/meet/")
            }
            return false
        }
    }

    static func today(plans: [ProfilePlan], connection: MeminaCalendarConnection?, now: Date = .now,
                      calendar: Calendar = .current) -> [Self] {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start)
        return entries(plans: plans, connection: connection, from: start, until: end).sorted {
            if $0.allDay != $1.allDay { return $0.allDay }
            return ($0.start, $0.id) < ($1.start, $1.id)
        }
    }

    static func schedule(plans: [ProfilePlan], connection: MeminaCalendarConnection?, now: Date,
                         calendar: Calendar = .current) -> [Self] {
        entries(plans: plans, connection: connection, from: calendar.startOfDay(for: now), until: nil)
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    static func past(plans: [ProfilePlan], now: Date, calendar: Calendar = .current) -> [Self] {
        entries(plans: plans, connection: nil, from: .distantPast, until: calendar.startOfDay(for: now))
            .sorted { ($0.start, $0.id) > ($1.start, $1.id) }
    }

    /// The Home preview uses the already sorted agenda. Reconciliation still gets the full schedule.
    static func homeSchedule(_ agenda: [Self], now: Date, calendar: Calendar = .current) -> [Self] {
        guard let tomorrow = calendar.dateInterval(of: .day, for: now)?.end,
              let dayAfterTomorrow = calendar.date(byAdding: .day, value: 1, to: tomorrow) else { return [] }
        let today = agenda.prefix { $0.start < tomorrow }
        let next = agenda.dropFirst(today.count).prefix { $0.start < dayAfterTomorrow }.prefix(1)
        return Array(today) + Array(next)
    }

    private static func entries(plans: [ProfilePlan], connection: MeminaCalendarConnection?,
                                from start: Date, until end: Date?) -> [Self] {
        let excluded = Set(plans.filter { !$0.isConfirmed || $0.dismissedAt != nil }.map(\.id))
        let imported = (connection?.events ?? []).filter { event in
            event.end > start && (end.map { event.start < $0 } ?? true)
                && (event.planID.map { !excluded.contains($0) } ?? true)
        }.map {
            Self(id: "event-\($0.id)-\($0.start.timeIntervalSince1970)", title: $0.title, start: $0.start,
                 end: $0.end, allDay: $0.allDay, source: $0.calendar, location: $0.location, planID: $0.planID,
                 attendeeNames: $0.attendeeNames, notes: $0.notes, url: $0.url)
        }
        let importedPlanIDs = Set(imported.compactMap(\.planID))
        let local = plans.compactMap { plan -> Self? in
            guard plan.kind == .meeting, !excluded.contains(plan.id), !importedPlanIDs.contains(plan.id),
                  let date = plan.date, date >= start, end.map({ date < $0 }) ?? true,
                  connection?.contains(plan.id) != true else { return nil }
            return Self(id: plan.id.uuidString, title: plan.title, start: date, end: nil, allDay: false,
                        source: "memina", location: plan.location, planID: plan.id, notes: plan.notes)
        }
        return imported + local
    }
}

struct MeminaConnectionsPage: View {
    var body: some View {
        MeminaSubpage(title: String(memina: "Connections")) { Color.clear.accessibilityHidden(true) }
    }
}
