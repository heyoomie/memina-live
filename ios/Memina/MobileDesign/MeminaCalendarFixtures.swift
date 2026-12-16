#if DEBUG
import Foundation

@MainActor final class MeminaCalendarFixtureAccess: MeminaCalendarAccess {
    var authorized = false
    let denied: Bool
    init(denied: Bool = false) { self.denied = denied }
    func request() async throws -> Bool { authorized = !denied; return authorized }
    func calendars() -> [MeminaCalendarSource] {
        var sources: [MeminaCalendarSource] = [.init(id: "personal", title: "Personal", account: "iCloud", writable: true),
         .init(id: "work", title: "Design studio", account: "Google", writable: true),
         .init(id: "team", title: "Team calendar", account: "Outlook", writable: false)]
        if MeminaLaunchOptions.current.contains(.calendarOtherFixture) {
            sources.append(.init(id: "subscription", title: "Birthdays", account: "Subscriptions", writable: false))
        }
        return sources
    }
    func events(in interval: DateInterval, calendars: Set<String>) -> [MeminaCalendarEvent] {
        let day = Calendar.current.startOfDay(for: .now)
        return calendars.contains("work") ? [.init(id: "review", title: "Weekly team catch-up", start: day.addingTimeInterval(11 * 3600),
            end: day.addingTimeInterval(11.5 * 3600), allDay: false, calendar: "Design studio", location: "Studio 2")] : []
    }
    func eventExists(_ id: String) -> Bool { false }
    func save(_ plan: ProfilePlan, calendarID: String, duration: Double, existingID: String?) throws -> String { "fixture-\(plan.id)" }
}
#endif
