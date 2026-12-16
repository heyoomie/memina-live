import SwiftUI
import UIKit

struct MeminaMeetingConversationSource: Identifiable {
    struct Meeting {
        let planID: UUID?
        let title: String
        let date: Date?
        let allDay: Bool
        let notes: String
        let participants: String?
        let location: String
    }

    enum Kind {
        case talk
        case meeting(Meeting)
        case decision(MeminaDecision)
        case task(ProfilePlan, requester: String?)
        case draft(MeminaHomeDraft)
    }

    let id: UUID
    let talk: ProfileTalk?
    let evidence: ProfilePlanEvidence?
    let kind: Kind
    let importance: Int?

    init(talk: ProfileTalk?, evidence: ProfilePlanEvidence? = nil, kind: Kind = .talk, importance: Int? = nil) {
        self.talk = talk
        self.evidence = evidence
        self.kind = kind
        self.importance = importance
        id = switch kind {
        case let .decision(decision): decision.id.eventID
        case let .task(plan, _): plan.id
        case let .draft(draft): draft.id
        case .talk, .meeting: talk?.id ?? UUID()
        }
    }
    var meeting: Meeting? {
        if case let .meeting(meeting) = kind { return meeting }
        return nil
    }
    var decision: MeminaDecision? {
        if case let .decision(decision) = kind { return decision }
        return nil
    }
    var task: (plan: ProfilePlan, requester: String?)? {
        if case let .task(plan, requester) = kind { return (plan, requester) }
        return nil
    }
    var draft: MeminaHomeDraft? {
        if case let .draft(draft) = kind { return draft }
        return nil
    }

    static func forTask(_ task: ProfilePlan, in store: PeopleStore) -> Self {
        let evidence = task.evidence?.first { item in
            store.profileTalks.contains { $0.id == item.talkID && $0.transcript.contains { $0.id == item.lineID } }
        }
        let talk = store.profileTalks.first { $0.id == (evidence?.talkID ?? task.sourceTalkID) }
        let score = store.importanceIndex(at: MeminaTestClock.fixtureNow()).score(
            talkID: task.sourceTalkID, resultID: task.id, scheduledAt: task.date)
        return .init(talk: talk, evidence: evidence,
                     kind: .task(task, requester: MeminaPendingTasks.requester(for: task, in: store)?.fullName),
                     importance: score?.tenths ?? task.ratedTaskImportanceTenths)
    }

    static func forMeeting(_ plan: ProfilePlan, in talk: ProfileTalk, store: PeopleStore) -> Self {
        let evidence = plan.evidence?.first { citation in
            citation.talkID == talk.id && talk.transcript.contains { $0.id == citation.lineID }
        }
        let names = plan.personIDs.compactMap { id in store.people.first { $0.id == id }?.fullName }
        return .init(talk: talk, evidence: evidence,
                     kind: .meeting(.init(planID: plan.id, title: plan.title, date: plan.date,
                                          allDay: false, notes: MeminaTalkContent(talk: talk).notesForPlanCard(plan),
                                          participants: names.isEmpty ? nil : names.joined(separator: ", "),
                                          location: plan.location)),
                     importance: store.importanceIndex(at: MeminaTestClock.fixtureNow())
                         .score(talkID: talk.id, resultID: plan.id, scheduledAt: plan.date)?.tenths)
    }

    static func forDraft(_ draft: MeminaHomeDraft, in talk: ProfileTalk?, store: PeopleStore) -> Self {
        let evidence = draft.lineID.map {
            ProfilePlanEvidence(talkID: draft.talkID, lineID: $0, quote: draft.detail)
        }
        let importance = draft.kind == .task
            ? store.importanceIndex(at: MeminaTestClock.fixtureNow()).score(
                talkID: draft.talkID, resultID: draft.id, scheduledAt: draft.date)?.tenths
            : nil
        return .init(talk: talk, evidence: evidence, kind: .draft(draft), importance: importance)
    }
    var category: Text {
        switch kind {
        case .talk: Text(memina: "Talk")
        case .meeting: Text(memina: "Meeting")
        case .decision: Text(memina: "Decision")
        case .task: Text(memina: "Task")
        case let .draft(draft): Text(verbatim: draft.kind.title)
        }
    }
}

struct MeminaSourceIcon: View {
    var size: CGFloat = 14
    var body: some View { T3LoginIcon(name: "audio-lines", size: size) }
}

struct MeminaSourceTimestamp: View {
    let offset: TimeInterval

    var body: some View {
        Text(verbatim: TalkVoicesContent.timestamp(offset))
            .meminaText(.counter)
            .foregroundStyle(MeminaT3.link)
            .monospacedDigit()
            .fixedSize()
            .accessibilityLabel(Text(verbatim: TalkVoicesContent.spokenTime(offset)))
    }
}

/// A preview of the linked passage and an expandable reader in the same presentation.
struct MeminaMeetingConversationSheet: View {
    private enum Presentation { case preview, transcript }
    private enum TranscriptScrollTarget: Hashable { case section(UUID), line(UUID) }

    let source: MeminaMeetingConversationSource
    let store: PeopleStore
    private let voices: TalkVoicesContent?
    private let sourceLine: ProfileTranscriptLine?
    private let excerpt: String
    private let context: [MeminaDecisionPassage]
    private let sections: [MeminaConversationSection]
    private let sectionIndexByLine: [UUID: Int]
    private let talkSummary: MeminaReaderTalkSummary?
    private let draftDetails: MeminaDraftPlanDetails?
    private let reviewDraft: ((MeminaHomeDraft, Bool) -> Bool)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: MeminaTextRole.button.style) private var actionIconSize = MeminaTextRole.button.size
    @AccessibilityFocusState private var closeFocused: Bool
    @FocusState private var titleFocused: Bool
    @State private var questionFocused = false
    @GestureState private var dragging = false
    @State private var drag: CGFloat = 0
    @State private var player = AudioPlayerService()
    @State private var page = MeminaPageWindow(size: 12)
    @State private var visible = false
    @State private var closing = false
    @State private var presentation: Presentation = .preview
    @State private var relatedTalk: TalkRoute?
    @State private var taskActions = MeminaTaskActions()
    @State private var taskMoveFrame = MeminaTalkFrameBox()
    @State private var openSections: Set<UUID> = []
    @State private var transcriptAnchor: UUID?
    @State private var playbackTimeline: MeminaTalkTimeline?
    @State private var playbackLive = MeminaTalkLiveModel()
    @State private var lastPlaybackSection: UUID?
    @State private var isBrowsingTranscript = false
    @State private var copying = false
    @State private var copyCount = 0
    @State private var waveform: [Double] = []
    @State private var showsHighlights = true
    @State private var highlightProgress: Double = 0
    @State private var savedDecision: MeminaDecision?
    @State private var editedTitle: String?
    @State private var confirmingDelete = false
    @State private var issue: String?

    init(source: MeminaMeetingConversationSource, store: PeopleStore, owner: AccountProfile,
         reviewDraft: ((MeminaHomeDraft, Bool) -> Bool)? = nil) {
        self.source = source
        self.store = store
        self.reviewDraft = reviewDraft
        let voices = source.talk.map {
            TalkVoicesContent(talk: $0, people: store.people, owner: owner,
                              newVoices: store.newVoices, includePortraits: false)
        }
        self.voices = voices
        if case .talk = source.kind, source.evidence == nil, let talk = source.talk, let voices {
            talkSummary = MeminaReaderTalkSummary(talk: talk, voices: voices,
                names: TalkSpeakerNames(talk: talk, people: store.people, owner: owner))
        } else {
            talkSummary = nil
        }
        let lines = voices?.lines ?? []
        let lineID = source.decision?.anchor.lineID ?? source.evidence?.lineID
        let quote = source.decision?.anchor.quote ?? source.evidence?.quote ?? ""
        let canUseOpeningPassage = source.task == nil && source.draft == nil
        let line = if let lineID { lines.first { $0.id == lineID } }
            else { canUseOpeningPassage && quote.isEmpty ? lines.first : nil }
        sourceLine = line
        _transcriptAnchor = State(initialValue: line?.id)
        excerpt = line?.text ?? (quote.isEmpty && canUseOpeningPassage ? source.talk?.summary ?? "" : quote)
        if let draft = source.draft {
            draftDetails = MeminaDraftPlanDetails(draft, talk: source.talk, store: store, owner: owner)
        } else {
            draftDetails = nil
        }
        if let talk = source.talk, let decision = source.decision {
            context = MeminaDecisionPassage.context(for: decision, talk: talk, lines: lines)
        } else {
            context = []
        }
        let sections = source.talk.map { MeminaConversationSection.sections(for: $0, lines: lines) } ?? []
        self.sections = sections
        sectionIndexByLine = Dictionary(sections.enumerated().flatMap { index, section in
            section.lines.map { ($0.id, index) }
        }, uniquingKeysWith: { first, _ in first })
        if let line, let section = sections.first(where: { $0.lines.contains(where: { $0.id == line.id }) }) {
            _openSections = State(initialValue: [section.id])
        }
    }

    private var reduced: Bool { appReduced || voiceOver }
    private var panelMotion: Animation? { reduced ? nil : MeminaMotion.panel }
    private var motion: Animation? { reduced ? nil : .smooth(duration: 0.32) }
    private var expanded: Bool { presentation != .preview }
    private var canReadTranscript: Bool { !sections.isEmpty }
    private var canExpand: Bool { source.meeting == nil && source.task == nil && canReadTranscript }
    private var task: ProfilePlan? {
        guard let id = source.task?.plan.id else { return nil }
        return store.profilePlans.first { $0.id == id }
    }

    private var taskImportance: Int? {
        guard let task, task.date != source.task?.plan.date else { return source.importance }
        let score = store.importanceIndex(at: MeminaTestClock.fixtureNow()).score(
            talkID: task.sourceTalkID, resultID: task.id, scheduledAt: task.date)
        return score?.tenths ?? task.ratedTaskImportanceTenths
    }
    private var lines: [ProfileTranscriptLine] { voices?.lines ?? [] }
    private var compactCopyText: String {
        if let text = talkSummary?.copyText, !text.isEmpty { return text }
        if let task {
            let due = task.date.map { taskDate($0, dateOnly: task.taskDueDateOnly == true) } ?? ""
            return [task.title, due, task.notes, task.notes == excerpt ? "" : excerpt]
                .filter { !$0.isEmpty }.joined(separator: "\n")
        }
        if !excerpt.isEmpty { return excerpt }
        return source.draft?.detail ?? ""
    }
    private var decision: MeminaDecision? { savedDecision ?? source.decision }
    private var highlightTarget: Double {
        Double(context.reduce(0) { $0 + $1.ranges.count })
    }

    var body: some View {
        presentedSurface
            .onChange(of: task?.dismissedAt) { _, date in if date != nil { close() } }
            .fullScreenCover(item: $relatedTalk) { route in
                MeminaTalkDetailView(talkID: route.id, store: store, opensTranscript: true,
                                     initialSourceLine: route.lineID, backAccessibilityLabel: String(memina: "Back"))
            }
            .presentationBackground(.clear)
            .preferredColorScheme(.dark)
            .accessibilityAction(.escape, close)
            .task {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                withAnimation(panelMotion) { visible = true }
                closeFocused = true
            }
            .task(id: presentation) {
                guard presentation == .transcript, source.decision == nil,
                      let filename = source.talk?.audioFilename else { return }
                if player.duration == 0 {
                    player.prepare(filename: filename)
                    if let line = lines.first(where: { $0.id == transcriptAnchor }) { seek(line.offset) }
                }
                guard player.duration > 0 else { return }
                if playbackTimeline?.duration != player.duration, let voices {
                    playbackTimeline = MeminaTalkTimeline(voices: voices, duration: player.duration)
                }
                guard waveform.isEmpty else { return }
                let result = try? await MeminaTalkWaveform.read(AudioService.playbackURL(filename: filename), bins: 128)
                if !Task.isCancelled { waveform = result?.peaks ?? [] }
            }
            .task {
                guard highlightTarget > 0 else { return }
                if !reduced {
                    do { try await Task.sleep(for: .milliseconds(310)) } catch { return }
                }
                if showsHighlights && !closing {
                    withAnimation(reduced ? nil : .linear(duration: min(1.15, highlightTarget * 0.12))) {
                        highlightProgress = highlightTarget
                    }
                }
            }
            .task(id: copyCount) {
                guard copying else { return }
                do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
                withAnimation(reduced ? nil : T3HomeMotion.transition) { copying = false }
            }
            .sensoryFeedback(.success, trigger: copyCount)
            .onChange(of: scenePhase) { _, phase in if phase != .active { player.pause() } }
            .onChange(of: dragging) { _, active in
                // A cancelled system gesture has no onEnded. Settle back at the current detent.
                if !active && drag != 0 {
                    Task { @MainActor in
                        await Task.yield()
                        if !dragging && drag != 0 { withAnimation(motion) { drag = 0 } }
                    }
                }
            }
            .onDisappear { player.stop() }
    }

    @ViewBuilder private var presentedSurface: some View {
        if source.task != nil {
            surface.modifier(MeminaTaskActionHost(store: store, actions: taskActions, topInset: 12, bottomInset: 12))
        } else {
            surface
        }
    }

    private var surface: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let progress = expanded ? 1 - min(1, max(0, drag / 72)) : min(1, max(0, -drag / 72))
            let inset = 10 * (1 - progress)
            let shape = RoundedRectangle(cornerRadius: MeminaMobileCorners.largeContainer * (1 - progress))
            let compactHeight = max(0, height - 18)
            let cardHeight = compactHeight + (height - compactHeight) * progress
            let pull = expanded || reduced ? 0 : max(0, drag)

            ZStack(alignment: .bottom) {
                Color.black.opacity(visible ? 0.58 * (1 - min(pull / max(height, 1), 1)) : 0)
                    .ignoresSafeArea().contentShape(.rect)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                T3LoginTheme.background.opacity(visible ? progress : 0).ignoresSafeArea()
                    .allowsHitTesting(false).accessibilityHidden(true)
                VStack(spacing: 0) {
                    toolbar
                    if presentation == .transcript {
                        transcriptHeading
                        if player.duration > 0 {
                            MeminaTranscriptAudioBar(player: player, peaks: waveform,
                                markers: sections.map { $0.lines[0].offset }, play: togglePlayback, seek: seek)
                                .padding(.horizontal, 16)
                        } else if source.decision == nil,
                                  source.talk?.audioFilename == nil || player.errorMessage != nil {
                            Group {
                                if let error = player.errorMessage {
                                    MeminaErrorMessage(title: error)
                                } else {
                                    MeminaEmptyCard(title: Text(memina: "Audio unavailable"))
                                }
                            }
                            .padding(.horizontal, 16)
                            .accessibilityIdentifier("conversation-audio-unavailable")
                        }
                        transcript
                    } else {
                        preview
                        footer
                    }
                    if let talk = source.talk, case .talk = source.kind {
                        MeminaQuestionBar(talk: talk, onFocusChange: focusQuestion, onSend: { player.pause() })
                            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, questionFocused ? 8 : 12)
                    } else if let talk = source.talk, let meetingID = source.meeting?.planID {
                        MeminaQuestionBar(talk: talk, meetingID: meetingID, onFocusChange: focusQuestion,
                                              onSend: { player.pause() })
                            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, questionFocused ? 8 : 12)
                    }
                }
                .foregroundStyle(T3LoginTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: cardHeight)
                .clipShape(shape)
                .background(shape.fill(T3LoginTheme.background))
                .overlay { shape.strokeBorder(T3LoginTheme.border.opacity(1 - progress), lineWidth: 1).allowsHitTesting(false) }
                .padding(.horizontal, inset)
                .padding(.bottom, questionFocused ? 0 : 8 * (1 - progress))
                .offset(y: visible ? pull : reduced ? 0 : height)
                .opacity(visible || !reduced ? 1 : 0)
                .allowsHitTesting(visible && !closing)
                .accessibilityHidden(!visible || closing)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home-meeting-conversation-sheet")
                .accessibilityAddTraits(.isModal)
            }
        }
    }

    private func focusQuestion(_ focused: Bool) {
        withAnimation(reduced ? nil : T3HomeMotion.transition) { questionFocused = focused }
    }

    private var toolbar: some View {
        HStack(spacing: 2) {
            control(Text(memina: LocalizedStringResource("Close conversation", table: "HomePlaceholders")),
                    id: "home-meeting-conversation-close", action: close) {
                actionIcon("x", size: 16)
            }
            .accessibilityFocused($closeFocused)
            if canExpand || expanded {
                control(expandLabel, id: "home-meeting-conversation-expand", action: toggleExpansion) {
                    MeminaReaderSizeIcon(compact: expanded)
                }
            }
            Capsule().fill(T3LoginTheme.muted.opacity(0.5))
                .frame(width: 28, height: 3)
                .padding(.top, 7)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .top)
                .contentShape(.rect)
                .gesture(resizeGesture)
                .accessibilityHidden(true)
                .overlay(alignment: .bottom) { copyToast }
            // Balance the two leading controls so the handle stays centered.
            if canExpand || expanded {
                Color.clear.frame(width: 44, height: 1).allowsHitTesting(false).accessibilityHidden(true)
            }
            control(copying ? Text(memina: "Copied")
                        : Text(memina: LocalizedStringResource("Copy excerpt", table: "HomePlaceholders")),
                    id: "home-meeting-conversation-copy", action: copyText) {
                T3LoginIcon(name: copying ? "check" : "copy", size: 15)
                    .foregroundStyle(copying ? T3LoginTheme.success : T3LoginTheme.text)
                    .contentTransition(.opacity)
            }
            .disabled(presentation == .transcript ? lines.isEmpty : compactCopyText.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.top, 5)
    }

    private var expandLabel: Text {
        if source.meeting != nil {
            return Text(memina: LocalizedStringResource("Back to meeting", table: "HomePlaceholders"))
        }
        if source.task != nil {
            return Text(memina: LocalizedStringResource("Back to task", table: "HomePlaceholders"))
        }
        return Text(memina: LocalizedStringResource(expanded ? "Show excerpt" : "Expand transcript", table: "HomePlaceholders"))
    }

    @ViewBuilder private var copyToast: some View {
        if copying {
            MeminaCompactToast(title: Text(memina: "Copied"), icon: "check", accent: T3LoginTheme.success)
                .accessibilityIdentifier("conversation-copy-toast")
                .transition(reduced ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(y: -6)).combined(with: .scale(scale: 0.96)),
                    removal: .opacity
                ))
        }
    }

    private func control<Glyph: View>(_ label: Text, id: String, action: @escaping () -> Void,
                                     @ViewBuilder glyph: () -> Glyph) -> some View {
        Button(action: action) {
            glyph().frame(width: 32, height: 32)
                .background(T3LoginTheme.input, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var preview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    heading
                    if source.meeting != nil { sourcePreview }
                }
                if let meeting = source.meeting {
                    MeminaMeetingPreparation(meeting: meeting)
                } else if source.decision != nil {
                    decisionContext
                } else if let task {
                    taskDetails(task)
                } else if let draftDetails {
                    planPreview(draftDetails)
                } else if let talkSummary {
                    talkSummary
                } else {
                    previewPassage
                }
                if let issue {
                    Text(verbatim: issue).meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.error)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("home-meeting-conversation-excerpt")
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 10) {
            metadata
            if let editedTitle {
                TextField(String(memina: "Decision"), text: Binding(get: { self.editedTitle ?? editedTitle },
                    set: { self.editedTitle = $0 }), axis: .vertical)
                    .meminaText(.title)
                    .focused($titleFocused).padding(10).meminaPanel()
                    .accessibilityIdentifier("decision-title-field")
            } else {
                Text(verbatim: decision?.title ?? source.meeting?.title ?? source.task?.plan.title
                     ?? source.draft?.title ?? talkTitle)
                    .meminaText(.screenTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(source.decision == nil ? "conversation-title" : "decision-title")
            }
            if let meeting = source.meeting, meeting.date == nil && !meeting.allDay {
                MeminaEmptyCard(title: Text(memina: "No time set"))
            }
            if case .talk = source.kind, let talk = source.talk {
                MeminaTalkTiming(talk: talk, durationID: "conversation-talk-duration")
            }
            if let decision {
                MeminaDecisionTopic(decision: decision, showsLabel: true)
                if source.talk != nil {
                    HStack(spacing: 6) {
                        MeminaSourceIcon()
                        Text(verbatim: talkTitle).meminaText(.caption)
                    }
                    .foregroundStyle(T3LoginTheme.muted)
                }
            }
        }
    }

    private var metadata: some View {
        let importance = PlanImportanceMeter(tenths: taskImportance, showsLabel: true)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                categoryAndTime
                importance
            }
            VStack(alignment: .trailing, spacing: 8) {
                categoryAndTime
                importance
            }
        }
        .meminaText(.counter)
    }

    private var categoryAndTime: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            source.category.foregroundStyle(T3LoginTheme.link)
            Spacer(minLength: 4)
            if source.task != nil {
                EmptyView()
            } else if source.draft != nil {
                Text(memina: LocalizedStringResource("Needs confirmation", table: "Talks"))
                    .foregroundStyle(T3LoginTheme.muted)
            } else if decision?.needsReview == true {
                Text(memina: "Needs clarification")
                    .foregroundStyle(T3LoginTheme.muted)
            } else if case .talk = source.kind {
                EmptyView()
            } else if source.meeting?.allDay == true {
                Text(memina: LocalizedStringResource("All day", table: "HomePlaceholders"))
                    .foregroundStyle(T3LoginTheme.muted)
            } else if let meeting = source.meeting, meeting.date == nil {
                EmptyView()
            } else if let date = source.meeting?.date ?? source.decision?.saidAt
                ?? source.talk.map({ $0.startedAt.addingTimeInterval(sourceLine?.offset ?? 0) }) {
                let time = ProfileCopy.date(date, format: "hh:mm a")
                Text(memina: "At \(time)")
                    .foregroundStyle(T3LoginTheme.muted).monospacedDigit()
            }
        }
    }

    @ViewBuilder private var sourcePreview: some View {
        if let talk = source.talk {
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    if canReadTranscript { showTranscript() }
                    else { relatedTalk = .init(id: talk.id) }
                } label: {
                    sourceTitle(talkTitle)
                }
                .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
                .accessibilityHint(Text(memina: LocalizedStringResource("Source conversation", table: "HomePlaceholders")))
                .accessibilityIdentifier("conversation-source-link")
                VStack(alignment: .leading, spacing: 5) {
                    if let sourceLine { speaker(sourceLine, withTime: true, identifiesQuote: true) }
                    if !excerpt.isEmpty {
                        Text(verbatim: excerpt).meminaText(.secondary)
                            .foregroundStyle(T3LoginTheme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func sourceTitle(_ title: String) -> some View {
        HStack(spacing: 7) {
            MeminaSourceIcon()
            Text(verbatim: title).fixedSize(horizontal: false, vertical: true)
            T3LoginIcon(name: "arrow-up-right", size: 12)
        }
        .meminaText(.counter)
        .foregroundStyle(T3LoginTheme.link)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }

    private func planPreview(_ details: MeminaDraftPlanDetails) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let notes = details.notes, notes != excerpt {
                VStack(alignment: .leading, spacing: 6) {
                    draftSectionTitle(Text(memina: "Details"))
                    Text(verbatim: notes).meminaText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let related = details.context {
                VStack(alignment: .leading, spacing: 8) {
                    draftSectionTitle(Text(memina: LocalizedStringResource("What to know", table: "HomePlaceholders")))
                    if let topic = related.title {
                        Text(verbatim: topic).meminaText(.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(related.points) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(T3LoginTheme.muted).frame(width: 4, height: 4)
                                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 3 }
                                .accessibilityHidden(true)
                            Text(verbatim: point.text).meminaText(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("conversation-draft-context")
            }
            if source.talk != nil || !excerpt.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    draftSectionTitle(Text(memina: "Source"))
                    if source.talk == nil {
                        Text(verbatim: excerpt).meminaText(.secondary)
                            .foregroundStyle(T3LoginTheme.muted)
                    } else {
                        sourcePreview
                    }
                }
            }
        }
    }

    private func draftSectionTitle(_ title: Text) -> some View {
        title.meminaText(.label)
            .foregroundStyle(T3LoginTheme.link)
            .accessibilityAddTraits(.isHeader)
    }

    private func taskDetails(_ task: ProfilePlan) -> some View {
        let notes = source.talk.map { MeminaTalkContent(talk: $0).notesForPlanCard(task) } ?? task.notes
        return VStack(alignment: .leading, spacing: 14) {
            if let requester = source.task?.requester {
                taskFact(Text(memina: LocalizedStringResource("Asked by \(requester)", table: "HomeTasks")), icon: "user-round")
            }
            if let status = taskStatus(task) {
                taskFact(status, icon: task.isDone ? "check" : "circle")
                    .accessibilityIdentifier("conversation-task-status")
            }
            if let date = task.date {
                let deadline = MeminaTaskDeadline(task, now: MeminaTestClock.fixtureNow())
                let title = deadline.urgency == .overdue
                    ? Text(memina: LocalizedStringResource("Overdue", table: "HomeTasks")) : Text(memina: "Due")
                VStack(alignment: .leading, spacing: 4) {
                    taskDetailField(title, value: taskDate(date, dateOnly: task.taskDueDateOnly == true),
                                    icon: "clock", tint: deadline.color)
                    if task.taskDueDateOnly != true {
                        let zone = ProfilePlanDetailView.timeZoneName()
                        Text(memina: "Times shown in \(zone)")
                            .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    }
                }
                .accessibilityIdentifier("conversation-task-deadline")
            } else {
                taskFact(Text(memina: "Due date not set"), icon: "clock")
            }
            if !task.personIDs.isEmpty {
                let people = task.personIDs.map { store.person($0)?.fullName ?? String(memina: "Unknown person") }
                taskDetailField(Text(memina: "With"), value: people.joined(separator: ", "), icon: "users")
            }
            if !task.location.isEmpty {
                taskDetailField(Text(memina: "Where"), value: task.location, icon: "map-pin")
            }
            if !notes.isEmpty && notes != excerpt {
                VStack(alignment: .leading, spacing: 6) {
                    Text(memina: "Details").meminaText(.label)
                        .foregroundStyle(T3LoginTheme.link).accessibilityAddTraits(.isHeader)
                    Text(verbatim: notes).meminaText(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            sourcePreview
            otherTaskSources(task)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("conversation-task-details")
    }

    private func taskFact(_ label: Text, icon: String, tint: Color = T3LoginTheme.muted) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            MeminaInlineIcon(icon)
            label.fixedSize(horizontal: false, vertical: true)
        }
        .meminaText(.counter)
        .foregroundStyle(tint)
    }

    private func taskDetailField(_ label: Text, value: String, icon: String, tint: Color = T3LoginTheme.muted) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            taskFact(label, icon: icon, tint: tint)
            Text(verbatim: value).meminaText(.navigation)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func taskDate(_ date: Date, dateOnly: Bool) -> String {
        let day = ProfileCopy.date(date, format: "EEEE, MMM d, yyyy")
        return MeminaTaskDeadline.withTime(day, date: date, dateOnly: dateOnly)
    }

    private func taskStatus(_ task: ProfilePlan) -> Text? {
        if task.dismissedAt != nil { return Text(memina: "Dismissed") }
        if task.isDone { return Text(memina: "Completed") }
        return task.isConfirmed ? nil : Text(memina: "Suggested from a conversation")
    }

    @ViewBuilder private func otherTaskSources(_ task: ProfilePlan) -> some View {
        let additional = (task.evidence ?? []).filter { $0 != source.evidence }
        let originalID = task.sourceTalkID.flatMap { id in
            id == source.talk?.id || additional.contains(where: { $0.talkID == id }) ? nil : id
        }
        if source.talk == nil && originalID == nil && additional.isEmpty {
            MeminaEmptyCard(title: Text(memina: "No source talk linked"))
        } else if !additional.isEmpty || originalID != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(memina: "Sources").meminaText(.label)
                    .accessibilityAddTraits(.isHeader)
                MeminaPagedRows(additional.indices, id: \.self) { index in
                    let evidence = additional[index]
                    let talk = store.profileTalks.first { $0.id == evidence.talkID }
                    VStack(alignment: .leading, spacing: 3) {
                        if let talk {
                            Button {
                                if talk.id == source.talk?.id, let line = lines.first(where: { $0.id == evidence.lineID }) {
                                    openTranscript(at: line)
                                } else {
                                    relatedTalk = .init(id: talk.id, lineID: evidence.lineID)
                                }
                            } label: {
                                sourceTitle(talk.title)
                            }
                            .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
                        } else {
                            MeminaEmptyCard(title: Text(memina: "The linked talk is unavailable"))
                        }
                        Text(verbatim: evidence.quote)
                            .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let originalID {
                    if let talk = store.profileTalks.first(where: { $0.id == originalID }) {
                        Button { relatedTalk = .init(id: talk.id) } label: { sourceTitle(talk.title) }
                            .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
                    } else {
                        MeminaEmptyCard(title: Text(memina: "The linked talk is unavailable"))
                    }
                }
            }
        }
    }

    private var talkTitle: String {
        if let title = source.talk?.title, !title.isEmpty { return title }
        return String(memina: "Conversation")
    }

    private var decisionContext: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(memina: LocalizedStringResource("Decision context", table: "HomePlaceholders"))
                .meminaText(.label)
                .accessibilityAddTraits(.isHeader)
            if context.isEmpty {
                Text(verbatim: excerpt).meminaText(.body).accessibilityIdentifier("decision-quote")
            }
            ForEach(context) { passage in
                VStack(alignment: .leading, spacing: 5) {
                    speaker(passage.line, withTime: true)
                    passage.text
                        .meminaText(.body)
                        .foregroundStyle(T3LoginTheme.text)
                        .textRenderer(MeminaDecisionHighlight(progress: highlightProgress))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(passage.isAnchor ? "decision-quote" : "decision-context-line")
                }
                .padding(.leading, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    Capsule().fill(passage.isEvidence ? T3LoginTheme.primary : T3LoginTheme.border)
                        .frame(width: 2).accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder private var previewPassage: some View {
        if !excerpt.isEmpty {
            if let sourceLine { speaker(sourceLine, withTime: false) }
            Text(verbatim: excerpt).meminaText(.body)
                .fixedSize(horizontal: false, vertical: true)
            if let sourceLine, let index = lines.firstIndex(where: { $0.id == sourceLine.id }) {
                ForEach(lines.dropFirst(index + 1).prefix(2)) { line in
                    MeminaTranscriptMessage(line: line, voice: voices?.voice(for: line), showsIdentity: true,
                        playing: false, referenced: false, onSeek: { openTranscript(at: line) }, onCopied: showCopied)
                }
            }
        } else {
            MeminaEmptyCard(title: Text(memina: "No transcript yet"))
        }
    }

    private func speaker(_ line: ProfileTranscriptLine, withTime: Bool, identifiesQuote: Bool = false) -> some View {
        let voice = voices?.voice(for: line)
        let name = speakerName(line)
        return HStack(spacing: 7) {
            if let voice {
                T3HomeAvatar(recipe: voice.avatar, photoData: voice.photoData, size: 18).accessibilityHidden(true)
            }
            (identifiesQuote
                ? Text(memina: LocalizedStringResource("Said by \(name)", table: "HomePlaceholders"))
                : Text(verbatim: name))
                .foregroundStyle(T3LoginTheme.text)
            if line.identityStatus == "candidate" {
                Text(memina: "Possible match").foregroundStyle(T3LoginTheme.muted)
            }
            if withTime {
                Text(verbatim: TalkVoicesContent.timestamp(line.offset)).monospacedDigit()
                    .foregroundStyle(T3LoginTheme.muted)
            }
        }
        .meminaText(.counter)
    }

    private func speakerName(_ line: ProfileTranscriptLine) -> String {
        if TalkVoicesContent.isUnresolvedOverlap(line) { return String(memina: "Overlapping voices") }
        return voices?.voice(for: line)?.name ?? String(memina: "Unknown speaker")
    }

    private var transcriptHeading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: talkTitle)
                .meminaText(.title)
                .accessibilityAddTraits(.isHeader)
            if let talk = source.talk {
                Text(verbatim: ProfileCopy.date(talk.startedAt, format: "MMM d, hh:mm a"))
                    .meminaText(.caption)
                    .foregroundStyle(T3LoginTheme.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.top, 5).padding(.bottom, 10)
    }

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(sections.prefix(page.limit)) { section in
                        sectionRow(section)
                            .id(TranscriptScrollTarget.section(section.id))
                    }
                    MeminaPageFooter(page: page, total: sections.count, identifier: "home-meeting-conversation-more")
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("home-meeting-conversation-transcript")
            .background {
                if let playbackTimeline, player.duration > 0 {
                    MeminaTalkPlaybackClock(player: player, timeline: playbackTimeline, live: playbackLive)
                }
            }
            .onScrollPhaseChange { _, phase in
                isBrowsingTranscript = phase == .tracking || phase == .interacting || phase == .decelerating
            }
            .task {
                guard playbackTimeline == nil, let transcriptAnchor,
                      let index = sectionIndexByLine[transcriptAnchor],
                      index > 0 else { return }
                page.reveal(index: index)
                await Task.yield()
                if !Task.isCancelled { scroll.scrollTo(TranscriptScrollTarget.section(sections[index].id), anchor: .top) }
            }
            .task(id: playbackLive.state.anchor) {
                guard player.duration > 0, let anchor = playbackLive.state.anchor,
                      let index = sectionIndexByLine[anchor] else { return }
                let sectionID = sections[index].id
                let movedToSection = lastPlaybackSection != sectionID
                lastPlaybackSection = sectionID
                if movedToSection, openSections != [sectionID] {
                    withAnimation(reduced ? nil : T3LoginTheme.transition) { openSections = [sectionID] }
                }
                page.reveal(index: index)
                await Task.yield()
                guard !Task.isCancelled, !isBrowsingTranscript, openSections.contains(sectionID) else { return }
                withAnimation(reduced ? nil : T3LoginTheme.transition) {
                    if movedToSection { scroll.scrollTo(TranscriptScrollTarget.section(sectionID), anchor: .top) }
                    else { scroll.scrollTo(TranscriptScrollTarget.line(anchor)) }
                }
            }
            .onChange(of: player.isPlaying) { _, playing in
                guard playing, let anchor = playbackLive.state.anchor, let index = sectionIndexByLine[anchor],
                      !openSections.contains(sections[index].id) else { return }
                withAnimation(reduced ? nil : T3LoginTheme.transition) { openSections = [sections[index].id] }
            }
        }
    }

    private func sectionRow(_ section: MeminaConversationSection) -> some View {
        let open = openSections.contains(section.id)
        return VStack(alignment: .leading, spacing: 0) {
            MeminaTranscriptSectionHeader(section: section,
                title: section.title ?? section.shortExcerpt ?? speakerName(section.lines[0]), open: open) {
                withAnimation(motion) {
                    if open { openSections.remove(section.id) } else { openSections.insert(section.id) }
                }
            }
            if open {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(section.lines) { line in
                        let playing = player.duration > 0 && playbackLive.state.active.contains(line.id)
                        let referenced = player.duration == 0 && line.id == transcriptAnchor
                        VStack(alignment: .leading, spacing: 5) {
                            if player.duration > 0 {
                                Button {
                                    transcriptAnchor = line.id
                                    seek(line.offset)
                                } label: {
                                    speaker(line, withTime: true)
                                        .frame(minHeight: 44).contentShape(.rect)
                                }
                                .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
                                .accessibilityHint(Text(memina: "Open at \(TalkVoicesContent.spokenTime(line.offset))"))
                            } else {
                                speaker(line, withTime: true)
                            }
                            Text(verbatim: line.text)
                                .meminaText(.secondary)
                                .foregroundStyle(playing ? T3LoginTheme.link : referenced ? T3LoginTheme.text : T3LoginTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier(playing ? "conversation-playing-line" : "conversation-transcript-line")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Capsule().fill(playing || referenced ? T3LoginTheme.primary : T3LoginTheme.border)
                                .frame(width: 2).accessibilityHidden(true)
                        }
                        .id(TranscriptScrollTarget.line(line.id))
                    }
                }
                .padding(.leading, 22).padding(.bottom, 14)
                .transition(.opacity)
            }
            Rectangle().fill(T3LoginTheme.border).frame(height: 1).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var footer: some View {
        if let decision {
            VStack(alignment: .leading, spacing: 8) {
                if confirmingDelete {
                    Text(memina: LocalizedStringResource("Delete this decision?", table: "HomePlaceholders"))
                        .meminaText(.label)
                }
                HStack(spacing: 6) {
                    if confirmingDelete || editedTitle != nil {
                        footerButton(Text(memina: "Cancel"), icon: "x", id: "decision-cancel") {
                            titleFocused = false
                            withAnimation(motion) { confirmingDelete = false; editedTitle = nil; issue = nil }
                        }
                        if confirmingDelete {
                            footerButton(Text(memina: "Delete"), icon: "trash-2", id: "decision-confirm-delete",
                                         tint: T3LoginTheme.error) { save(decision, title: nil) }
                        } else {
                            let saveTitle = decision.needsReview
                                ? Text(memina: LocalizedStringResource("Save and confirm", table: "HomePlaceholders"))
                                : Text(memina: "Save")
                            footerButton(saveTitle, icon: "check", id: "decision-save",
                                         primary: true) { save(decision, title: editedTitle) }
                                .disabled(editedTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
                        }
                    } else {
                        if decision.needsReview {
                            footerButton(Text(memina: "Dismiss"), icon: "x", id: "decision-dismiss",
                                         tint: T3LoginTheme.error, iconOnly: true, clearBackground: true) {
                                save(decision, title: nil)
                            }
                        } else {
                            footerButton(Text(memina: "Delete"), icon: "trash-2", id: "decision-delete",
                                         tint: T3LoginTheme.error, iconOnly: true, clearBackground: true) {
                                withAnimation(motion) { confirmingDelete = true; issue = nil }
                            }
                        }
                        if !decision.needsReview && highlightTarget > 0 {
                            let label = Text(memina: LocalizedStringResource(showsHighlights ? "Hide highlights" : "Show highlights",
                                                                                 table: "HomePlaceholders"))
                            footerButton(showsHighlights ? Text(memina: "Hide") : Text(memina: "Show"),
                                         icon: showsHighlights ? "eye-off" : "eye", id: "decision-highlights",
                                         accessibilityLabel: label) {
                                showsHighlights.toggle()
                                withAnimation(reduced ? nil : .easeInOut(duration: 0.22)) {
                                    highlightProgress = showsHighlights ? highlightTarget : 0
                                }
                            }
                        } else if !decision.needsReview {
                            Spacer(minLength: 0)
                        }
                        footerButton(Text(memina: "Edit"), icon: "pencil", id: "decision-edit",
                                     iconOnly: true, clearBackground: true) {
                            issue = nil
                            withAnimation(motion) { editedTitle = decision.title }
                            titleFocused = true
                        }
                        if decision.needsReview {
                            footerButton(Text(memina: "Confirm"), icon: nil, id: "decision-confirm", primary: true) {
                                save(decision, title: decision.title)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
        } else if let task {
            taskFooter(task)
        } else if case .talk = source.kind, let talk = source.talk {
            HStack(spacing: 6) {
                if canReadTranscript { transcriptButton }
                let saved = store.profileTalks.first(where: { $0.id == talk.id })?.isBookmarked == true
                footerButton(Text(memina: saved ? "Remove bookmark" : "Save"), icon: saved ? "bookmark-filled" : "bookmark",
                             id: "conversation-save-talk", tint: saved ? T3LoginTheme.link : T3LoginTheme.text,
                             accessibilityLabel: Text(memina: saved ? "Remove bookmark" : "Save talk")) {
                    if store.toggleTalkBookmark(talk.id) { issue = nil }
                    else { issue = String(memina: "Could not save bookmark") }
                }
            }
            .padding(.horizontal, 16).padding(.top, 6)
        } else if let draft = source.draft {
            HStack(spacing: 6) {
                footerButton(Text(memina: "Dismiss suggestion"), icon: "x", id: "home-dismiss-plan",
                             tint: T3LoginTheme.error, iconOnly: true, clearBackground: true) {
                    resolveDraft(draft, confirmed: false)
                }
                footerButton(Text(memina: LocalizedStringResource("Accept", table: "HomeDrafts")), icon: nil,
                             id: "conversation-accept-draft", primary: true) {
                    resolveDraft(draft, confirmed: true)
                }
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
        }
    }

    private func resolveDraft(_ draft: MeminaHomeDraft, confirmed: Bool) {
        let saved = reviewDraft?(draft, confirmed) ?? draft.review(in: store, confirmed: confirmed)
        if saved { close() }
        else { issue = store.errorMessage ?? String(memina: "This result changed or its sources are unavailable") }
    }

    @ViewBuilder private func taskFooter(_ task: ProfilePlan) -> some View {
        if task.dismissedAt == nil {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 6))
                : AnyLayout(HStackLayout(spacing: 6))
            layout {
                if task.isPendingTask {
                    footerButton(Text(memina: "Delete"), icon: "trash-2", id: "conversation-delete-task",
                                 tint: T3LoginTheme.error, iconOnly: true, clearBackground: true) {
                        taskActions.deleting = task
                    }
                    footerButton(Text(memina: LocalizedStringResource("Move", table: "HomeTasks")), icon: "calendar-days",
                                 id: "conversation-move-task") {
                        taskActions.moving = .init(task: task, frame: taskMoveFrame.rect)
                    }
                    .meminaTrackFrame(taskMoveFrame)
                }
                if task.isConfirmed {
                    let action = Text(memina: task.isDone ? "Reopen" : "Mark as done")
                    footerButton(task.isDone ? action : Text(memina: "Done"),
                                 icon: task.isDone ? "undo-2" : nil, id: "inbox-complete-plan",
                                 accessibilityLabel: action, primary: true) {
                        if store.setPlanCompleted(task.id, completed: !task.isDone) { close() }
                        else { taskActions.reportError(from: store) }
                    }
                } else if !task.isDone {
                    footerButton(Text(memina: "Dismiss suggestion"), icon: "x", id: "home-dismiss-plan",
                                 tint: T3LoginTheme.error, iconOnly: true, clearBackground: true) {
                        reviewTask(task, confirmed: false)
                    }
                    footerButton(Text(memina: "Confirm plan"), icon: nil, id: "home-confirm-plan", primary: true) {
                        reviewTask(task, confirmed: true)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
        }
    }

    private func reviewTask(_ task: ProfilePlan, confirmed: Bool) {
        if store.reviewPlan(task.id, confirmed: confirmed) { close() }
        else { taskActions.reportError(from: store) }
    }

    private var transcriptButton: some View {
        footerButton(Text(memina: "Transcript"), icon: "file-text", id: "conversation-open-transcript") {
            showTranscript()
        }
        .disabled(!canReadTranscript)
    }

    private func footerButton(_ title: Text, icon: String?, id: String, tint: Color = T3LoginTheme.text,
                              accessibilityLabel: Text? = nil, iconOnly: Bool = false, clearBackground: Bool = false,
                              primary: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let icon, iconOnly {
                    actionIcon(icon, size: 16)
                } else if let icon {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            actionIcon(icon, size: actionIconSize)
                            title.meminaText(.button)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        actionIcon(icon, size: 16)
                    }
                } else {
                    title.meminaText(.button)
                }
            }
            .foregroundStyle(primary ? .white : tint)
            .frame(minWidth: 44, maxWidth: iconOnly ? 44 : .infinity, minHeight: 44)
            .background(primary ? T3LoginTheme.primary : clearBackground ? .clear : T3LoginTheme.surface,
                        in: .rect(cornerRadius: MeminaMobileCorners.control))
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(accessibilityLabel ?? title)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func actionIcon(_ name: String, size: CGFloat) -> some View {
        if name == "x" {
            MeminaCloseGlyph(size: size)
        } else {
            T3LoginIcon(name: name, size: size)
        }
    }

    private var resizeGesture: some Gesture {
        // The handle moves with the surface. Measuring in its local coordinates creates a feedback loop.
        DragGesture(minimumDistance: 7, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                guard !closing, !reduced else { return }
                drag = canExpand || value.translation.height > 0 ? value.translation.height : 0
            }
            .onEnded { value in
                let travel = value.translation.height
                let predicted = value.predictedEndTranslation.height
                if expanded, travel > 40 || (travel > 14 && predicted > 100) {
                    toggleExpansion()
                } else if canExpand && (travel < -40 || (travel < -14 && predicted < -100)) {
                    if expanded { show(presentation) } else { toggleExpansion() }
                } else if travel > 80 || (travel > 32 && predicted > 145) {
                    close()
                } else {
                    show(presentation)
                }
            }
    }

    private func toggleExpansion() {
        switch presentation {
        case .transcript: show(.preview)
        case .preview: if canExpand { showTranscript() }
        }
    }

    private func showTranscript() {
        guard canReadTranscript else { return }
        show(.transcript)
    }

    private func show(_ next: Presentation) {
        guard !closing else { return }
        if next != .transcript { player.pause() }
        titleFocused = false
        withAnimation(motion) {
            drag = 0
            presentation = next
        }
    }

    private func openTranscript(at line: ProfileTranscriptLine) {
        transcriptAnchor = line.id
        if let section = sections.first(where: { $0.lines.contains(where: { $0.id == line.id }) }) {
            openSections.insert(section.id)
        }
        seek(line.offset)
        showTranscript()
    }

    private func seek(_ position: Double) {
        if player.duration > 0 { player.seek(to: min(1, max(0, position / player.duration))) }
    }

    private func togglePlayback() {
        if let filename = source.talk?.audioFilename { player.toggle(filename: filename) }
    }

    private func copyText() {
        let text = presentation == .transcript ? lines.map(\.text).joined(separator: "\n") : compactCopyText
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        showCopied()
    }

    private func showCopied() {
        withAnimation(reduced ? nil : T3HomeMotion.transition) { copying = true }
        copyCount += 1
        if voiceOver { AccessibilityNotification.Announcement(String(memina: "Copied")).post() }
    }

    private func save(_ decision: MeminaDecision, title: String?) {
        guard store.reviewDecision(decision, confirmedTitle: title) else {
            issue = store.errorMessage ?? String(memina: "This result changed or its sources are unavailable")
            return
        }
        if title != nil,
           let talk = store.profileTalks.first(where: { $0.id == decision.id.talkID }),
           let updated = MeminaDecisions.items(in: talk).first(where: { $0.id == decision.id }) {
            titleFocused = false
            withAnimation(motion) {
                savedDecision = updated
                editedTitle = nil
                issue = nil
            }
        } else {
            close()
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        player.pause()
        withAnimation(panelMotion, completionCriteria: .logicallyComplete) { visible = false } completion: {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { dismiss() }
        }
    }
}

struct MeminaQuestionBar: View {
    private enum Context {
        case talk(ProfileTalk, meetingID: UUID?)
        case person(UUID)
    }

    private let context: Context
    private let onFocusChange: (Bool) -> Void
    private let onSend: () -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var voice = MeminaAgentVoiceCapture()
    @FocusState private var writing: Bool
    @State private var text = ""
    @State private var showsChat = false

    init(talk: ProfileTalk, meetingID: UUID? = nil, onFocusChange: @escaping (Bool) -> Void = { _ in },
         onSend: @escaping () -> Void = {}) {
        self.init(context: .talk(talk, meetingID: meetingID), onFocusChange: onFocusChange, onSend: onSend)
    }

    init(personID: UUID) {
        self.init(context: .person(personID), onFocusChange: { _ in }, onSend: {})
    }

    private init(context: Context, onFocusChange: @escaping (Bool) -> Void, onSend: @escaping () -> Void) {
        self.context = context
        self.onFocusChange = onFocusChange
        self.onSend = onSend
        #if DEBUG
        if MeminaLaunchOptions.current.contains(.agentVoiceFixture) {
            _voice = State(initialValue: MeminaAgentVoiceCapture(input: MeminaAgentVoiceFixture()))
        }
        #endif
    }

    private var microphoneBusy: Bool {
        session.activeCapture.audio.state != .idle || session.activeCapture.audio.isStarting ||
        session.activeEnrollment.audio.state != .idle || session.activeEnrollment.audio.isStarting
    }
    private var question: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { question.unicodeScalars.count > 500 }
    private var chat: MeminaChatModel { session.assistantChat }
    private var canSend: Bool { !voice.isActive && !question.isEmpty && !tooLong && !chat.isLoading && !chat.isRestoringHistory }
    private var showsSuggestions: Bool {
        guard case .talk(let talk, let meetingID) = context else { return false }
        return question.isEmpty && !voice.isActive && (meetingID != nil || !talk.transcript.isEmpty || !talk.summary.isEmpty)
    }

    private var prompt: String {
        switch context {
        case .talk(_, let meetingID):
            String(memina: meetingID != nil
                ? .init("Ask about this meeting", table: "Assistant") : .init("Ask about this talk", table: "Assistant"))
        case .person:
            String(memina: "Ask Mi about this person")
        }
    }

    private var composerContext: MeminaMiComposer.Context {
        if case .person = context { return .person }
        return .question
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if showsSuggestions, case .talk(let talk, let meetingID) = context {
                suggestions(talk: talk, meetingID: meetingID)
                    .transition(.opacity.combined(with: .offset(y: 4)))
            }
            composer
            if let error = voice.errorMessage {
                Text(verbatim: error)
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.error)
            } else if tooLong {
                Text(memina: "Write a question of up to 500 characters")
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.error)
            } else if chat.isLoading && !question.isEmpty {
                Text(memina: "Mi is replying in another chat")
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            }
        }
        .animation(reduceMotion ? nil : T3HomeMotion.transition, value: showsSuggestions)
        .onChange(of: voice.transcript) { _, value in
            if !value.isEmpty { text = value }
        }
        .onChange(of: voice.completionRevision) {
            if let final = voice.finalTranscript {
                text = final
                writing = true
            }
        }
        .onChange(of: writing) {
            onFocusChange(writing)
            if writing && voice.phase == .failed { voice.cancel() }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { voice.cancel() }
            else if scenePhase == .inactive && !voice.isStarting { voice.pause() }
        }
        .onDisappear { voice.cancel() }
        .bandSheet(isPresented: $showsChat) { MeminaChatView(opensAtQuestion: true) }
    }

    private var composer: some View {
        MeminaMiComposer(text: $text, focus: $writing, prompt: prompt, context: composerContext,
                         voice: voice, microphoneBusy: microphoneBusy, tooLong: tooLong, canSend: canSend,
                         startDictation: {
                             onSend()
                             Task { await voice.start() }
                         }, submit: send)
    }

    private func suggestions(talk: ProfileTalk, meetingID: UUID?) -> some View {
        let analysis = MeminaTalkContent(talk: talk).analysis
        let hasDecision = analysis?.events.contains { $0.kind == "decision" && $0.conversationStatus == "decided" } == true
        let hasPromise = analysis?.tasks?.contains { $0.conversationStatus == "promised" } == true
        let first: Suggestion = meetingID != nil ? .prepare : hasDecision ? .decisions : .summary
        let second: Suggestion = meetingID != nil ? .purpose : hasPromise ? .promises : .nextSteps
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                suggestion(first)
                suggestion(second)
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private enum Suggestion: String {
        case summary, decisions, promises, nextSteps, prepare, purpose

        var title: String {
            let key: LocalizedStringResource = switch self {
            case .summary: .init("Summarize this talk", table: "Assistant")
            case .decisions: .init("What did we decide?", table: "Assistant")
            case .promises: .init("Who promised what?", table: "Assistant")
            case .nextSteps: .init("What should I follow up on?", table: "Assistant")
            case .prepare: .init("How should I prepare?", table: "Assistant")
            case .purpose: .init("What is this meeting for?", table: "Assistant")
            }
            return String(memina: key)
        }

        var icon: String {
            switch self {
            case .summary, .purpose: "file-text"
            case .decisions: "check"
            case .promises, .nextSteps, .prepare: "list-checks"
            }
        }

        var label: String {
            switch self {
            case .summary: String(memina: "Summary")
            case .nextSteps: String(memina: .init("Next steps", table: "Assistant"))
            case .decisions, .promises, .prepare, .purpose: title
            }
        }
    }

    private func suggestion(_ suggestion: Suggestion) -> some View {
        Button {
            writing = true
            text = suggestion.title
        } label: {
            HStack(spacing: 6) {
                MeminaInlineIcon(suggestion.icon)
                Text(verbatim: suggestion.label)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .meminaText(.counter)
            .foregroundStyle(T3LoginTheme.muted)
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(T3LoginTheme.surface, in: .rect(cornerRadius: MeminaMobileCorners.control))
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(Text(verbatim: suggestion.title))
        .accessibilityIdentifier("talk-question-suggestion-\(suggestion.rawValue)")
    }

    private func send() {
        guard canSend else { return }
        let session = session
        let preview = session.usesTalkChatExamples
        let started: Bool
        switch context {
        case .talk(let talk, let meetingID):
            let id = talk.id
            started = chat.send(question, preview: preview, focusedTalkID: id, focusedMeetingID: meetingID) { question in
                try await session.askAgentAboutTalk(question, talkID: id, meetingID: meetingID)
            }
        case .person(let personID):
            started = chat.send(question, preview: preview, focusedPersonID: personID) { question in
                try await session.askAgentAboutPerson(question, personID: personID)
            }
        }
        guard started else { return }
        writing = false
        text = ""
        onSend()
        showsChat = true
    }
}

struct MeminaTalkTiming: View {
    let talk: ProfileTalk
    var startID = "talk-start-time"
    var durationID = "talk-duration"

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { start; duration }
            VStack(alignment: .leading, spacing: 6) { start; duration }
        }
        .meminaText(.counter)
        .foregroundStyle(T3LoginTheme.muted)
    }

    private var start: some View {
        let time = ProfileCopy.date(talk.startedAt, format: "MMM d, h:mm a")
        return Text(verbatim: time).monospacedDigit()
            .accessibilityLabel(Text(memina: "Started \(time)"))
            .accessibilityIdentifier(startID)
    }

    @ViewBuilder private var duration: some View {
        if talk.duration.isFinite, talk.duration > 0 {
            let length = talk.duration < 3600
                ? MeminaDurationFormat.precise(talk.duration) : MeminaDurationFormat.standard(talk.duration)
            Label {
                Text(verbatim: length).monospacedDigit()
            } icon: {
                MeminaInlineIcon("clock")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(memina: "Duration \(length)"))
            .accessibilityIdentifier(durationID)
        }
    }
}

private struct MeminaDraftPlanDetails {
    let notes: String?
    let context: MeminaTalkOverviewContent.Section?

    init(_ draft: MeminaHomeDraft, talk: ProfileTalk?, store: PeopleStore, owner: AccountProfile) {
        let plan = draft.stored ? store.profilePlans.first { $0.id == draft.id && $0.sourceTalkID == draft.talkID } : nil
        notes = Self.text(plan?.notes) ?? (talk == nil ? Self.text(draft.detail) : nil)

        guard let talk, let lineID = draft.lineID, MeminaTalkOverviewContent.hasReadySummary(talk) else {
            context = nil
            return
        }
        let names = TalkSpeakerNames(talk: talk, people: store.people, owner: owner)
        let overview = MeminaTalkOverviewContent(talk: talk, names: names)
        guard let related = overview.sections.first(where: { section in
            section.sources.contains { $0.id == lineID }
                || section.points.contains { $0.tokens.contains { $0.source?.id == lineID } }
        }) else {
            context = nil
            return
        }
        let supportingPoints = related.points.filter { point in
            Set(point.tokens.compactMap { $0.source?.id }) != [lineID]
        }
        context = .init(id: related.id, title: related.title,
                        points: supportingPoints.isEmpty ? related.points : supportingPoints, sources: related.sources)
    }

    private static func text(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

private struct MeminaReaderTalkSummary: View {
    @ScaledMetric(relativeTo: .body) private var bulletSize: CGFloat = 4
    private struct Point: Identifiable {
        let id: Int
        let topic: String?
        let text: String
    }

    private let voices: TalkVoicesContent
    private let points: [Point]
    private let emptySummary: MeminaSummaryPlaceholder
    private let results: [MeminaTalkContent.Result]

    init(talk: ProfileTalk, voices: TalkVoicesContent, names: TalkSpeakerNames) {
        self.voices = voices
        let overview = MeminaTalkOverviewContent(talk: talk, names: names)
        emptySummary = MeminaSummaryPlaceholder(status: talk.summaryStatus, message: overview.emptyMessage)
        results = MeminaTalkContent(talk: talk).results
        let details = talk.summaryDetails
        let sources = details?.recapSources ?? []
        points = overview.paragraphs.enumerated().map { index, paragraph in
            let topic: String?
            if sources.count == overview.paragraphs.count, !sources[index].isEmpty {
                let turns = Set(sources[index])
                topic = details?.topics.first { Set($0.source) == turns }.map { names.display($0.text) }
            } else { topic = nil }
            return Point(id: index, topic: topic, text: paragraph.text)
        }
    }

    var copyText: String {
        let recap = points.map { point in [point.topic, "• " + point.text].compactMap { $0 }.joined(separator: "\n") }
        let sections = [MeminaSymbolKind.task, .meeting, .decision].compactMap { kind -> String? in
            let items = results.filter { $0.kind == kind }
            guard !items.isEmpty else { return nil }
            return ([kind.title] + items.map { "• \($0.title)\n\($0.status)" }).joined(separator: "\n")
        }
        return (recap + sections).joined(separator: "\n\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            participants
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(Text(memina: "Summary"))
                if points.isEmpty {
                    emptySummary
                }
                ForEach(points) { point in
                    VStack(alignment: .leading, spacing: 5) {
                        if let topic = point.topic, !topic.isEmpty {
                            Text(verbatim: topic).meminaText(.label)
                                .accessibilityAddTraits(.isHeader)
                        }
                        bullet(point.text)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("conversation-talk-summary")
            ForEach([MeminaSymbolKind.task, .meeting, .decision]) { kind in
                let items = results.filter { $0.kind == kind }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle(Text(verbatim: kind.title))
                        ForEach(items) { item in
                            bullet(item.title, note: item.status)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var participants: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(Text(memina: "Participants"))
            if voices.voices.isEmpty {
                MeminaEmptyCard(title: Text(memina: "Participants not identified"))
            }
            MeminaPagedRows(voices.voices, id: \.id, identifier: "conversation-talk-more-participants") { voice in
                HStack(alignment: .center, spacing: 7) {
                    T3HomeAvatar(recipe: voice.avatar, photoData: voice.photoData, size: 20).accessibilityHidden(true)
                    Text(verbatim: voice.name).meminaText(.navigation)
                    if voice.suggested {
                        Text(memina: "Possible match").meminaText(.caption)
                            .foregroundStyle(T3LoginTheme.muted)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("conversation-talk-participants")
    }

    private func sectionTitle(_ text: Text) -> some View {
        text.meminaText(.label)
            .foregroundStyle(T3LoginTheme.link)
            .accessibilityAddTraits(.isHeader)
    }

    private func bullet(_ text: String, note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Circle().fill(T3LoginTheme.muted).frame(width: bulletSize, height: bulletSize)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + bulletSize }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: text).meminaText(.body)
                if let note {
                    Text(verbatim: note).meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MeminaMeetingPreparation: View {
    let meeting: MeminaMeetingConversationSource.Meeting

    private enum Section: CaseIterable, Hashable {
        case purpose, context, preparation
        var title: LocalizedStringResource {
            switch self {
            case .purpose: LocalizedStringResource("Purpose", table: "HomePlaceholders")
            case .context: LocalizedStringResource("What to know", table: "HomePlaceholders")
            case .preparation: LocalizedStringResource("What to prepare", table: "HomePlaceholders")
            }
        }
    }

    var body: some View {
        let groups = sections()
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    Text(memina: LocalizedStringResource("To prepare", table: "HomePlaceholders"))
                } icon: {
                    T3LoginIcon(name: "file-text", size: 14)
                }
                .meminaText(.label)
                .foregroundStyle(T3LoginTheme.link)
                .accessibilityAddTraits(.isHeader)
                ForEach(groups, id: \.section) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(Text(memina: group.section.title))\(Text(verbatim: ":"))")
                            .meminaText(.label)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.items, id: \.self) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(T3LoginTheme.muted).frame(width: 4, height: 4)
                                    .padding(.top, 8).accessibilityHidden(true)
                                Text(verbatim: item).meminaText(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.leading, 17)
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("meeting-preparation-summary")
        }
    }

    private func sections() -> [(section: Section, items: [String])] {
        var items: [Section: [String]] = [:]
        if let name = meeting.participants, !name.isEmpty {
            items[.context, default: []].append(String(memina: "With") + ": " + name)
        }
        if !meeting.location.isEmpty {
            items[.context, default: []].append(String(memina: "Where") + ": " + meeting.location)
        }

        let objectives = ["decide", "agree", "review", "discuss", "choose", "решить", "обсудить", "согласовать", "выбрать"]
        let conjunctions = [" and ", " и "]
        for raw in meeting.notes.components(separatedBy: .newlines) {
            let note = raw.replacingOccurrences(of: #"^\s*(?:[-•*]|\d+[.)])\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !note.isEmpty else { continue }
            let labels: [(Section, [String])] = [
                (.purpose, ["Purpose", "Goal", "Objective", "Цель"]),
                (.context, ["Context", "What to know", "Контекст", "Что знать", "Что важно знать"]),
                (.preparation, ["Preparation", "To prepare", "What to prepare", "Подготовка", "Что подготовить"])
            ]
            if let field = labels.first(where: { row in
                row.1.contains { note.lowercased().hasPrefix($0.lowercased() + ":") }
            }), let colon = note.firstIndex(of: ":") {
                let value = note[note.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { items[field.0, default: []].append(value) }
                continue
            }
            if let split = conjunctions.flatMap({ join in
                objectives.compactMap { verb -> (Range<String.Index>, String.Index)? in
                    guard let range = note.range(of: join + verb + " ", options: .caseInsensitive) else { return nil }
                    return (range, note.index(range.lowerBound, offsetBy: join.count))
                }
            }).min(by: { $0.0.lowerBound < $1.0.lowerBound }) {
                items[.preparation, default: []].append(String(note[..<split.0.lowerBound]))
                let purpose = note[split.1...]
                items[.purpose, default: []].append(purpose.prefix(1).uppercased() + purpose.dropFirst())
            } else {
                let section: Section = objectives.contains { note.lowercased().hasPrefix($0 + " ") }
                    ? .purpose : .preparation
                items[section, default: []].append(note)
            }
        }

        return Section.allCases.compactMap { section in
            guard let values = items[section], !values.isEmpty else { return nil }
            var seen: Set<String> = []
            return (section, values.filter { seen.insert($0).inserted })
        }
    }
}

struct MeminaTranscriptSectionHeader: View {
    let section: MeminaConversationSection
    let title: String
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Circle().strokeBorder(T3LoginTheme.muted.opacity(0.65), lineWidth: 1)
                            .frame(width: 9, height: 9).accessibilityHidden(true)
                        Text(verbatim: section.timeLabel)
                            .meminaText(.counter).monospacedDigit()
                            .foregroundStyle(T3LoginTheme.muted)
                    }
                    Text(verbatim: title)
                        .meminaText(.label).meminaBalancedLines()
                        .padding(.leading, 17).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                T3LoginIcon(name: open ? "chevron-up" : "chevron-down", size: 16)
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44).padding(.vertical, 9).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityValue(open ? Text(memina: "Expanded") : Text(memina: "Collapsed"))
        .accessibilityIdentifier("conversation-transcript-section")
    }
}

struct MeminaConversationSection: Identifiable {
    var id: UUID { lines[0].id }
    let title: String?
    let lines: [ProfileTranscriptLine]

    var shortExcerpt: String? {
        let text = lines[0].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && text.count <= 92 ? text : nil
    }

    var timeLabel: String {
        let start = TalkVoicesContent.timestamp(lines[0].offset)
        let last = lines[lines.count - 1]
        let end = TalkVoicesContent.timestamp(last.endOffset ?? last.offset)
        return start == end ? start : "\(start) → \(end)"
    }

    static func sections(for talk: ProfileTalk, lines: [ProfileTranscriptLine]) -> [Self] {
        var headings: [UUID: String] = [:]
        if let summary = talk.summaryDetails {
            for topic in summary.topics where !topic.text.isEmpty {
                if let anchor = summary.validAnchors(for: topic, in: talk).min(by: { $0.startMS < $1.startMS }) {
                    headings[anchor.segmentID] = topic.text
                }
            }
        }
        for event in TalkAnalysisValidation.current(for: talk)?.events ?? [] where !event.title.isEmpty {
            if let first = (event.currentEvidence ?? event.evidence).min(by: { $0.start < $1.start }) {
                headings[first.segmentID] = event.title
            }
        }

        var sections: [Self] = []
        var block: [ProfileTranscriptLine] = []
        for line in lines {
            if let first = block.first,
               headings[line.id] != nil || block.count == 6 || line.offset - first.offset > 90 {
                sections.append(.init(title: headings[first.id], lines: block))
                block.removeAll(keepingCapacity: true)
            }
            block.append(line)
        }
        if let first = block.first { sections.append(.init(title: headings[first.id], lines: block)) }
        return sections
    }
}

private struct MeminaDecisionPassage: Identifiable {
    struct Keyword: TextAttribute { let order: Int }

    var id: UUID { line.id }
    let line: ProfileTranscriptLine
    let isAnchor: Bool
    let isEvidence: Bool
    let ranges: [Range<String.Index>]
    let startOrder: Int

    var text: Text {
        var position = line.text.startIndex
        var result = Text(verbatim: "")
        for (index, range) in ranges.enumerated() {
            result = Text("\(result)\(Text(verbatim: String(line.text[position..<range.lowerBound])))\(Text(verbatim: String(line.text[range])).customAttribute(Keyword(order: startOrder + index)))")
            position = range.upperBound
        }
        return Text("\(result)\(Text(verbatim: String(line.text[position...])))")
    }

    static func context(for decision: MeminaDecision, talk: ProfileTalk, lines: [ProfileTranscriptLine]) -> [Self] {
        let event = TalkAnalysisValidation.current(for: talk)?.events.first {
            $0.id == decision.id.eventID || ($0.kind == "decision" && $0.title == decision.anchor.extractedTitle
                && ($0.currentEvidence ?? $0.evidence).contains { $0.segmentID == decision.anchor.lineID })
        }
        let evidence = Set(((event?.evidence ?? []) + (event?.currentEvidence ?? [])
            + [event?.proposalEvidence].compactMap { $0 }).map(\.segmentID)).union([decision.anchor.lineID])
        var indices = Set<Int>()
        for index in lines.indices where evidence.contains(lines[index].id) {
            indices.formUnion(max(0, index - 1)...min(lines.count - 1, index + 1))
        }
        let keywords = Set(words(decision.title + " " + decision.anchor.extractedTitle).map(\.word).filter {
            $0.count >= 4 && !["this", "that", "with", "from", "have", "they", "will", "were", "then"].contains($0)
        })
        let agreementWords: Set<String> = ["yes", "agreed", "decided", "решили", "согласны", "договорились", "да"]
        var order = 0
        return indices.sorted().map { index in
            let line = lines[index]
            let anchor = line.id == decision.anchor.lineID
            let supported = evidence.contains(line.id)
            let tokens = supported ? words(line.text) : []
            var ranges = tokens.filter { token in
                keywords.contains(token.word) || token.word.allSatisfy(\.isNumber)
                    || (anchor && agreementWords.contains(token.word))
            }.prefix(12).map(\.range)
            if anchor && ranges.isEmpty {
                ranges = tokens.filter { $0.word.count >= 5 }.prefix(4).map(\.range)
            }
            let passage = Self(line: line, isAnchor: anchor, isEvidence: supported, ranges: ranges, startOrder: order)
            order += ranges.count
            return passage
        }
    }

    private static func words(_ text: String) -> [(word: String, range: Range<String.Index>)] {
        var tokens: [(String, Range<String.Index>)] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { word, range, _, _ in
            if let word { tokens.append((word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil), range)) }
        }
        return tokens
    }
}

private struct MeminaDecisionHighlight: TextRenderer {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                if let keyword = run[MeminaDecisionPassage.Keyword.self] {
                    let amount = min(1, max(0, progress - Double(keyword.order)))
                    var tinted = context
                    tinted.addFilter(.colorMultiply(.white.mix(with: T3LoginTheme.link, by: amount)))
                    tinted.draw(run)
                } else {
                    context.draw(run)
                }
            }
        }
    }
}

private struct MeminaReaderSizeIcon: View {
    let compact: Bool

    var body: some View {
        ZStack {
            T3LoginIcon(name: "arrow-up-right", size: 11)
                .rotationEffect(.degrees(compact ? 180 : 0)).offset(x: 3, y: -3)
            T3LoginIcon(name: "arrow-up-right", size: 11)
                .rotationEffect(.degrees(compact ? 0 : 180)).offset(x: -3, y: 3)
        }
    }
}

struct MeminaTranscriptAudioBar: View {
    let player: AudioPlayerService
    let peaks: [Double]
    let markers: [Double]
    let play: () -> Void
    let seek: (Double) -> Void
    var scrubbing: (Bool) -> Void = { _ in }
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var largeWaveform = false
    @State private var draggingWaveform = false
    private let rates = [1.0, 1.25, 1.5, 2.0]
    private var elapsed: Double { player.progress * player.duration }

    var body: some View {
        VStack(spacing: 0) {
            if largeWaveform {
                waveform(height: 68).padding(.horizontal, 8)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    playButton
                    elapsedLabel
                    if !largeWaveform { waveform(height: 46).frame(minWidth: 64).layoutPriority(-1) }
                    durationLabel
                    if largeWaveform { Spacer(minLength: 0) }
                    rateButton
                    sizeButton
                }
                VStack(spacing: 0) {
                    if !largeWaveform { waveform(height: 46).padding(.horizontal, 8) }
                    HStack(spacing: 4) {
                        playButton
                        elapsedLabel
                        Spacer(minLength: 0)
                        durationLabel
                        rateButton
                        sizeButton
                    }
                }
            }
            if let error = player.errorMessage {
                Text(verbatim: error).foregroundStyle(T3LoginTheme.error).padding(.bottom, 5)
            }
            Rectangle().fill(T3LoginTheme.border).frame(height: 1).accessibilityHidden(true)
        }
        .meminaText(.counter).monospacedDigit()
        .padding(.top, 4)
        .background(T3LoginTheme.surface,
                    in: .rect(topLeadingRadius: MeminaMobileCorners.container, topTrailingRadius: MeminaMobileCorners.container))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("conversation-transcript-audio")
    }

    private var playButton: some View {
        Button(action: play) {
            T3LoginIcon(name: player.isPlaying ? "pause" : "play", size: 16)
                .frame(width: 36, height: 36).background(T3LoginTheme.input, in: Circle())
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(Text(memina: player.isPlaying ? "Pause recording" : "Play recording"))
        .accessibilityIdentifier("talk-play-recording")
    }

    private var elapsedLabel: some View {
        Text(verbatim: TalkVoicesContent.timestamp(elapsed)).fixedSize()
            .accessibilityLabel(TalkVoicesContent.spokenTime(elapsed))
            .accessibilityIdentifier("talk-playback-time")
    }

    private var durationLabel: some View {
        Text(verbatim: TalkVoicesContent.timestamp(player.duration)).fixedSize()
            .foregroundStyle(T3LoginTheme.muted)
            .accessibilityLabel(TalkVoicesContent.spokenTime(player.duration))
    }

    private var rateButton: some View {
        let label = player.rate.formatted(.number.precision(.fractionLength(0...2))) + "×"
        return Button {
            let index = rates.firstIndex(of: player.rate) ?? 0
            player.setRate(rates[(index + 1) % rates.count])
        } label: {
            Text(verbatim: label).meminaText(.label).fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(Text(memina: LocalizedStringResource("Playback speed", table: "HomePlaceholders")))
        .accessibilityValue(label)
        .accessibilityIdentifier("conversation-playback-speed")
    }

    private var sizeButton: some View {
        Button {
            withAnimation(appReduced ? nil : T3HomeMotion.transition) { largeWaveform.toggle() }
        } label: {
            MeminaReaderSizeIcon(compact: largeWaveform)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityLabel(Text(memina: LocalizedStringResource(
            largeWaveform ? "Collapse waveform" : "Expand waveform", table: "HomePlaceholders")))
        .accessibilityIdentifier("conversation-waveform-size")
    }

    private func waveform(height: CGFloat) -> some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack {
                if peaks.isEmpty {
                    Capsule().fill(T3LoginTheme.border).frame(height: 2)
                } else {
                    MeminaMeasuredWave(peaks: peaks, progress: player.progress, tint: T3LoginTheme.text)
                        .frame(height: height - 15)
                }
                Canvas { context, size in
                    let x = max(2, min(size.width - 2, size.width * player.progress))
                    let bottom = size.height - 6
                    for time in markers where time.isFinite && (0...player.duration).contains(time) {
                        let position = max(1.5, min(size.width - 1.5, size.width * time / player.duration))
                        let dot = Path(ellipseIn: CGRect(x: position - 1.5, y: bottom, width: 3, height: 3))
                        context.fill(dot, with: .color(T3LoginTheme.muted.opacity(0.65)))
                    }
                    var playhead = Path()
                    playhead.move(to: CGPoint(x: x, y: 1))
                    playhead.addLine(to: CGPoint(x: x, y: bottom))
                    context.stroke(playhead, with: .color(T3LoginTheme.link), lineWidth: 1)
                    for y in [CGFloat(1), bottom] {
                        let tip = Path(ellipseIn: CGRect(x: x - 2, y: y - 1, width: 4, height: 3))
                        context.fill(tip, with: .color(T3LoginTheme.link))
                    }
                }
                .allowsHitTesting(false)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged {
                    if !draggingWaveform {
                        draggingWaveform = true
                        scrubbing(true)
                    }
                    seek(Double($0.location.x / width) * player.duration)
                }
                .onEnded {
                    seek(Double($0.location.x / width) * player.duration)
                    draggingWaveform = false
                    scrubbing(false)
                })
            .onDisappear {
                if draggingWaveform {
                    draggingWaveform = false
                    scrubbing(false)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(memina: LocalizedStringResource("Recording position", table: "Talks")))
        .accessibilityValue(TalkVoicesContent.spokenTime(elapsed))
        .accessibilityAdjustableAction { direction in
            seek(player.currentTime + (direction == .increment ? 5 : -5))
        }
        .accessibilityIdentifier("conversation-audio-waveform")
    }
}
