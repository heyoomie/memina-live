import Foundation
import Observation

/// Everything Home shows, derived once from one set of inputs and passed down unchanged.
struct MeminaHomeContent {
    let data: MeminaHomeDashboardSnapshot
    let comparison: MeminaHomeComparison
    let shares: [MeminaHomePeopleShare]
    let day: MeminaHomePeopleDay
    let recent: MeminaRecentTalkPreview?

    init(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending], people: [PersonProfile], plans: [ProfilePlan],
         filter: MeminaTalkDateFilter, now: Date, calendar: Calendar = .current) {
        let overview = HomeOverview(talks: talks, pending: pending, now: now, calendar: calendar)
        data = MeminaHomeDashboardSnapshot(overview: overview, people: people, plans: plans, filter: filter)
        comparison = MeminaHomeComparison(overview: overview, people: people,
                                          date: filter.range?.upperBound ?? now, current: data)
        shares = MeminaHomePeopleShare.make(data)
        day = MeminaHomePeopleDay(data: data, calendar: calendar)
        recent = data.latestRecord.map { MeminaRecentTalkPreview(record: $0, plans: plans) }
    }
}

/// Keeps the last Home content while its inputs are unchanged.
/// Scrolling, the dock and other unrelated updates reuse it instead of re-reading every talk.
@MainActor final class MeminaHomeContentCache {
    private struct PendingKey: Equatable {
        let id: UUID, start: Date, duration: TimeInterval, job: UUID?, failed: Bool, imported: Bool?
    }
    private struct Key: Equatable {
        let store: ObjectIdentifier
        let revision: Int
        let hidden: Set<UUID>
        let pending: [PendingKey]
        let filter: MeminaTalkDateFilter
        let minute: Date
        let language: MeminaAppLanguage
    }
    private var key: Key?
    private var value: MeminaHomeContent?
    private(set) var builds = 0

    func content(store: PeopleStore, pending: [ConversationCaptureModel.Pending], filter: MeminaTalkDateFilter,
                 now: Date, calendar: Calendar = .current) -> MeminaHomeContent {
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let key = Key(store: ObjectIdentifier(store), revision: store.revision, hidden: store.pendingDeletionIDs,
                      pending: pending.map { PendingKey(id: $0.id, start: $0.startedAt, duration: $0.duration,
                                                        job: $0.jobID, failed: $0.failedOnServer, imported: $0.imported) },
                      filter: filter, minute: minute, language: MeminaLanguage.shared.current)
        if key == self.key, let value { return value }
        let content = MeminaHomeContent(talks: store.profileTalks, pending: pending, people: store.visiblePeople,
                                        plans: store.activeProfilePlans, filter: filter, now: now, calendar: calendar)
        self.key = key
        value = content
        builds += 1
        return content
    }
}

/// Only the backdrop reads this, so scrolling redraws the fade and nothing else.
@Observable final class MeminaHomeScrollFade {
    static let distance: CGFloat = 96
    var offset: CGFloat = 0
    var opacity: Double { Double(max(0, 1 - offset / Self.distance)) }
}
