import SwiftUI

/// The original Home summary above the current cards.
struct MeminaHomeRecordingSummary: View {
    let selectTab: (AppTab) -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var summary = MeminaHomeSummaryCache()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let store = session.people
            let data = summary.content(store: store, pending: store.isDemo ? [] : session.pendingRecordings,
                                        filter: session.libraryDateFilter, now: tick.date)
            VStack(alignment: .leading, spacing: 0) {
                duration(data)
                    .meminaHomeArrival(.label, order: 1)
                actions(data)
            }
        }
        .padding(.top, 3)
        .foregroundStyle(T3LoginTheme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.meminaGlyphAccent, T3LoginTheme.primary)
    }

    private func duration(_ data: MeminaHomeSummary) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
        let value = MeminaDurationFormat.standard(data.seconds)
        let caption = data.recordedLabel()
        return layout {
            Text(value)
                .meminaText(.metric)
                .monospacedDigit()
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(32.0 / 44.0)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .meminaGlyphRoll(data.seconds)
                .accessibilityIdentifier("home-recorded-duration")
                .accessibilityLabel("\(value) recorded")
            Text(verbatim: caption).meminaText(.secondary)
                .foregroundStyle(T3LoginTheme.muted)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, typeSize.isAccessibilitySize ? 0 : 9)
                .frame(minWidth: 80, maxWidth: .infinity,
                       alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
                .accessibilityIdentifier("home-recorded-period")
        }
    }

    private func actions(_ data: MeminaHomeSummary) -> some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 16) { summaryLinks(data) }
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 0) { summaryLinks(data) }
        }
        .meminaText(.navigation)
        .buttonStyle(T3HomeControlStyle())
    }

    @ViewBuilder private func summaryLinks(_ data: MeminaHomeSummary) -> some View {
        Button { selectTab(.conversations) } label: {
            HStack(spacing: 7) {
                MeminaInlineIcon("audio-lines", beside: .navigation)
                Text("\(data.talks) talks").meminaGlyphRoll(data.talks)
                T3LoginIcon(name: "chevron-right", size: 16)
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityIdentifier("home-talks")
        .meminaHomeArrival(.icon, order: 2)
        Button { selectTab(.people) } label: {
            HStack(spacing: 8) {
                if data.people == 0 {
                    MeminaInlineIcon("users", beside: .navigation)
                } else {
                    participantAvatars(data.avatars)
                }
                Text("\(data.people) people").meminaGlyphRoll(data.people)
                T3LoginIcon(name: "chevron-right", size: 16)
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityIdentifier("home-people")
        .accessibilityLabel("\(data.people) identified people")
        .meminaHomeArrival(.icon, order: 3)
    }

    private func participantAvatars(_ participants: [PersonProfile]) -> some View {
        let size: CGFloat = 23
        let radius = size * 0.31
        return HStack(spacing: -7) {
            ForEach(participants) { participant in
                T3HomeAvatar(recipe: participant.avatar, photoData: participant.photoData, size: size, radius: radius)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(T3LoginTheme.background, lineWidth: 1.5)
                    }
            }
        }
        .accessibilityHidden(true)
    }
}

struct MeminaHomeSummary: Equatable {
    let seconds: TimeInterval
    let talks: Int
    let participantIDs: Set<UUID>
    var people: Int { participantIDs.count }
    let avatars: [PersonProfile]
    let periodStart: Date
    let singleDay: Bool

    init(_ snapshot: MeminaHomeDashboardSnapshot) {
        seconds = snapshot.seconds
        talks = snapshot.records.count
        participantIDs = Set(snapshot.participants.map(\.id))
        avatars = snapshot.participants.prefix(3).map(\.person)
        periodStart = snapshot.interval.start
        singleDay = snapshot.singleDay
    }

    func recordedLabel() -> String {
        MeminaHomeDashboardSnapshot.recordedLabel(start: periodStart, singleDay: singleDay)
    }
}

/// Keeps the headline counts and avatars available through repeated Home layouts.
@MainActor final class MeminaHomeSummaryCache {
    private struct PendingKey: Equatable {
        let id: UUID
        let start: Date
        let length: TimeInterval
        let imported: Bool?
    }

    private struct Inputs: Equatable {
        let revision: Int
        let hiddenPeople: Set<UUID>
        let pending: [PendingKey]
        let filter: MeminaTalkDateFilter
        let calendar: Calendar
    }

    private weak var store: PeopleStore?
    private var inputs: Inputs?
    private struct Entry {
        let time: Date
        let periodEnd: Date
        let summary: MeminaHomeSummary
        var lastFinish: Date?
    }

    private var entry: Entry?

    func content(store: PeopleStore, pending: [ConversationCaptureModel.Pending], filter: MeminaTalkDateFilter,
                 now: Date, calendar: Calendar = .current) -> MeminaHomeSummary {
        let inputs = Inputs(revision: store.revision, hiddenPeople: store.pendingDeletionIDs, pending: pending.map {
            PendingKey(id: $0.id, start: $0.startedAt, length: $0.duration, imported: $0.imported)
        }, filter: filter, calendar: calendar)
        var lastFinish: Date?
        if self.store === store, self.inputs == inputs, let entry {
            if now == entry.time { return entry.summary }
            lastFinish = entry.lastFinish
            if calendar.isDate(now, inSameDayAs: entry.time) {
                // A past period stops accumulating at its end even if newer recordings exist.
                let lastEnd = lastFinish ?? Self.lastFinish(talks: store.profileTalks, pending: pending)
                lastFinish = lastEnd
                self.entry?.lastFinish = lastEnd
                let stableTime = min(lastEnd, entry.periodEnd)
                if entry.time >= stableTime, now >= stableTime { return entry.summary }
            }
        }

        let data = MeminaHomeDashboardSnapshot(talks: store.profileTalks, pending: pending, people: store.visiblePeople,
                                               filter: filter, now: now, calendar: calendar)
        let summary = MeminaHomeSummary(data)
        self.store = store
        self.inputs = inputs
        entry = Entry(time: now, periodEnd: data.interval.end, summary: summary, lastFinish: lastFinish)
        return summary
    }

    private static func lastFinish(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending]) -> Date {
        var last = Date.distantPast
        for index in talks.indices {
            let duration = TalksOverview.validDuration(talks[index].duration)
            if duration > 0 { last = max(last, talks[index].startedAt.addingTimeInterval(duration)) }
        }
        for index in pending.indices where pending[index].imported != true {
            let duration = TalksOverview.validDuration(pending[index].duration)
            if duration > 0 { last = max(last, pending[index].startedAt.addingTimeInterval(duration)) }
        }
        return last
    }
}
