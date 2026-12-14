import SwiftUI
import UIKit

struct MeminaChatView: View {
    @State private var draft = ""
    @State private var typing: MiTypingMotion?
    @BandDismiss private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var writing: Bool
    @State private var inlineSelections: [UUID: MeminaAgentInlineActions.Selection] = [:]
    @State private var sourceDestination: SourceDestination?
    @State private var personDestination: UUID?
    @State private var conversationPresentationID = UUID()
    @State private var sourceError: String?
    @State private var voice = MeminaAgentVoiceCapture()
    @State private var dictationBase: String?
    @State private var followsLatest = true
    @State private var newReplyID: UUID?
    @State private var panel: Panel = .conversation
    @State private var presentationExchangeID: UUID?
    @State private var keepsQuestionAtTop = false
    @State private var messageFieldFrame = CGRect.zero
    @State private var sendFlight: MeminaChatSendFlight?
    @State private var catalogs = MeminaChatCatalogCache()
    /// GPT thinks with more effort for the next replies, until turned off or the chat closes.
    @State private var thinkLonger = false
    private let conversationWidth: CGFloat = 620
    /// This month's spend against the budget on the server, read after every reply.
    @State private var usage: PersonalAgentUsage?
    private enum Panel { case conversation, history }
    private var miVisible: Bool { panel == .conversation && sourceDestination == nil && personDestination == nil && scenePhase == .active }
    /// Without a line the talk opens at its start.
    private struct SourceDestination: Hashable { let talkID: UUID; let lineID: UUID? }
    @State private var copied: UUID?
    init(opensAtQuestion: Bool = false) {
        _keepsQuestionAtTop = State(initialValue: opensAtQuestion)
    }

    private var chat: MeminaChatModel { session.assistantChat }
    private var contextTitle: String? {
        guard let conversation = chat.selectedConversation else { return nil }
        if let id = conversation.focusedPersonID {
            return session.people.person(id)?.fullName ?? String(memina: "Person unavailable")
        }
        guard let talkID = conversation.focusedTalkID else { return nil }
        if let meetingID = conversation.focusedMeetingID {
            return session.people.profilePlans.first { $0.id == meetingID && $0.dismissedAt == nil }?.title
                ?? String(memina: .init("Meeting unavailable", table: "Assistant"))
        }
        return session.people.profileTalks.first { $0.id == talkID }?.title ?? String(memina: "Talk unavailable")
    }
    private var isPreview: Bool {
        if let conversation = chat.selectedConversation,
           conversation.focusedTalkID != nil || conversation.focusedPersonID != nil { return session.usesTalkChatExamples }
        return session.demoEnabled
    }
    private var cleanDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { cleanDraft.unicodeScalars.count > 500 }
    /// A reply is arriving in the open chat. One in another chat keeps running and only holds the composer.
    private var isResponding: Bool { chat.isReplyingHere || presentationExchangeID != nil }
    private var canSend: Bool { !chat.isReadOnly && !chat.isLoading && !voice.isActive && !cleanDraft.isEmpty && !tooLong }
    private var microphoneInUse: Bool {
        session.activeCapture.audio.state != .idle || session.activeCapture.audio.isStarting ||
        session.activeEnrollment.audio.state != .idle || session.activeEnrollment.audio.isStarting
    }

    var body: some View {
        if chat.isRestoringHistory {
            VStack(spacing: 0) {
                header
                MDSLoader()
                    .foregroundStyle(T3LoginTheme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(T3LoginTheme.background.ignoresSafeArea())
            .accessibilityAddTraits(.isModal)
        } else {
            readyChat
        }
    }

    private var readyChat: some View {
        NavigationStack {
            Group {
                switch panel {
                case .conversation: chatContent
                case .history:
                    MeminaChatHistoryView(chat: chat, onBack: { show(.conversation) },
                        onSelect: selectConversation, onNew: startNewConversation)
                }
            }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $personDestination) { id in
                    PersonProfileView(personID: id, store: session.people, backTitle: String(memina: "Back to assistant"))
                }
                .navigationDestination(item: $sourceDestination) { source in
                    MeminaTalkDetailView(talkID: source.talkID, store: session.people,
                        opensTranscript: source.lineID != nil, initialSourceLine: source.lineID,
                        backAccessibilityLabel: String(memina: "Back to assistant"), showsQuestionBar: false)
                }
        }
        .onAppear {
            chat.refreshExpiration()
            draft = chat.currentDraft
        }
        .onChange(of: draft) { _, text in chat.saveDraft(text) }
        .onChange(of: chat.isReadOnly) { _, readOnly in
            if readOnly { writing = false; retainPartialVoice(); voice.cancel() }
        }
        .task(id: copied) {
            guard copied != nil else { return }
            do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
            copied = nil
        }
        .task(id: chat.nextExpiration) {
            guard let expiry = chat.nextExpiration else { return }
            do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) }
            catch { return }
            chat.refreshExpiration()
        }
        .task(id: chat.isLoading) {
            guard !chat.isLoading else { return }
            usage = await session.personalAgentUsage()
        }
        // A pending reply keeps loading after the sheet closes and is saved into the chat history
        .onDisappear { retainPartialVoice(); chat.saveDraft(draft); chat.flushDraft(); voice.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { chat.refreshExpiration() }
            if phase == .background { retainPartialVoice(); chat.saveDraft(draft); chat.flushDraft(); voice.cancel() }
            else if phase == .inactive, !voice.isStarting { voice.pause() }
        }
        .onChange(of: voice.completionRevision) {
            if let text = voice.finalTranscript {
                updateDictationText(text)
                dictationBase = nil
                writing = true
            }
        }
        .onChange(of: voice.transcript) { _, text in updateDictationText(text) }
        .onChange(of: writing) { _, focused in
            if focused, voice.phase == .failed { retainPartialVoice(); voice.cancel() }
        }
        .environment(\.meminaGlyphAccent, T3LoginTheme.primary)
        .environment(\.t3ChatControls, true)
        .environment(\.meminaPieceReduceMotion, reduceMotion)
        .accessibilityAddTraits(.isModal)
    }

    private var chatContent: some View {
        VStack(spacing: 0) {
            header
            ZStack {
            GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        if chat.exchanges.isEmpty { welcome.frame(minHeight: max(300, geometry.size.height - 48)) }
                        if chat.focusedReviewID == nil, let error = chat.storageError { storageNotice(error) }
                        MeminaPagedRows(chat.exchanges, newestFirst: true, identifier: "chat-load-more",
                            onPrepend: { id in proxy.scrollTo(id, anchor: .top) }, focusedID: chat.focusedReviewID,
                            onFocusReady: { id in
                                if let id { proxy.scrollTo(id, anchor: .top) }
                                else if let latest = chat.exchanges.last?.id {
                                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                                        proxy.scrollTo(latest, anchor: .top)
                                    }
                                }
                            }, onLatest: { chat.returnToLatest() }) { exchange in
                            exchangeView(exchange, viewportHeight: geometry.size.height)
                                .frame(minHeight: exchange.id == chat.exchanges.last?.id
                                    ? max(0, geometry.size.height - 20) : 0, alignment: .top)
                                .id(exchange.id)
                        }
                        Color.clear.frame(height: 1).id("chat-bottom")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, chat.exchanges.isEmpty ? 8 : 28)
                    .padding(.bottom, 20)
                    .frame(maxWidth: conversationWidth)
                    .frame(maxWidth: .infinity)
                }
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .accessibilityIdentifier("assistant-scroll")
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height - geometry.contentOffset.y - geometry.containerSize.height < 110
                } action: { _, nearBottom in
                    followsLatest = nearBottom
                    if nearBottom { newReplyID = nil }
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting { keepsQuestionAtTop = false }
                }
                .task(id: chat.exchanges.last?.id) {
                    guard keepsQuestionAtTop, let latest = chat.exchanges.last?.id else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                        proxy.scrollTo(latest, anchor: .top)
                    }
                }
                .onChange(of: geometry.size.height) { _, _ in
                    // Retain the question's anchor while the keyboard finishes dismissing.
                    guard keepsQuestionAtTop, let latest = chat.exchanges.last?.id else { return }
                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                        proxy.scrollTo(latest, anchor: .top)
                    }
                }
                .onChange(of: chat.pendingID) { old, new in
                    guard new == nil, let old else { return }
                    // A reply that finished in another chat is already in its own history.
                    guard let finished = chat.exchanges.first(where: { $0.id == old }) else { return }
                    guard finished.response != nil else {
                        presentationExchangeID = nil
                        return
                    }
                    if !keepsQuestionAtTop && !followsLatest { newReplyID = finished.id }
                }
                .overlay(alignment: .bottom) {
                    if let replyID = newReplyID {
                        Button {
                            newReplyID = nil; followsLatest = true; keepsQuestionAtTop = true
                            withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                                proxy.scrollTo(replyID, anchor: .top)
                            }
                        } label: {
                            HStack(spacing: 7) {
                                T3ChatArrow().rotationEffect(.degrees(180))
                                Text("New reply").meminaText(.button)
                            }
                            .foregroundStyle(T3LoginTheme.text)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(T3LoginTheme.primary, in: .rect(cornerRadius: MeminaMobileCorners.control))
                            .contentShape(.rect)
                        }
                        .buttonStyle(T3HomeControlStyle()).padding(.bottom, 8)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                        .accessibilityIdentifier("chat-new-reply")
                    }
                }
            }
            }
            .id(conversationPresentationID)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 16)),
                removal: .opacity.combined(with: .offset(y: -12)).combined(with: .scale(scale: 0.985))))
            }
            .background {
                GeometryReader { geometry in
                    let showGlyphs = thinkLonger && miVisible && !chat.isReadOnly
                    MeminaT3GlyphField(placement: .chat, isVisible: showGlyphs)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .opacity(showGlyphs ? 1 : 0)
                }
                .animation(reduceMotion ? nil : T3LoginTheme.transition, value: thinkLonger)
            }
            .contentShape(.rect)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { if chat.isReadOnly { readOnlyFooter } else { composer } }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .coordinateSpace(name: "assistant-send-space")
        .overlay(alignment: .topLeading) {
            if let sendFlight { MeminaChatFlyingMessage(flight: sendFlight) }
        }
        .task(id: sendFlight?.id) {
            guard let id = sendFlight?.id else { return }
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            guard sendFlight?.id == id else { return }
            // Transfer to the real bubble in one frame, without crossfading duplicate glyphs.
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { sendFlight = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            MeminaChatIconButton("menu-2", label: "Chat history", identifier: "chat-history") {
                prepareToNavigate(); show(.history)
            }
            .disabled(chat.isRestoringHistory)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Mi").meminaText(.section)
                    .foregroundStyle(T3LoginTheme.text).accessibilityAddTraits(.isHeader)
                if let contextTitle {
                    HStack(alignment: .top, spacing: 8) {
                        Group {
                            if chat.selectedConversation?.focusedMeetingID != nil {
                                MeminaInlineIcon("calendar-days", beside: .caption)
                            } else if chat.selectedConversation?.focusedPersonID != nil {
                                MeminaInlineIcon("user-round", beside: .caption)
                            } else {
                                MeminaInlineIcon("audio-lines", beside: .caption)
                            }
                        }
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                        Text(verbatim: contextTitle)
                            .meminaText(.caption)
                            .modifier(MeminaHomePreviewLines(typeSize.isAccessibilitySize ? 3 : 2, label: contextTitle))
                    }
                    .foregroundStyle(T3LoginTheme.muted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: contextTitle))
                    .accessibilityIdentifier(chat.selectedConversation?.focusedPersonID == nil ? "chat-focused-talk" : "chat-focused-person")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .layoutPriority(1)
            MeminaChatIconButton("plus", label: "New chat", identifier: "chat-new") { startNewConversation() }
                .disabled(chat.isRestoringHistory)
            MeminaChatIconButton("xmark", label: "Close assistant", identifier: "chat-close") {
                prepareToNavigate(); dismiss()
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            MeminaMiLiveMark(clip: voice.isActive ? .voice : (writing || !draft.isEmpty ? .focus : .welcome),
                             playing: miVisible && (!voice.isActive || voice.phase == .listening),
                             level: voice.isActive ? voice.level : 0, typing: typing)
                .frame(width: 132, height: 132)
                .frame(height: 144)
                .padding(.bottom, 16)
                .accessibilityIdentifier("chat-mi-welcome")
            Text("What’s on your mind?")
                .meminaText(.screenTitle)
                .foregroundStyle(T3LoginTheme.text)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text("A thought, a talk, a next step")
                .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                .multilineTextAlignment(.center).padding(.top, 10)
            Spacer(minLength: 40)
            suggestions
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
    }

    /// Asked in the app language, so a live reply answers in it too.
    private var starterQuestions: [String] {
        [String(memina: "What needs my attention?"), String(memina: "Summarize my latest talk"), String(memina: "Draft my next task")]
    }

    private var suggestions: some View { suggestionRows(starterQuestions, identifier: "chat-suggestion") }

    /// Questions one tap away: the starters on an empty chat and GPT's follow-ups under the latest reply.
    private func suggestionRows(_ questions: [String], identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                Button { send(question) } label: {
                    HStack(spacing: 12) {
                        Text(question).meminaText(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        T3ChatIcon("arrow-up-right", size: 16, scales: false)
                    }
                    .foregroundStyle(T3LoginTheme.muted)
                    .padding(.horizontal, 8).padding(.vertical, 10).frame(minHeight: 46)
                    .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle()).disabled(isResponding || chat.isLoading || chat.isReadOnly)
                .accessibilityIdentifier("\(identifier)-\(index)")
                if index < questions.count - 1 { Rectangle().fill(T3LoginTheme.border).frame(height: 0.5).padding(.horizontal, 8) }
            }
        }
    }

    /// Says why nothing can be sent here before offering the way forward.
    private var readOnlyFooter: some View {
        VStack(spacing: 12) {
            Text(readOnlyReason)
                .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("chat-read-only-reason")
            Button(action: startNewConversation) {
                T3ChatLabel(String(memina: "Start a new chat"), icon: "plus")
            }
                .buttonStyle(T3LoginButtonStyle(variant: .outline))
                .accessibilityIdentifier("chat-read-only-new")
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-read-only")
    }

    private var readOnlyReason: String {
        if chat.selectedConversation?.isLegacy == true {
            return String(memina: "These earlier conversations are kept for reading\nNew messages start a new chat")
        }
        return String(memina: "This chat closed an hour after your last message\nYou can read it here and keep going in a new one")
    }

    private func show(_ next: Panel) {
        withAnimation(reduceMotion ? nil : T3LoginTheme.transition) { panel = next }
    }
    private func prepareToNavigate() {
        typing = nil
        writing = false; retainPartialVoice(); voice.cancel()
        sendFlight = nil; presentationExchangeID = nil; keepsQuestionAtTop = false
        chat.saveDraft(draft)
    }
    private func selectConversation(_ id: UUID) {
        prepareToNavigate(); chat.selectConversation(id); draft = chat.currentDraft
        inlineSelections = [:]; sourceError = nil; followsLatest = true; newReplyID = nil
        show(.conversation)
    }
    private func startNewConversation() {
        let hasConversation = !chat.exchanges.isEmpty || panel != .conversation
        prepareToNavigate()
        withAnimation(reduceMotion ? T3LoginTheme.transition : T3HomeMotion.transition) {
            chat.newConversation(); draft = chat.currentDraft
            inlineSelections = [:]; sourceError = nil; followsLatest = true; newReplyID = nil
            if hasConversation { conversationPresentationID = UUID() }
            panel = .conversation
        }
    }

    private func exchangeView(_ exchange: MeminaChatModel.Exchange, viewportHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(exchange.question)
                .meminaText(.body).foregroundStyle(T3LoginTheme.text)
                .textSelection(.enabled)
                .padding(.horizontal, 16).padding(.vertical, 13)
                .background(T3LoginTheme.surface, in: .rect(cornerRadius: MeminaMobileCorners.container))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("assistant-send-space")) } action: { frame in
                    guard sendFlight?.id == exchange.id, sendFlight?.destination != frame else { return }
                    withAnimation(T3HomeMotion.transition) {
                        sendFlight?.destination = frame
                    }
                }
                .opacity(sendFlight?.id == exchange.id ? 0 : 1)
                .accessibilityIdentifier("chat-question-\(exchange.id)")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 32)
                .accessibilityLabel("You: \(exchange.question)")
            let streamed = chat.pendingID == exchange.id ? chat.partialReply : ""
            let waiting = chat.pendingID == exchange.id && streamed.isEmpty
            VStack(alignment: .leading, spacing: 14) {
                MeminaChatReplyHeading(
                    phase: waiting ? .waiting : (exchange.response != nil || !streamed.isEmpty ? .answer : .other),
                    startedAt: chat.pendingStartedAt ?? exchange.createdAt ?? .distantPast, visible: miVisible,
                    typing: exchange.id == chat.exchanges.last?.id && !isResponding ? typing : nil)
                if let review = exchange.dayReview {
                    if let error = chat.storageError { storageNotice(error) }
                    MeminaDayReviewMessage(review: review, reveals: !reduceMotion && chat.focusedReviewID == exchange.id
                        && (exchange.createdAt.map { Date.now.timeIntervalSince($0) < 60 } ?? false))
                }
                if exchange.response != nil || !streamed.isEmpty {
                    // One view from the first streamed words to the checked reply, so the text never flashes.
                    // A streamed reply has been read as it arrived and is not written out again.
                    let resources = exchange.response.map { catalogs.catalog(response: $0, people: session.people.visiblePeople, talks: session.people.profileTalks) } ?? []
                    MeminaChatReplyText(text: exchange.response?.message ?? streamed, resources: resources, openResource: openResource,
                        reveals: exchange.response != nil && presentationExchangeID == exchange.id && !reduceMotion && miVisible,
                        streaming: exchange.response == nil) {
                            if presentationExchangeID == exchange.id {
                                withAnimation(reduceMotion ? nil : T3LoginTheme.transition) { presentationExchangeID = nil }
                            }
                        }
                        .id(exchange.id)
                        .background {
                            // A long reply can be readable well before the end of the scroll view.
                            if newReplyID == exchange.id {
                                Color.clear.onGeometryChange(for: Bool.self) { proxy in
                                    let frame = proxy.frame(in: .scrollView)
                                    return frame.height > 0 && frame.minY + min(24, frame.height) <= viewportHeight
                                } action: { reached in
                                    if reached && newReplyID == exchange.id { newReplyID = nil }
                                }
                            }
                        }
                        .transition(.opacity)
                }
                if let response = exchange.response {
                    let resources = catalogs.catalog(response: response, people: session.people.visiblePeople, talks: session.people.profileTalks)
                    if presentationExchangeID != exchange.id {
                    VStack(alignment: .leading, spacing: 0) {
                    if let chart = response.chartData {
                        // Under the text it illustrates, once the text is in.
                        MeminaChatChartView(chart: chart, people: session.people.visiblePeople)
                            .padding(.top, 10).padding(.bottom, 18)
                            .transition(.opacity)
                    }
                    MeminaAgentInlineActions(response: response, confirmation: exchange.confirmation,
                        isPreview: exchange.isPreview, actionsEnabled: !chat.isReadOnly,
                        selection: Binding(get: { inlineSelections[exchange.id] },
                            set: { inlineSelections[exchange.id] = $0 }),
                        onExpand: { writing = false; followsLatest = false },
                        onOpenSource: openSource, resources: resources, onOpenResource: openResource,
                        currentPlanDate: response.draft?.planID.flatMap { id in
                            session.people.activeProfilePlans.first { $0.id == id }?.date
                        },
                        onConfirm: { chat.confirm(exchange.id) { session.people.confirmAgentDraft($0) } },
                        onDismiss: { chat.dismissDraft(exchange.id) })
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 18) {
                            replyActions(exchange, response)
                            if exchange.answerSeconds != nil { Spacer(minLength: 0) }
                            answerTime(exchange)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 18) { replyActions(exchange, response) }
                            answerTime(exchange)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            replyActions(exchange, response)
                            answerTime(exchange)
                        }
                    }
                    if let followUps = response.followUps, !followUps.isEmpty, exchange.id == chat.exchanges.last?.id,
                       !chat.isLoading, !chat.isReadOnly {
                        suggestionRows(followUps, identifier: "chat-follow-up")
                            .padding(.top, 6)
                            .transition(.opacity)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Suggested questions")
                    }
                    }
                    }
                }
                if let error = exchange.error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("chat-error")
                        if exchange.response == nil && !exchange.isPreview && !chat.isReadOnly && exchange.retryable != false {
                            Button { chat.retry(exchange.id, request: request) } label: {
                                T3ChatLabel(String(memina: "Try again"), icon: "arrow.clockwise")
                            }
                            .buttonStyle(T3LoginButtonStyle(variant: .link, expands: false))
                            .disabled(chat.isLoading).accessibilityIdentifier("chat-retry")
                        }
                        if exchange.response == nil && exchange.isPreview && !chat.isReadOnly { suggestions }
                    }
                }
            }
        }
        .animation(reduceMotion ? T3LoginTheme.transition : T3HomeMotion.transition, value: exchange.response?.clientRequestID)
        .accessibilityElement(children: .contain).accessibilityIdentifier("chat-exchange-\(exchange.id)")
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if voice.isActive {
                HStack(spacing: 12) {
                    // An empty chat already has the listening pose in its welcome illustration.
                    if !chat.exchanges.isEmpty {
                        MeminaMiLiveMark(clip: .voice, playing: miVisible && voice.phase == .listening, level: voice.level)
                            .frame(width: 64, height: 48)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(voice.composerStatus).meminaText(.secondary)
                        MeminaMiVoiceMeter(level: voice.level, active: voice.phase == .listening)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(T3LoginTheme.muted)
                .padding(.horizontal, 8)
                .accessibilityElement(children: .ignore).accessibilityLabel(voice.composerStatus)
            }
            if let error = voice.errorMessage {
                Text(error).meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chat-audio-source-error")
            } else if let sourceError {
                MeminaEmptyCard(title: Text(verbatim: sourceError))
                    .accessibilityIdentifier("chat-audio-source-error")
            }
            if chat.isReplyingElsewhere, let owner = chat.pendingConversationID {
                // One paid reply at a time: the other chat finishes first, and nothing is cancelled.
                HStack(spacing: 10) {
                    Circle().fill(T3LoginTheme.primary).frame(width: 6, height: 6).accessibilityHidden(true)
                    Text("Mi is replying in another chat").meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Open") { selectConversation(owner) }
                        .buttonStyle(T3LoginButtonStyle(variant: .link, expands: false))
                        .accessibilityHint("Opens the chat that is waiting for a reply")
                        .accessibilityIdentifier("chat-open-replying")
                }
                .padding(.horizontal, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("chat-replying-elsewhere")
            }
            composerTools
            MeminaMiComposer(text: editedDraft, focus: $writing, prompt: String(memina: "Message Mi"), context: .chat,
                             voice: voice, microphoneBusy: microphoneInUse, tooLong: tooLong, canSend: canSend,
                             isResponding: isResponding, startDictation: startDictation, submit: submitOrStop)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("assistant-send-space")) } action: {
                    messageFieldFrame = $0
                }
            if tooLong {
                Text("\(cleanDraft.unicodeScalars.count) / 500 characters").meminaText(.counter)
                    .foregroundStyle(T3LoginTheme.error)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(maxWidth: 652).frame(maxWidth: .infinity)
    }

    /// Above the field: how hard GPT thinks about the next reply, and how much of this month's budget is spent.
    private var composerTools: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            thinkLongerToggle
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let usage { budgetMeter(usage) }
        }
        .padding(.horizontal, 2)
    }

    private var thinkLongerToggle: some View {
        Button { thinkLonger.toggle() } label: {
            HStack(spacing: 6) {
                T3ChatIcon("brain", size: 15, scales: false)
                Text("Think longer").meminaText(.segment(selected: thinkLonger))
                .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(thinkLonger ? T3LoginTheme.primary : T3LoginTheme.muted)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .animation(reduceMotion ? nil : T3LoginTheme.transition, value: thinkLonger)
        .accessibilityLabel("Think longer")
        .accessibilityValue(thinkLonger ? String(memina: "On") : String(memina: "Off"))
        .accessibilityHint(Text(memina: .init("GPT takes more time over the next replies", table: "Assistant")))
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("chat-think-longer")
    }

    private func budgetMeter(_ usage: PersonalAgentUsage) -> some View {
        let used = Self.money(usage.usedUSD, cents: true), budget = Self.money(usage.budgetUSD)
        return HStack(spacing: 8) {
            Capsule().fill(T3LoginTheme.control)
                .frame(width: 64, height: 4)
                .overlay(alignment: .leading) {
                    Capsule().fill(usage.fraction >= 1 ? T3LoginTheme.error : T3LoginTheme.primary)
                        .frame(width: usage.fraction > 0 ? max(4, 64 * usage.fraction) : 0, height: 4)
                }
            Text(verbatim: "\(used) / \(budget)")
                .meminaText(.caption).monospacedDigit()
                .foregroundStyle(T3LoginTheme.muted)
        }
        .frame(minHeight: 44)
        .animation(reduceMotion ? nil : T3LoginTheme.transition, value: usage.fraction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Assistant budget this month")
        .accessibilityValue(String(memina: "\(used) of \(budget) spent"))
        .accessibilityIdentifier("chat-budget")
    }

    /// Dollars in the app language: cents for the spend, whole dollars for a round budget.
    static func money(_ value: Decimal, cents: Bool = false) -> String {
        let whole = value == Decimal(NSDecimalNumber(decimal: value).intValue)
        return value.formatted(.currency(code: "USD").precision(.fractionLength(cents || !whole ? 2 : 0))
            .locale(MeminaLanguage.shared.locale))
    }

    @ViewBuilder private func replyActions(_ exchange: MeminaChatModel.Exchange, _ response: PersonalAgentResponse) -> some View {
        Button {
            UIPasteboard.general.string = MeminaChatRichReply(text: response.message, resources: []).plainText
            copied = exchange.id
        } label: {
            HStack(spacing: 6) {
                T3ChatIcon(copied == exchange.id ? "checkmark" : "doc.on.doc", size: 15, scales: false)
                // The glyphs carry the change: no crossfade, and the longer label keeps
                // its room stays stable.
                ZStack(alignment: .leading) {
                    Text("Copy reply").hidden()
                    Text(copied == exchange.id ? "Copied" : "Copy reply")
                        .contentTransition(.identity)
                        .meminaGlyphDecode(trigger: copied == exchange.id, duration: 0.25)
                }.meminaText(.caption)
                    .transaction { $0.animation = nil }
            }
            .modifier(MeminaReplyToolLine())
        }
        .buttonStyle(T3HomeControlStyle()).foregroundStyle(T3LoginTheme.muted)
        .accessibilityIdentifier("chat-copy-\(exchange.id)")

    }

    @ViewBuilder private func answerTime(_ exchange: MeminaChatModel.Exchange) -> some View {
        if let seconds = exchange.answerSeconds {
            Text(Self.answerTime(seconds))
                .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                .modifier(MeminaReplyToolLine())
                .accessibilityIdentifier("chat-answer-time")
        }
    }

    static func answerTime(_ seconds: Int) -> String {
        let duration = Duration.seconds(seconds).formatted(
            .units(allowed: [.minutes, .seconds], width: .abbreviated).locale(MeminaLanguage.shared.locale))
        return String(memina: "Answered in \(duration)")
    }

    // Only edits in the composer drive the reaction. Draft restoration and voice use other paths.
    private var editedDraft: Binding<String> {
        Binding(get: { draft }, set: { text in
            guard text != draft else { return }
            draft = text
            guard !text.isEmpty, !reduceMotion, !voice.isActive else { typing = nil; return }
            let column = text.reversed().prefix(32).prefix { !$0.isNewline }.count
            typing = MiTypingMotion(previous: typing, column: column, now: ProcessInfo.processInfo.systemUptime)
        })
    }

    private func startDictation() {
        chat.refreshExpiration()
        guard !chat.isReadOnly else { return }
        sourceError = nil
        typing = nil
        dictationBase = draft
        Task { await voice.start() }
    }

    private func submitOrStop() {
        if isResponding {
            chat.stop()
            presentationExchangeID = nil
        } else {
            send(draft)
        }
    }

    private func updateDictationText(_ text: String) {
        guard let base = dictationBase else { return }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { draft = base; return }
        let separator = base.last?.isWhitespace == true ? "" : " "
        draft = base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? clean : base + separator + clean
    }

    private func retainPartialVoice() {
        if let text = voice.finalTranscript ?? voice.recoverableTranscript { updateDictationText(text) }
        dictationBase = nil
    }

    private func openResource(_ resource: MeminaChatResource) {
        switch resource.target {
        case .talk(let source): openSource(source)
        case .recording(let id, _):
            guard session.people.profileTalks.contains(where: { $0.id == id }) else {
                sourceError = String(memina: "This talk is no longer available"); return
            }
            writing = false; retainPartialVoice(); voice.cancel(); sourceError = nil
            sourceDestination = .init(talkID: id, lineID: nil)
        case .person(let person):
            guard session.people.visiblePeople.contains(where: { $0.id == person.id }) else {
                sourceError = String(memina: "This person is no longer available"); return
            }
            writing = false; retainPartialVoice(); voice.cancel(); sourceError = nil
            personDestination = person.id
        }
    }

    private func openSource(_ source: PersonalAgentResponse.Source) {
        guard let talk = session.people.profileTalks.first(where: { $0.id == source.talkID }),
            talk.transcript.contains(where: { $0.id == source.lineID && $0.text == source.quote }) else {
            sourceError = String(memina: "This excerpt is no longer available")
            return
        }
        writing = false; retainPartialVoice(); voice.cancel(); sourceError = nil
        sourceDestination = .init(talkID: source.talkID, lineID: source.lineID)
    }

    private func storageNotice(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(error).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let exchange = chat.exchanges.first(where: { $0.id == chat.focusedReviewID }), let review = exchange.dayReview {
                copyReview(review, exchangeID: exchange.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(T3LoginTheme.surface, in: .rect(cornerRadius: MeminaMobileCorners.container))
        .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.container).strokeBorder(T3LoginTheme.border) }
        .accessibilityElement(children: .contain).accessibilityIdentifier("chat-storage-notice")
    }

    private func copyReview(_ review: MeminaDayReview, exchangeID: UUID) -> some View {
        Button {
            UIPasteboard.general.string = review.copyText
            copied = exchangeID
        } label: {
            T3ChatLabel(copied == exchangeID ? String(memina: "Report copied") : String(memina: "Copy report to keep it"),
                             icon: copied == exchangeID ? "checkmark" : "doc.on.doc")
                .contentTransition(.identity)
                .meminaGlyphDecode(trigger: copied == exchangeID, duration: 0.25)
                .transaction { $0.animation = nil }
        }
        .buttonStyle(T3LoginButtonStyle(variant: .link, expands: false))
        .accessibilityIdentifier("chat-copy-day-review")
    }

    private func request(_ question: String) async throws -> PersonalAgentResponse {
        if let owner = chat.pendingConversationID, let conversation = chat.conversations.first(where: { $0.id == owner }) {
            if let personID = conversation.focusedPersonID {
                return try await session.askAgentAboutPerson(question, personID: personID, thinkLonger: thinkLonger)
            }
            if let talkID = conversation.focusedTalkID {
                return try await session.askAgentAboutTalk(question, talkID: talkID,
                    meetingID: conversation.focusedMeetingID, thinkLonger: thinkLonger)
            }
        }
        if isPreview {
            let previewDelay = 1_300
            try await Task.sleep(for: .milliseconds(previewDelay))
            let talks = session.people.profileTalks
            let talk = talks.max { $0.startedAt < $1.startedAt }
            return try MeminaChatSample.response(to: question, talk: talk, plans: session.people.activeProfilePlans,
                people: session.people.visiblePeople)
        }
        let chat = self.chat
        let id = chat.pendingID
        return try await session.askPersonalAgent(question, history: chat.history(before: id),
            thinkLonger: thinkLonger) { text in chat.showPartial(text, for: id) }
    }

    private func send(_ question: String) {
        guard !voice.isActive, !chat.isReadOnly, !isResponding else { return }
        let fromField = !reduceMotion && !cleanDraft.isEmpty && question.trimmingCharacters(in: .whitespacesAndNewlines) == cleanDraft
        let origin = messageFieldFrame
        followsLatest = true; newReplyID = nil
        if chat.send(question, preview: isPreview, request: request) {
            presentationExchangeID = chat.exchanges.last?.id
            keepsQuestionAtTop = true
            if fromField, origin.width > 0, let exchange = chat.exchanges.last {
                sendFlight = MeminaChatSendFlight(id: exchange.id, text: exchange.question, origin: origin)
            }
            dictationBase = nil
            voice.cancel()
            typing = nil
            draft = ""
            writing = false
        }
    }
}

/// One line in a reply's tool row; accessibility sizes may wrap.
private struct MeminaReplyToolLine: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            .frame(minHeight: 44)
    }
}
