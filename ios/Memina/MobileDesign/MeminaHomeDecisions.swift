import SwiftUI

struct MeminaHomeDecisions: View {
    let store: PeopleStore
    let filter: MeminaTalkDateFilter
    let previewSource: (MeminaMeetingConversationSource) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let decisions = MeminaDecisions(talks: store.profileTalks, filter: filter)
        let emptyTitle = Text(memina: LocalizedStringResource("No decisions yet", table: "HomePlaceholders"))
        VStack(alignment: .leading, spacing: 8) {
            heading.meminaHomeArrival(.label)
            if decisions.saved.isEmpty {
                MeminaHomeEmptyState(title: emptyTitle, followedBySection: false)
                    .accessibilityIdentifier("home-decisions-empty")
                    .meminaHomeArrival(.row, order: 1)
            } else {
                TimelineView(.everyMinute) { tick in
                    let importance = store.importanceIndex(at: MeminaTestClock.fixtureNow(tick.date))
                    ForEach(Array(decisions.saved.prefix(2).enumerated()), id: \.element.id) { index, decision in
                        let score = importance.score(talkID: decision.id.talkID, resultID: decision.id.eventID)?.tenths
                        MeminaDecisionLink(decision: decision, store: store, score: score, previewSource: previewSource)
                            .meminaHomeArrival(.row, order: index + 1)
                    }
                }
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-decisions")
    }

    private var heading: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            MeminaHomeSectionTitle(text: Text(memina: LocalizedStringResource("Latest decisions", table: "HomePlaceholders")))
            NavigationLink(value: MeminaHomeSectionRoute.decisions) {
                MeminaHomeSectionAction(title: Text(memina: LocalizedStringResource("All decisions", table: "HomePlaceholders")))
            }
            .buttonStyle(T3HomeControlStyle())
            .frame(height: typeSize.isAccessibilitySize ? nil : MeminaHomeSectionLayout.headerHeight, alignment: .bottom)
            .accessibilityIdentifier("home-decisions-view-all")
            .layoutPriority(1)
        }
        .padding(.horizontal, MeminaHomeSectionLayout.layerInset * 3)
    }
}

struct MeminaDecisionsPage: View {
    let store: PeopleStore
    let previewSource: (MeminaMeetingConversationSource) -> Void
    @State private var showsHistory = false
    @Environment(\.calendar) private var calendar

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = MeminaTestClock.fixtureNow(tick.date, calendar: calendar)
            let decisions = MeminaDecisions(talks: store.profileTalks)
            let recent = decisions.recent(now: now, calendar: calendar)
            let importance = store.importanceIndex(at: now)
            let past = decisions.saved.dropFirst(recent.count)
            MeminaHomeSectionList(section: .decisions, revealsHistory: showsHistory && !past.isEmpty) {
                if recent.isEmpty {
                    MeminaHomeEmptyState(title: Text(memina: LocalizedStringResource("No decisions yet", table: "HomePlaceholders")))
                }
                groups(recent, now: now, importance: importance)
                if !past.isEmpty {
                    MeminaHomeHistory(section: .decisions, expanded: $showsHistory) {
                        groups(past, now: now, importance: importance)
                    }
                }
            }
        }
        .onChange(of: ObjectIdentifier(store)) { showsHistory = false }
    }

    private func groups(_ decisions: ArraySlice<MeminaDecision>, now: Date, importance: PlanImportanceIndex) -> some View {
        let days = Dictionary(grouping: decisions) { calendar.startOfDay(for: $0.saidAt) }
            .sorted { $0.key > $1.key }
        return ForEach(days, id: \.key) { date, entries in
            LazyVStack(alignment: .leading, spacing: 6) {
                Text(verbatim: ProfileCopy.date(date, format: calendar.isDate(date, equalTo: now, toGranularity: .year)
                                                ? "EEEE, MMM d" : "EEEE, MMM d, yyyy"))
                    .meminaText(.rowTitle)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                MeminaPagedRows(entries, pageSize: 12, identifier: "decisions-load-more-\(ProfileCopy.date(date, format: "yyyyMMdd"))") { decision in
                    let score = importance.score(talkID: decision.id.talkID, resultID: decision.id.eventID)?.tenths
                    MeminaDecisionLink(decision: decision, store: store, score: score, previewSource: previewSource)
                }
            }
        }
    }
}

struct MeminaDecisionLink: View {
    let decision: MeminaDecision
    let store: PeopleStore
    let score: Int?
    let previewSource: (MeminaMeetingConversationSource) -> Void

    var body: some View {
        Button {
            if let talk = store.profileTalks.first(where: { $0.id == decision.id.talkID }) {
                previewSource(.init(talk: talk, kind: .decision(decision), importance: score))
            }
        } label: {
            MeminaDecisionCard(decision: decision, score: score)
        }
        .buttonStyle(T3HomeControlStyle.sectionCard)
        .meminaPanel()
        .accessibilityIdentifier("decision-row-\(decision.id.eventID)")
    }
}

struct MeminaDecisionCard: View {
    let decision: MeminaDecision
    let score: Int?
    var inConversation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MeminaHomeSectionCardTitle(title: decision.title)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    source.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    status
                }
                VStack(alignment: .leading, spacing: 6) {
                    source
                    status.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .meminaText(.caption)
            .foregroundStyle(T3LoginTheme.muted)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }

    private var source: some View {
        HStack(spacing: 6) {
            MeminaSourceIcon().accessibilityHidden(true)
            MeminaSourceTimestamp(offset: decision.offset)
            if inConversation {
                MeminaDecisionTopic(decision: decision, showsLabel: true)
            } else {
                Text(verbatim: decision.talkTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if decision.needsReview {
            Text(memina: "Needs clarification")
                .foregroundStyle(T3LoginTheme.link)
                .fixedSize()
        } else {
            PlanImportanceMeter(tenths: score, showsUnrated: score == nil)
        }
    }
}

struct MeminaDecisionTopic: View {
    let decision: MeminaDecision
    var showsLabel = false

    var body: some View {
        if let topic = decision.topic, topic.localizedCaseInsensitiveCompare(decision.title) != .orderedSame {
            let text = showsLabel
                ? Text(memina: LocalizedStringResource("Topic: \(topic)", table: "Talks"))
                : Text(verbatim: topic)
            text
                .meminaText(.counter)
                .foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("decision-topic")
        }
    }
}
