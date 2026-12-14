import Observation
import SwiftUI
import UserNotifications

struct MeminaMeetingReminderTarget: Hashable {
    let id: String
    let title: String
    let start: Date
    let fromCalendar: Bool
    let kind: ProfilePlanKind

    init(_ entry: MeminaAgendaEntry) {
        id = entry.id
        title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(memina: "Meeting") : entry.title
        start = entry.start
        fromCalendar = entry.end != nil
        kind = .meeting
    }

    init?(localPlan plan: ProfilePlan) {
        guard plan.kind.isActive, plan.isConfirmed, !plan.isDone, plan.dismissedAt == nil,
              plan.taskDueDateOnly != true, let date = plan.date else { return nil }
        id = plan.id.uuidString
        title = plan.title
        start = date
        fromCalendar = false
        kind = plan.kind
    }
}

enum MeminaMeetingReminderTime: Int, CaseIterable, Identifiable {
    case start = 0, five = 5, fifteen = 15, thirty = 30

    var id: Int { rawValue }

    var label: String {
        if self == .start {
            return String(memina: LocalizedStringResource("At meeting start", table: "HomePlaceholders"))
        }
        return String(memina: LocalizedStringResource("\(rawValue) min before", table: "HomePlaceholders"))
    }

    func date(for target: MeminaMeetingReminderTarget) -> Date {
        target.start.addingTimeInterval(-60 * Double(rawValue))
    }

    static func available(for target: MeminaMeetingReminderTarget, now: Date) -> [Self] {
        allCases.filter { $0.date(for: target) > now }
    }
}

enum MeminaMeetingReminderChoice: Equatable {
    case preset(MeminaMeetingReminderTime)
    case custom(Date)

    var label: String {
        switch self {
        case let .preset(timing): timing.label
        case let .custom(date): ProfileCopy.date(date, format: "MMM d, HH:mm")
        }
    }

    func date(for target: MeminaMeetingReminderTarget) -> Date {
        switch self {
        case let .preset(timing): timing.date(for: target)
        case let .custom(date): date
        }
    }

    func isAvailable(for target: MeminaMeetingReminderTarget, now: Date) -> Bool {
        let time = date(for: target)
        return time > now && time <= target.start
    }
}

@Observable @MainActor final class MeminaMeetingReminders {
    enum Scope: Hashable {
        case library, demo, preview

        var prefix: String? {
            switch self {
            case .library: "memina.meeting-reminder."
            case .demo: "memina.demo-meeting-reminder."
            case .preview: nil
            }
        }
    }

    struct Presentation {
        let target: MeminaMeetingReminderTarget
        let scope: Scope
        let now: Date
        let frame: CGRect

        var currentTime: Date { scope == .preview ? now : .now }
    }

    enum CalendarScope: Equatable {
        case disconnected, loading, visible(DateInterval)
    }

    struct Agenda: Equatable {
        let scope: Scope
        let targets: [MeminaMeetingReminderTarget]
        let calendar: CalendarScope
        let localIsAuthoritative: Bool
    }

    enum Failure: Error { case notificationsOff, expired, busy }

    private struct Selection: Equatable {
        let choice: MeminaMeetingReminderChoice
        let start: Date
    }

    var presentation: Presentation?
    private var selections: [Scope: [String: Selection]] = [:]
    private(set) var isUpdating = false
    private var revision = 0
    private var latestAgenda: Agenda?
    private static let presenter = MeminaMeetingNotificationPresenter()
    private var center: UNUserNotificationCenter { .current() }

    static func installPresenter() {
        UNUserNotificationCenter.current().delegate = presenter
    }

    func selection(for target: MeminaMeetingReminderTarget, now: Date, scope: Scope) -> MeminaMeetingReminderChoice? {
        guard let saved = selections[scope]?[target.id], saved.start == target.start,
              saved.choice.isAvailable(for: target, now: now) else { return nil }
        return saved.choice
    }

    func set(_ choice: MeminaMeetingReminderChoice, target: MeminaMeetingReminderTarget, now: Date, scope: Scope) async throws {
        guard !isUpdating else { throw Failure.busy }
        guard choice.isAvailable(for: target, now: now) else { throw Failure.expired }
        let saved = Selection(choice: choice, start: target.start)
        guard let prefix = scope.prefix else {
            selections[scope, default: [:]][target.id] = saved
            return
        }
        isUpdating = true
        revision += 1
        let agendaBeforeSaving = latestAgenda
        defer {
            isUpdating = false
            if let latestAgenda, latestAgenda != agendaBeforeSaving {
                Task { await reconcile(latestAgenda) }
            }
        }

        let authorization = await center.notificationSettings().authorizationStatus
        let allowed: Bool
        switch authorization {
        case .notDetermined: allowed = try await center.requestAuthorization(options: [.alert, .sound])
        case .authorized, .provisional, .ephemeral: allowed = true
        default: allowed = false
        }
        guard allowed else { throw Failure.notificationsOff }
        try await queue(choice, for: target, prefix: prefix)
        selections[scope, default: [:]][target.id] = saved
    }

    func remove(_ target: MeminaMeetingReminderTarget, scope: Scope) {
        guard !isUpdating else { return }
        if let prefix = scope.prefix {
            revision += 1
            center.removePendingNotificationRequests(withIdentifiers: [prefix + target.id])
        }
        selections[scope]?[target.id] = nil
    }

    func reconcile(_ agenda: Agenda) async {
        latestAgenda = agenda
        guard !isUpdating, let prefix = agenda.scope.prefix else { return }
        let currentRevision = revision
        let requests = await center.pendingNotificationRequests()
        guard revision == currentRevision, !isUpdating, !Task.isCancelled else { return }
        let targets = Dictionary(agenda.targets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Date.now
        isUpdating = true
        defer { isUpdating = false }
        var valid: [String: Selection] = [:]
        var outdated: [String] = []

        for request in requests where request.identifier.hasPrefix(prefix) {
            let id = String(request.identifier.dropFirst(prefix.count))
            let data = request.content.userInfo
            guard let stamp = data["start"] as? Double, let fromCalendar = data["calendarEvent"] as? Bool else { continue }
            let choice: MeminaMeetingReminderChoice
            if let fire = data["fireDate"] as? Double {
                choice = .custom(Date(timeIntervalSince1970: fire))
            } else if let minutes = data["lead"] as? Int, let timing = MeminaMeetingReminderTime(rawValue: minutes) {
                choice = .preset(timing)
            } else { continue }
            let start = Date(timeIntervalSince1970: stamp)
            let savedTitle = data["meetingTitle"] as? String ?? request.content.body
            if let target = targets[id], choice.isAvailable(for: target, now: now) {
                if start != target.start || savedTitle != target.title {
                    do { try await queue(choice, for: target, prefix: prefix) }
                    catch { continue }
                }
                valid[id] = Selection(choice: choice, start: target.start)
            } else if targets[id] != nil || (fromCalendar ? calendarIsAuthoritative(agenda.calendar, at: start) : agenda.localIsAuthoritative) {
                outdated.append(request.identifier)
            } else {
                valid[id] = Selection(choice: choice, start: start)
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: outdated)
        selections[agenda.scope] = valid
        if let latestAgenda, latestAgenda != agenda {
            Task { await reconcile(latestAgenda) }
        }
    }

    private func calendarIsAuthoritative(_ scope: CalendarScope, at start: Date) -> Bool {
        switch scope {
        case .disconnected: true
        case .loading: false
        case let .visible(interval): interval.contains(start)
        }
    }

    private func queue(_ choice: MeminaMeetingReminderChoice, for target: MeminaMeetingReminderTarget, prefix: String) async throws {
        let time = choice.date(for: target)
        let delay = time.timeIntervalSinceNow
        guard delay > 0, time <= target.start else { throw Failure.expired }
        let content = UNMutableNotificationContent()
        content.title = target.kind == .task ? String(memina: LocalizedStringResource("Task reminder", table: "HomeDrafts"))
            : String(memina: LocalizedStringResource("Meeting reminder", table: "HomePlaceholders"))
        content.body = target.title
        content.sound = .default
        var data: [String: Any] = ["start": target.start.timeIntervalSince1970,
                                   "calendarEvent": target.fromCalendar, "meetingTitle": target.title]
        switch choice {
        case let .preset(timing): data["lead"] = timing.rawValue
        case let .custom(date): data["fireDate"] = date.timeIntervalSince1970
        }
        content.userInfo = data
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        try await center.add(UNNotificationRequest(identifier: prefix + target.id, content: content, trigger: trigger))
    }
}

private final class MeminaMeetingNotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        let id = notification.request.identifier
        return id.hasPrefix("memina.meeting-reminder.") || id.hasPrefix("memina.demo-meeting-reminder.")
            ? [.banner, .list, .sound] : []
    }
}
