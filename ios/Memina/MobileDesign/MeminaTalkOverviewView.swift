import SwiftUI

/// Developer recovery for results that failed or never arrived. Present only when a server
/// workspace can actually retry; checking reads existing server work first.
struct MeminaTalkOverviewRecovery {
    let summaryBusy: Bool
    let analysisBusy: Bool
    let enabled: Bool
    /// Shown once when a recovery action is unavailable.
    let disabledReason: String?
    let error: String?
    let retrySummary: (_ retryFailed: Bool) -> Void
    let retryAnalysis: () -> Void
}

struct MeminaTalkOverviewView: View {
    let content: MeminaTalkDetailContent
    let store: PeopleStore
    let decisions: [MeminaDecision]
    let planGroups: [MeminaTalkResultGroup]
    var recovery: MeminaTalkOverviewRecovery? = nil
    let openPerson: (UUID) -> Void
    let openSource: (MeminaTalkOverviewContent.Source) -> Void
    let openDecision: (MeminaDecision) -> Void
    let openPlan: (UUID) -> Void
    let participantActions: (MeminaTalkParticipantSelection, CGRect) -> Void
    @State private var participantPage = MeminaPageWindow(size: 6)
    @State private var participantsExpanded = false
    @State private var participantDetailsHeight: CGFloat?
    @ScaledMetric(relativeTo: .body) private var wordSpace: CGFloat = 4.5
    @ScaledMetric(relativeTo: .body) private var bulletInset: CGFloat = 8
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduceMotion: Bool { appReduced }
    /// The summary as last shown, word by word, and what its latest rewrite changed (placement 35).
    @State private var summaryWords: [String] = []
    @State private var summaryChanges: [Int: Set<Int>] = [:]
    @State private var summaryRewrite = SummaryRewrite()
    private struct SummaryRewrite: Equatable { var count = 0; var everything = true }
    private var talk: ProfileTalk { content.talk }
    private var voices: TalkVoicesContent { content.voices }
    private var summaryPoints: [MeminaTalkOverviewContent.Paragraph] { content.overview.sections.flatMap(\.points) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    MeminaTalkTitleBlock(talk: talk)
                    participants
                }
                summary
                ForEach(planGroups) { group in planSection(group) }
                if !decisions.isEmpty { decisionSection }
                if let recovery, showsAnalysisRecovery { analysisRecovery(recovery) }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityIdentifier("talk-overview-scroll")
    }

    private var decisionSection: some View {
        let ordered = decisions.sorted { first, second in
            if first.needsReview != second.needsReview { return !first.needsReview }
            return first.offset < second.offset
        }
        return MeminaTalkOverviewResultSection(kind: .decision, items: ordered) { decision in
            Button { openDecision(decision) } label: {
                MeminaDecisionCard(decision: decision,
                    score: store.importanceIndex(at: MeminaTestClock.fixtureNow())
                        .score(talkID: decision.id.talkID, resultID: decision.id.eventID)?.tenths,
                    inConversation: true)
            }
            .accessibilityIdentifier(decision.needsReview
                                     ? "talk-decision-review" : "talk-overview-result-\(decision.id.eventID)")
        }
    }

    private func planSection(_ group: MeminaTalkResultGroup) -> some View {
        MeminaTalkOverviewResultSection(kind: group.kind, items: group.items) { item in
            Button { openPlan(item.id) } label: {
                MeminaTalkOverviewPlanCard(item: item, kind: group.kind, store: store)
            }
            .accessibilityIdentifier("talk-overview-plan-\(item.id)")
        }
    }

    private var participants: some View {
        VStack(alignment: .leading, spacing: 0) {
            if voices.voices.isEmpty {
                Text(memina: "Participants").meminaText(.label)
                    .foregroundStyle(T3LoginTheme.link).accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 12)
                MeminaEmptyCard(title: Text(memina: "Participants not identified"))
            } else {
                let shown = Array(voices.voices.prefix(2))
                let extra = voices.voices.count - shown.count
                Button {
                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                        participantsExpanded.toggle()
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(memina: "Participants").meminaText(.caption)
                            .foregroundStyle(T3LoginTheme.muted)
                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                ForEach(shown) { voice in
                                    PersonAvatar(recipe: voice.avatar, photoData: voice.photoData, size: 20)
                                }
                            }.accessibilityHidden(true)
                            Text(verbatim: shown.map(\.name).joined(separator: ", "))
                                .meminaText(.navigation).meminaBalancedLines()
                                .contentTransition(.opacity)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if extra > 0 {
                                Text("+\(extra)").meminaText(.caption).monospacedDigit()
                                    .foregroundStyle(T3LoginTheme.muted)
                            }
                            T3LoginIcon(name: "chevron-down", size: 14)
                                .foregroundStyle(T3LoginTheme.muted)
                                .rotationEffect(.degrees(participantsExpanded ? 180 : 0))
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(opensPopup: true, hoverFeedback: false))
                .accessibilityLabel(Text("Participants"))
                .accessibilityValue(shown.map(\.name).joined(separator: ", "))
                .accessibilityHint(participantsExpanded ? Text("Hides the details")
                    : extra > 0 ? Text("Show \(extra) more participants") : Text("Shows the details"))
                .accessibilityIdentifier(participantsExpanded ? "talk-overview-participants-less" : "talk-overview-participants-show")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(voices.voices.prefix(participantPage.limit).enumerated()), id: \.element.id) { index, voice in
                        let stats = content.stats[voice.id]
                            ?? MeminaTalkParticipantStats(voice: voice, lines: voices.lines, duration: talk.duration)
                        MeminaTalkParticipantCard(voice: voice, stats: stats, openProfile: profileAction(voice),
                                                  openSettings: { participantActions(.init(voice), $0) })
                            .meminaGlyphArrival(participantPage.arrivalOrder(index))
                    }
                    MeminaPageFooter(page: participantPage, total: voices.voices.count,
                                     identifier: "talk-overview-participants-more", t3: true)
                }
                .padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    participantDetailsHeight = height
                }
                // Clip the same measured rows in both directions so a second tap reverses in place.
                .frame(height: participantsExpanded ? participantDetailsHeight : 0, alignment: .top)
                .clipped()
                .allowsHitTesting(participantsExpanded)
                .accessibilityHidden(!participantsExpanded)
                if !voices.overlapLineIDs.isEmpty {
                    Text("Some voices overlap").meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted).padding(.top, 4)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-overview-participants")
    }

    private func profileAction(_ voice: TalkVoicesContent.Voice) -> (() -> Void)? {
        guard voice.kind == .person, let id = UUID(uuidString: voice.id),
              store.people.contains(where: { $0.id == id }) else { return nil }
        return { openPerson(id) }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text(memina: "Summary").meminaText(.label)
                    .accessibilityAddTraits(.isHeader)
            } icon: {
                MeminaInlineIcon("file-text", beside: .label)
            }
            .foregroundStyle(T3LoginTheme.link)
            // A summary that arrives while the talk is open settles out of the glyph field; one
            // written again settles only the words that changed.
            VStack(alignment: .leading, spacing: 12) {
                ForEach(content.overview.sections) { section in
                    summarySection(section)
                }
            }
            .keyframeAnimator(initialValue: 2.0, trigger: summaryRewrite) { [reduceMotion, everything = summaryRewrite.everything] view, value in
                let shown = reduceMotion ? 2 : value
                view.textRenderer(MeminaGlyphChangeRenderer(value: shown, tick: Int(shown * 16), everything: everything))
                    .environment(\.meminaGlyphSettling, shown < 1)
            } keyframes: { [everything = summaryRewrite.everything] _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    LinearKeyframe(1.0, duration: everything ? 1.3 : 0.8)
                    LinearKeyframe(2.0, duration: everything ? 0.01 : 0.9)
                }
            }
            .onChange(of: summaryPoints.map(\.text), initial: true) { old, new in
                rewriteSummary(first: old == new)
            }
            .padding(.top, content.overview.sections.isEmpty ? 0 : 12)
            // The recovery line already names the failure or the work in progress.
            if content.overview.sections.isEmpty, !summaryRecoveryExplains {
                Group {
                    if recovery != nil && talk.summaryStatus != "completed" {
                        Text(verbatim: content.overview.emptyMessage)
                            .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                    } else {
                        MeminaSummaryPlaceholder(status: talk.summaryStatus, message: content.overview.emptyMessage)
                    }
                }
                    .padding(.top, 16)
                    .accessibilityIdentifier("talk-overview-summary-status")
            }
            if let recovery { summaryRecovery(recovery) }
            if !content.overview.sections.isEmpty {
                Rectangle()
                    .fill(T3LoginTheme.border)
                    .frame(height: 1)
                    .padding(.top, 16)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-overview-summary")
    }

    private func summarySection(_ section: MeminaTalkOverviewContent.Section) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = section.title, !title.isEmpty {
                Text(verbatim: title)
                    .meminaText(.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("talk-overview-summary-heading-\(section.id)")
            }
            ForEach(section.points) { point in
                HStack(alignment: .top, spacing: 9) {
                    Circle().fill(T3LoginTheme.muted).frame(width: 4, height: 4)
                        .padding(.top, bulletInset).accessibilityHidden(true)
                    narrative(point, changed: summaryChanges[point.id] ?? [])
                }
            }
            if let point = section.points.first, !section.sources.isEmpty {
                MeminaChatTextFlow {
                    Text(memina: "Transcript")
                        .meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                    ForEach(section.sources) { source in
                        sourcePill(source, paragraph: point.id).chatWordGap(7)
                    }
                }
                .padding(.leading, 13)
            }
        }
    }

    /// The words of a paragraph as the rewrite compares them: its plain words, or the words between its sources.
    private func summaryUnits(_ paragraph: MeminaTalkOverviewContent.Paragraph) -> [String] {
        paragraph.tokens.contains(where: { $0.source != nil })
            ? paragraph.tokens.filter { $0.source == nil }.map(\.text) : MeminaWordChanges.words(paragraph.text)
    }

    private func rewriteSummary(first: Bool) {
        let paragraphs = summaryPoints
        let units = paragraphs.map(summaryUnits)
        defer { summaryWords = units.flatMap { $0 } }
        guard !first else { return }
        if summaryWords.isEmpty {
            summaryChanges = [:]
            summaryRewrite = SummaryRewrite(count: summaryRewrite.count + 1, everything: true)
        } else {
            let changed = MeminaWordChanges.changed(from: summaryWords, to: units)
            summaryChanges = Dictionary(zip(paragraphs.map(\.id), changed), uniquingKeysWith: { first, _ in first })
            summaryRewrite = SummaryRewrite(count: summaryRewrite.count + 1, everything: false)
        }
    }

    @ViewBuilder
    private func narrative(_ paragraph: MeminaTalkOverviewContent.Paragraph, changed: Set<Int>) -> some View {
        if paragraph.tokens.contains(where: { $0.source != nil }) {
            let words = Dictionary(paragraph.tokens.filter { $0.source == nil }.enumerated().map { ($1.id, $0) },
                                   uniquingKeysWith: { first, _ in first })
            MeminaChatTextFlow {
                ForEach(paragraph.tokens) { token in
                    if let source = token.source {
                        sourcePill(source, paragraph: paragraph.id)
                            .chatWordGap(token.hasSpace ? wordSpace : 0)
                    } else {
                        let word = Text(token.text)
                        (changed.contains(words[token.id] ?? -1) ? word.customAttribute(MeminaGlyphChangedWord()) : word)
                            .meminaText(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .chatWordGap(token.hasSpace ? wordSpace : 0)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(paragraph.text)
            .accessibilityIdentifier("talk-overview-paragraph-\(paragraph.id)")
        } else {
            MeminaWordChanges.marked(paragraph.text, changed: changed)
                .meminaText(.body).meminaBalancedLines()
                .meminaSelectableWhenSettled().fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("talk-overview-paragraph-\(paragraph.id)")
        }
    }

    /// The same timestamp always opens the passage, including when analysis found a draft.
    private func sourcePill(_ source: MeminaTalkOverviewContent.Source, paragraph: Int) -> some View {
        Button { openSource(source) } label: {
            Text(TalkVoicesContent.timestamp(source.time))
                .meminaText(.counter).monospacedDigit()
                .foregroundStyle(T3LoginTheme.text)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(T3LoginTheme.input, in: .rect(cornerRadius: MeminaMobileCorners.control))
                .padding(.vertical, 12).padding(.horizontal, 3)
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, hoverFeedback: false))
        .padding(.vertical, -12).padding(.horizontal, -3)
        .accessibilityLabel(TalkVoicesContent.spokenTime(source.time) + ", " + source.excerpt)
        .accessibilityHint("Open this passage in the transcript")
        .accessibilityIdentifier("talk-overview-source-\(paragraph)-\(source.id)")
    }

    // MARK: Recovery

    @ViewBuilder private func summaryRecovery(_ recovery: MeminaTalkOverviewRecovery) -> some View {
        if talk.summaryStatus != "completed" {
            VStack(alignment: .leading, spacing: 4) {
                // Retry clears the failure away in glyphs and shows the work in progress instead.
                ZStack(alignment: .topLeading) {
                    if let work = summaryWork(recovery) {
                        MeminaGlyphProgressLabel(title: work.title, share: work.share)
                            .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                            .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.35)))
                            .accessibilityIdentifier("talk-overview-summary-progress")
                    } else if talk.summaryStatus == "failed" {
                        MeminaErrorMessage(title: String(memina: "Couldn’t prepare summary"))
                            .transition(.meminaGlyphCrumble(reduceMotion: reduceMotion))
                    } else if let error = talk.summaryError?.message, !error.isEmpty {
                        Text(error).meminaText(.caption).foregroundStyle(T3LoginTheme.error)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.meminaGlyphCrumble(reduceMotion: reduceMotion))
                    }
                }
                if recovery.enabled || recovery.summaryBusy {
                    recoveryButton(recovery.summaryBusy ? "Checking summary" : talk.summaryStatus == "failed" ? "Retry summary" : "Check summary",
                                   enabled: recovery.enabled, identifier: "talk-overview-summary-retry") {
                        recovery.retrySummary(talk.summaryStatus == "failed")
                    }
                }
                // Explain the unavailable action once, below the last affected section.
                if !showsAnalysisRecovery { disabledReason(recovery, identifier: "talk-overview-disabled-reason") }
            }
            .padding(.top, 16)
        }
    }

    private func analysisRecovery(_ recovery: MeminaTalkOverviewRecovery) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Retry clears the failure away in glyphs and shows the work in progress instead.
            ZStack(alignment: .topLeading) {
                if let work = analysisWork(recovery) {
                    MeminaGlyphProgressLabel(title: work.title, share: work.share)
                        .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                        .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.35)))
                        .accessibilityIdentifier("talk-overview-analysis-progress")
                } else if talk.analysisStatus == "failed" || talk.analysisStatus == "completed" {
                    MeminaErrorMessage(title: analysisStatus, detail: talk.analysisStatus == "failed"
                        ? String(memina: "Audio and transcript are saved.") : String(memina: "Check for updated results."))
                        .transition(.meminaGlyphCrumble(reduceMotion: reduceMotion))
                        .accessibilityIdentifier("talk-overview-analysis-status")
                } else if let error = talk.analysisError?.message, !error.isEmpty {
                    Text(error).meminaText(.secondary).foregroundStyle(T3LoginTheme.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.meminaGlyphCrumble(reduceMotion: reduceMotion))
                } else {
                    Text(analysisStatus).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.meminaGlyphCrumble(reduceMotion: reduceMotion))
                        .accessibilityIdentifier("talk-overview-analysis-status")
                }
            }
            if let error = recovery.error, !error.isEmpty {
                Text(error).meminaText(.caption).foregroundStyle(T3LoginTheme.error)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("talk-overview-recovery-error")
            }
            if recovery.enabled || recovery.analysisBusy {
                recoveryButton(recovery.analysisBusy ? "Checking analysis" : talk.analysisStatus == "failed" ? "Retry analysis" : "Check analysis",
                               enabled: recovery.enabled, identifier: "talk-overview-analysis-retry", action: recovery.retryAnalysis)
            }
            disabledReason(recovery, identifier: "talk-overview-disabled-reason")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-overview-analysis")
    }

    private var showsAnalysisRecovery: Bool { MeminaTalkContent(talk: talk).analysis == nil }

    private var summaryRecoveryExplains: Bool {
        guard let recovery, talk.summaryStatus != "completed" else { return false }
        return summaryWork(recovery) != nil || talk.summaryStatus == "failed" || !(talk.summaryError?.message ?? "").isEmpty
    }

    @ViewBuilder private func disabledReason(_ recovery: MeminaTalkOverviewRecovery, identifier: String) -> some View {
        if !recovery.enabled, let reason = recovery.disabledReason {
            Text(reason).meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier(identifier)
        }
    }

    /// The stage a retry has reached, in the same words and order as the talk card.
    private func summaryWork(_ recovery: MeminaTalkOverviewRecovery) -> MeminaTalkProcessing? {
        if MeminaTalkProcessing.waiting.contains(talk.summaryStatus ?? "") { return .init(title: String(memina: "Preparing summary"), share: 0.78) }
        return recovery.summaryBusy ? .init(title: String(memina: "Checking summary"), share: 0.4) : nil
    }

    private func analysisWork(_ recovery: MeminaTalkOverviewRecovery) -> MeminaTalkProcessing? {
        if MeminaTalkProcessing.waiting.contains(talk.analysisStatus ?? "") { return .init(title: String(memina: "Looking for tasks, meetings and decisions"), share: 0.9) }
        return recovery.analysisBusy ? .init(title: String(memina: "Checking analysis"), share: 0.4) : nil
    }

    private var analysisStatus: String {
        switch talk.analysisStatus {
        case "failed": String(memina: "Analysis failed")
        case "completed": String(memina: "Analysis is out of date")
        case "not_requested", nil: String(memina: "Analysis has not started")
        default: String(memina: "Looking for tasks, meetings and decisions")
        }
    }

    private func recoveryButton(_ title: LocalizedStringResource, enabled: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(T3LoginButtonStyle(variant: .outline, expands: false))
            .disabled(!enabled)
            .accessibilityIdentifier(identifier)
    }
}

struct MeminaTalkOverviewResultSection<Item: Identifiable, Row: View>: View {
    let kind: MeminaSymbolKind
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MeminaTalkResultIcon(kind: kind).foregroundStyle(T3LoginTheme.muted)
                MeminaHomeSectionTitle(text: Text(verbatim: kind.title), fillsWidth: false)
                MeminaHomeCountBadge(count: items.count).accessibilityHidden(true)
            }
            .padding(.horizontal, MeminaHomeSectionLayout.layerInset * 3)
            VStack(alignment: .leading, spacing: 6) {
                MeminaPagedRows(items, pageSize: 6, identifier: "talk-overview-more-\(kind.rawValue)") { item in
                    row(item)
                        .buttonStyle(T3HomeControlStyle.sectionCard)
                        .meminaPanel()
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-result-section-\(kind.rawValue)")
    }
}

struct MeminaTalkOverviewPlanCard: View {
    let item: MeminaTalkResultGroup.Item
    let kind: MeminaSymbolKind
    let store: PeopleStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let plan = item.storedPlan, plan.isConfirmed, !plan.isDone {
            let now = MeminaTestClock.fixtureNow()
            let importance = store.importanceIndex(at: now)
            if plan.kind == .task {
                MeminaTaskCardContent(task: MeminaPendingTasks.rated(plan, importance: importance),
                                      store: store, now: now)
            } else {
                let people = plan.personIDs.compactMap { store.person($0) }
                let score = importance.score(talkID: plan.sourceTalkID, resultID: plan.id, scheduledAt: plan.date)
                let place = MeminaAgendaEntry.meetingJoinURL(location: plan.location)?.host ?? plan.location
                MeminaMeetingCardContent(title: plan.title, when: item.schedule ?? "", score: score?.tenths,
                    people: Array(people.prefix(2)), names: people.map(\.fullName), place: place)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                MeminaHomeSectionCardTitle(title: item.title)
                metadata
            }
            .foregroundStyle(T3LoginTheme.text)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
    }

    private var metadata: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                if let schedule = item.schedule {
                    fact(schedule, icon: kind == .meeting ? "calendar-days" : "clock")
                }
                if let location = item.location, !location.isEmpty {
                    fact(location, icon: "map-pin")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let status = item.status {
                Text(verbatim: status)
                    .foregroundStyle(item.needsConfirmation ? T3LoginTheme.link : T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .meminaText(.caption)
        .foregroundStyle(T3LoginTheme.muted)
    }

    private func fact(_ text: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            MeminaInlineIcon(icon, beside: .caption)
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
