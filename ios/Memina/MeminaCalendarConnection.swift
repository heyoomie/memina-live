import EventKit
import Foundation
import Observation

enum MeminaCalendarProvider: String, CaseIterable, Identifiable {
    case apple, google, outlook, other
    var id: String { rawValue }
    var title: String {
        switch self { case .apple: "Apple Calendar"; case .google: "Google Calendar"; case .outlook: "Outlook Calendar"; case .other: String(memina: "Other calendars") }
    }
    var summary: String {
        switch self {
        case .apple: String(memina: "Read and sync iPhone calendars")
        case .google: String(memina: "Read and sync Google calendars")
        case .outlook: String(memina: "Work meetings and shared calendars")
        case .other: String(memina: "Subscriptions and other accounts")
        }
    }
    static func identify(_ account: String) -> Self {
        let value = account.lowercased()
        if value.contains("google") || value.contains("gmail") { return .google }
        if value.contains("outlook") || value.contains("exchange") || value.contains("microsoft") { return .outlook }
        if value.contains("icloud") || value == "local" || value == "on my iphone" { return .apple }
        return .other
    }
}

struct MeminaCalendarSource: Identifiable, Equatable {
    let id: String
    let title: String
    let account: String
    let writable: Bool
    var providerOverride: MeminaCalendarProvider? = nil
    var provider: MeminaCalendarProvider { providerOverride ?? .identify(account) }
}

struct MeminaCalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calendar: String
    let location: String
    var planID: UUID?
    var attendeeNames: [String] = []
    var notes: String = ""
    var url: URL?
}

@MainActor protocol MeminaCalendarAccess {
    var authorized: Bool { get }
    func request() async throws -> Bool
    func calendars() -> [MeminaCalendarSource]
    func events(in interval: DateInterval, calendars: Set<String>) -> [MeminaCalendarEvent]
    func eventExists(_ id: String) -> Bool
    func save(_ plan: ProfilePlan, calendarID: String, duration: Double, existingID: String?) throws -> String
}

@MainActor final class MeminaEventKitAccess: MeminaCalendarAccess {
    private lazy var store = EKEventStore()
    var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    func request() async throws -> Bool { try await store.requestFullAccessToEvents() }
    func calendars() -> [MeminaCalendarSource] {
        guard authorized else { return [] }
        return store.calendars(for: .event).map {
            .init(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title, writable: $0.allowsContentModifications,
                  providerOverride: $0.source.sourceType == .exchange ? .outlook : ($0.source.sourceType == .local ? .apple : nil))
        }.sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }
    func events(in interval: DateInterval, calendars: Set<String>) -> [MeminaCalendarEvent] {
        guard authorized else { return [] }
        let chosen = store.calendars(for: .event).filter { calendars.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: chosen))
            .filter { $0.status != .canceled }.map { event in
                let names = (event.attendees ?? []).compactMap { attendee -> String? in
                    guard !attendee.isCurrentUser, attendee.participantStatus != .declined,
                          attendee.participantType != .room, attendee.participantType != .resource else { return nil }
                    return attendee.name
                }
                return .init(id: event.eventIdentifier, title: event.title ?? String(memina: "Untitled event"),
                             start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                             calendar: event.calendar.title, location: event.location ?? "", attendeeNames: names,
                             notes: event.notes ?? "", url: event.url)
            }
    }
    func eventExists(_ id: String) -> Bool { authorized && store.event(withIdentifier: id) != nil }
    func save(_ plan: ProfilePlan, calendarID: String, duration: Double, existingID: String?) throws -> String {
        guard authorized, let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications,
              let date = plan.date else { throw CalendarFailure.unavailable }
        let event: EKEvent
        if let existingID {
            guard let existing = store.event(withIdentifier: existingID),
                  existing.url == Self.planURL(plan.id) else { throw CalendarFailure.unavailable }
            event = existing
        } else { event = EKEvent(eventStore: store) }
        event.calendar = calendar; event.title = plan.title; event.startDate = date
        event.endDate = date.addingTimeInterval(duration); event.location = plan.location
        event.notes = plan.notes; event.url = Self.planURL(plan.id)
        try store.save(event, span: .thisEvent, commit: true)
        guard let id = event.eventIdentifier else { throw CalendarFailure.unavailable }
        return id
    }
    private static func planURL(_ id: UUID) -> URL { URL(string: "memina://meeting/\(id.uuidString)")! }
    enum CalendarFailure: LocalizedError {
        case unavailable
        var errorDescription: String? { String(memina: "This calendar is unavailable or cannot be edited") }
    }
}

/// Owns only memina-created events. It never deletes or rewrites unrelated calendar events.
@Observable @MainActor final class MeminaCalendarConnection {
    struct Link: Codable, Equatable {
        let eventID: String
        let calendarID: String
        let fingerprint: String
    }
    struct Settings: Codable {
        var connected = false
        var selected: Set<String> = []
        var destination: String?
        var automatic = false
        var duration = 3600.0
        var links: [String: Link] = [:]
        var disconnectedProviders: Set<String>?
        var enabledProviders: Set<String>?
    }
    private(set) var settings = Settings()
    private(set) var sources: [MeminaCalendarSource] = []
    private(set) var events: [MeminaCalendarEvent] = []
    private(set) var authorized = false
    private(set) var requesting = false
    var error: String?
    @ObservationIgnored private let access: (any MeminaCalendarAccess)?
    @ObservationIgnored private let defaults: UserDefaults?
    private(set) var loadedInterval: DateInterval?
    @ObservationIgnored private var browseInterval: DateInterval?
    @ObservationIgnored private var readsUpcomingEvents = false
    private static let key = "memina.calendarConnection.v1"
    var connected: Bool { settings.connected && authorized }
    var destinationName: String? { sources.first { $0.id == settings.destination }?.title }

    init(access: (any MeminaCalendarAccess)? = nil, defaults: UserDefaults? = nil) {
        self.access = access; self.defaults = defaults
        if let data = defaults?.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Settings.self, from: data) { settings = saved }
        // A disconnected calendar cannot contribute to app launch. Connect and refresh
        // read the current OS permission when the calendar is used.
        if settings.connected { authorized = access?.authorized == true }
    }
    func connect(provider: MeminaCalendarProvider? = nil) async {
        guard let access, !requesting else {
            if access == nil { error = String(memina: "Calendar access is available in the installed app") }
            return
        }
        requesting = true; error = nil
        defer { requesting = false }
        do {
            guard try await access.request() else {
                authorized = false; events = []; sources = []
                error = String(memina: "Allow full calendar access in iPhone Settings to connect"); return
            }
            authorized = true
            let available = access.calendars()
            if let provider {
                let ids = available.filter { $0.provider == provider }.map(\.id)
                guard !ids.isEmpty else { refresh(); return }
                if !settings.connected {
                    settings.selected = []
                    settings.destination = nil
                    settings.automatic = false
                    settings.enabledProviders = nil
                    settings.disconnectedProviders = Set(MeminaCalendarProvider.allCases.map(\.rawValue))
                }
                var enabled = settings.enabledProviders ?? []
                enabled.insert(provider.rawValue)
                settings.enabledProviders = enabled
                settings.disconnectedProviders?.remove(provider.rawValue)
                settings.selected.formUnion(ids)
            } else {
                settings.disconnectedProviders = nil
                if settings.selected.isEmpty { settings.selected = Set(available.map(\.id)) }
            }
            settings.connected = true
            persist(); refresh()
        } catch { self.error = String(memina: "Calendar access failed\nTry again") }
    }
    func disconnect() {
        settings.connected = false; settings.automatic = false
        sources = []; events = []; loadedInterval = nil; error = nil; persist()
    }
    func isConnected(_ provider: MeminaCalendarProvider) -> Bool {
        guard connected, settings.disconnectedProviders?.contains(provider.rawValue) != true else { return false }
        return sources.contains { source in
            source.provider == provider && (settings.enabledProviders?.contains(provider.rawValue) == true
                || settings.selected.contains(source.id) || (source.writable && settings.destination == source.id))
        }
    }
    func disconnect(_ provider: MeminaCalendarProvider) {
        let ids = Set(sources.filter { $0.provider == provider }.map(\.id))
        settings.disconnectedProviders = (settings.disconnectedProviders ?? []).union([provider.rawValue])
        settings.enabledProviders?.remove(provider.rawValue)
        settings.selected.subtract(ids)
        if let destination = settings.destination, ids.contains(destination) {
            settings.destination = nil; settings.automatic = false
        }
        persist(); refresh()
    }
    func browseWeek(containing date: Date, calendar: Calendar = .current) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return }
        guard browseInterval != week || loadedInterval != week else { return }
        browseInterval = week; refresh(now: date, calendar: calendar)
    }
    func select(_ id: String) {
        if settings.selected.contains(id) { settings.selected.remove(id) } else {
            settings.selected.insert(id)
            if let source = sources.first(where: { $0.id == id }) { settings.disconnectedProviders?.remove(source.provider.rawValue) }
        }
        persist(); refresh()
    }
    func setDestination(_ id: String?) {
        guard settings.destination != id else { return }
        if let id {
            guard allowsCalendar(id), sources.contains(where: { $0.id == id && $0.writable }) else { return }
        }
        settings.destination = id
        settings.automatic = false
        persist()
    }
    func setAutomatic(_ value: Bool) { settings.automatic = value; error = nil; persist() }
    func setDuration(_ value: Double) { settings.duration = value; persist() }
    func refreshForCurrentDay(now: Date, calendar: Calendar = .current) {
        readsUpcomingEvents = false
        guard loadedInterval != calendar.dateInterval(of: .day, for: now) else { return }
        refresh(now: now, calendar: calendar)
    }
    func refreshForHomeAgenda(now: Date, calendar: Calendar = .current) {
        readsUpcomingEvents = true
        guard loadedInterval != eventInterval(now: now, calendar: calendar) else { return }
        refresh(now: now, calendar: calendar)
    }
    private func eventInterval(now: Date, calendar: Calendar) -> DateInterval {
        if let browseInterval { return browseInterval }
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: readsUpcomingEvents ? 7 : 1, to: start)!
        return DateInterval(start: start, end: end)
    }
    func refresh(now: Date = .now, calendar: Calendar = .current) {
        authorized = access?.authorized == true
        guard connected, let access else { events = []; sources = []; loadedInterval = nil; return }
        sources = access.calendars()
        let interval = eventInterval(now: now, calendar: calendar)
        loadedInterval = interval
        let allowed = Set(sources.filter { allowsCalendar($0.id) }.map(\.id))
        let visibleIDs = settings.selected.intersection(allowed)
        let visible = visibleIDs.isEmpty ? [] : access.events(in: interval, calendars: visibleIDs)
        // Reconcile only memina's own meetings from hidden calendars, never their unrelated events.
        let hidden = Set(settings.links.values.map(\.calendarID)).intersection(allowed).subtracting(visibleIDs)
        let ownedIDs = Set(settings.links.values.map(\.eventID))
        let owned = hidden.isEmpty ? [] : access.events(in: interval, calendars: hidden).filter { ownedIDs.contains($0.id) }
        events = (visible + owned).map { event in
            var event = event
            event.planID = settings.links.first { $0.value.eventID == event.id }.flatMap { UUID(uuidString: $0.key) }
            return event
        }.sorted { $0.start < $1.start }
    }
    func synchronize(plans: [ProfilePlan], now: Date = .now, includeNew: Bool = false) {
        guard connected, let access else { return }
        error = nil
        let start = Calendar.current.startOfDay(for: now)
        for plan in plans where Self.eligible(plan) {
            let key = plan.id.uuidString
            if let link = settings.links[key] {
                guard allowsCalendar(link.calendarID) else { continue }
                // An external deletion stays deleted. Unchanged local plans never overwrite external edits.
                guard access.eventExists(link.eventID), link.fingerprint != Self.fingerprint(plan) else { continue }
                save(plan, calendarID: link.calendarID, existingID: link.eventID)
            } else if settings.automatic || includeNew, let destination = settings.destination, allowsCalendar(destination), let date = plan.date, date >= start {
                save(plan, calendarID: destination, existingID: nil)
            }
        }
        refresh(now: now)
    }
    func export(_ plan: ProfilePlan) {
        guard connected, Self.eligible(plan), let destination = settings.destination, allowsCalendar(destination) else {
            error = String(memina: "Calendar sync is not set up on this iPhone"); return
        }
        let existing = settings.links[plan.id.uuidString]
        if let existing {
            guard allowsCalendar(existing.calendarID) else { return }
            if access?.eventExists(existing.eventID) == true { return }
        }
        save(plan, calendarID: destination, existingID: nil); refresh()
    }
    func contains(_ id: UUID) -> Bool {
        guard let link = settings.links[id.uuidString] else { return false }
        return connected && allowsCalendar(link.calendarID) && access?.eventExists(link.eventID) == true
    }
    private func allowsCalendar(_ id: String) -> Bool {
        guard let source = sources.first(where: { $0.id == id }) else { return false }
        return settings.disconnectedProviders?.contains(source.provider.rawValue) != true
    }
    private func save(_ plan: ProfilePlan, calendarID: String, existingID: String?) {
        guard let access else { return }
        do {
            let id = try access.save(plan, calendarID: calendarID, duration: settings.duration, existingID: existingID)
            settings.links[plan.id.uuidString] = .init(eventID: id, calendarID: calendarID, fingerprint: Self.fingerprint(plan))
            persist()
        } catch { self.error = String(memina: "Could not sync \(plan.title)\nCheck that the calendar still exists in the Calendar app and allows changes") }
    }
    static func eligible(_ plan: ProfilePlan) -> Bool {
        plan.kind == .meeting && plan.isConfirmed && !plan.isDone && plan.dismissedAt == nil && plan.date != nil
    }
    private static func fingerprint(_ plan: ProfilePlan) -> String {
        // Length-delimited components avoid separator collisions without storing source recordings.
        [plan.title, String(plan.date?.timeIntervalSince1970 ?? 0), plan.location, plan.notes]
            .map { "\($0.utf8.count):\($0)" }.joined()
    }
    private func persist() { if let data = try? JSONEncoder().encode(settings) { defaults?.set(data, forKey: Self.key) } }
}
