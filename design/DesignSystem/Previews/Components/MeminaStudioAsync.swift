#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import Observation

/// A single notification host outside the scroll content. New notices replace old tickets.
@MainActor @Observable final class MeminaStudioNotices {
    enum Kind { case info, success, error, warning
        var color: Color {
            switch self { case .info: Color(hex: 0x809CE3); case .success: MeminaPieceTheme.success; case .error: MeminaPieceTheme.error; case .warning: MeminaPieceTheme.warning }
        }
        var icon: String {
            switch self { case .info: "info-circle"; case .success: "checkmark"; case .error: "exclamation-mark"; case .warning: "archive" }
        }
    }
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let kind: Kind
        let duration: Double
        let actionTitle: String?
        let action: (() -> Void)?
    }
    private(set) var notice: Notice?
    private(set) var countdown = MeminaToastCountdown()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var contacts = Set<String>()
    @ObservationIgnored private var sceneActive = true
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    isolated deinit { task?.cancel() }

    /// Tests pass their own clock and sleep so expiry needs no real waiting.
    init(now: @escaping () -> Date = { .now },
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.now = now
        self.sleep = sleep
    }
    /// The pending expiry, so tests can await it instead of sleeping.
    var expiry: Task<Void, Never>? { task }

    func present(_ title: String, detail: String, kind: Kind, duration: Double = 4, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        task?.cancel(); contacts.removeAll()
        notice = Notice(title: title, detail: detail, kind: kind, duration: duration, actionTitle: actionTitle, action: action)
        countdown.start(duration: duration, at: now())
        if sceneActive { arm() } else { countdown.pause(at: now()) }
        AccessibilityNotification.Announcement("\(title). \(detail)").post()
    }
    func dismiss() { task?.cancel(); task = nil; countdown.cancel(); contacts.removeAll(); notice = nil }
    func perform() { let action = notice?.action; dismiss(); action?() }
    func pause() { task?.cancel(); task = nil; countdown.pause(at: now()) }
    func resume() { guard sceneActive, contacts.isEmpty else { return }; countdown.resume(at: now()); arm() }
    func contact(_ source: String, noticeID: UUID, down: Bool) {
        guard notice?.id == noticeID else { return }
        if down { contacts.insert(source); pause() }
        else { contacts.remove(source); resume() }
    }
    func setSceneActive(_ value: Bool) {
        sceneActive = value
        if value { resume() } else { pause() }
    }
    private func arm() {
        guard let ticket = countdown.ticket else { return }
        task?.cancel()
        let sleep = sleep, delay = max(0.01, ticket.deadline.timeIntervalSince(now()))
        task = Task { [weak self] in
            do { try await sleep(.seconds(delay)) } catch { return }
            guard let self, !Task.isCancelled, self.countdown.canExpire(ticket, at: self.now()) else { return }
            self.dismiss()
        }
    }
}

struct MeminaStudioNoticeHost: View {
    let model: MeminaStudioNotices
    @State private var offset: CGFloat = 0
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    var body: some View {
        Group {
            if let notice = model.notice {
                HStack(alignment: .center, spacing: 12) {
                    MeminaPieceIcon(notice.kind.icon, size: 21).foregroundStyle(notice.kind.color)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(notice.title).font(MeminaPieceFont.headline).accessibilityIdentifier("studio-toast-title")
                        Text(notice.detail).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                    }.fixedSize(horizontal: false, vertical: true)
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { event in
                            model.contact("body", noticeID: notice.id, down: true); offset = max(0, event.translation.height)
                        }.onEnded { event in
                            if event.translation.height > 45 || event.predictedEndTranslation.height > 100 { model.dismiss() }
                            else { withAnimation(reduced ? nil : .spring(duration: 0.25, bounce: 0)) { offset = 0 }; model.contact("body", noticeID: notice.id, down: false) }
                        })
                    Spacer(minLength: 0)
                    if let title = notice.actionTitle {
                        MeminaStudioAction(title: title, id: "studio-toast-action", role: .secondary, compact: true, inline: true, contact: { model.contact("action", noticeID: notice.id, down: $0) }) { model.perform() }.fixedSize(horizontal: true, vertical: false)
                    }
                    MeminaStudioIconButton("Dismiss notification", icon: "xmark", id: "studio-toast-close", contact: { model.contact("close", noticeID: notice.id, down: $0) }) { model.dismiss() }
                }.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, reduced ? 14 : 26)
                    .foregroundStyle(MeminaPieceTheme.text)
                    .background(Color(hex: 0x282828), in: .rect(cornerRadius: 20))
                    .overlay(alignment: .bottom) {
                        if !reduced {
                            GeometryReader { geometry in
                                TimelineView(.periodic(from: .now, by: 0.1)) { context in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(notice.kind.color.opacity(0.18))
                                        Capsule().fill(notice.kind.color)
                                            .frame(width: geometry.size.width * min(1, max(0, model.countdown.remaining(at: context.date) / max(0.1, notice.duration))))
                                    }.frame(height: 6)
                                }
                            }.frame(height: 6).padding(.horizontal, 18).padding(.bottom, 10).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .offset(y: reduced ? 0 : offset).padding(.horizontal, 16).padding(.bottom, 8)
                    .id(notice.id).accessibilityElement(children: .contain)
                    .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .onAppear { offset = 0 }
                    .onDisappear { offset = 0 }
            }
        }.animation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.25, bounce: 0.08), value: model.notice?.id)
            .onChange(of: scene, initial: true) { _, phase in model.setSceneActive(phase == .active) }
    }
}

struct MeminaStudioToasts: View {
    @Environment(MeminaStudioNotices.self) private var notices
    @State private var archived = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MeminaStudioCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(archived ? "Thought archived" : "A thought to keep").font(MeminaPieceFont.title3).accessibilityIdentifier("studio-toast-item")
                    Text("Keep the next decision small").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
                }
            }
            MeminaStudioAction(title: "Show success", icon: "checkmark", id: "studio-toast-success", role: .success) {
                notices.present("Saved", detail: "Your thought is ready for later", kind: .success)
            }
            MeminaStudioAction(title: "Show error", icon: "exclamation-mark", id: "studio-toast-error", role: .destructive) {
                notices.present("Couldn't save", detail: "Your text is still here", kind: .error, duration: 6, actionTitle: "Retry") {
                    notices.present("Saved", detail: "Your thought is ready for later", kind: .success)
                }
            }
            MeminaStudioAction(title: "Archive thought", icon: "archive", id: "studio-toast-archive", role: .secondary) {
                archived = true
                notices.present("Archived", detail: "A thought to keep", kind: .warning, duration: 8, actionTitle: "Undo") {
                    archived = false
                    notices.present("Restored", detail: "The thought is back in your list", kind: .success)
                }
            }.disabled(archived)
            MeminaStudioAction(title: "Show information", icon: "info-circle", id: "studio-toast-info", role: .secondary) {
                notices.present("You're up to date", detail: "All changes have been checked", kind: .info)
            }
            Text("Touch to pause the timer. Swipe down to dismiss.").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MeminaStudioLoading: View {
    @State private var scenario = 0
    @State private var loadedCount = 0
    @State private var operation = MeminaControlSaveOperation<Int, String>()
    @State private var started = false
    @State private var cancelled = false
    @State private var failedOnce = false
    @State private var detail: MeminaStudioConversation?
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaStudioSegments(values: ["Content", "Empty", "Error"], selection: Binding(get: { scenario }, set: { value in scenario = value; reset() }), id: "studio-load-case")
            if loadedCount > 0 {
                ForEach(MeminaStudioConversation.examples.prefix(loadedCount)) { item in
                    MeminaStudioConversationRow(item: item, id: "studio-load-row-\(item.id)") { detail = item }
                }
            }
            if operation.phase.isRunning && loadedCount == 0 {
                VStack(spacing: 12) {
                    ForEach(0..<3) { _ in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 10).fill(MeminaPieceTheme.control).frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 9) {
                                RoundedRectangle(cornerRadius: 3).fill(MeminaPieceTheme.control).frame(width: 155, height: 12)
                                RoundedRectangle(cornerRadius: 3).fill(MeminaPieceTheme.raised).frame(width: 110, height: 9)
                            }
                            Spacer(minLength: 0)
                        }.padding(16).background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 16))
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel("Loading conversations").accessibilityIdentifier("studio-load-skeleton")
            } else if let error = operation.phase.error {
                MeminaStudioResult(title: "Couldn't load conversations", detail: error, icon: "exclamation-mark", color: MeminaPieceTheme.error, id: "studio-load-error")
            } else if started && loadedCount == 0 && !cancelled && !operation.phase.isRunning {
                MeminaStudioResult(title: "Nothing here yet", detail: "Start a conversation and keep its first thought", icon: "message-circle", color: MeminaPieceTheme.muted, id: "studio-load-empty")
                MeminaStudioAction(title: "Create a thought", icon: "plus", id: "studio-load-create") { scenario = 0; reset(); start() }
            } else if loadedCount == 0 && !operation.phase.isRunning {
                MeminaStudioResult(title: cancelled ? "Loading cancelled" : "Conversations", detail: cancelled ? "You can start again when ready" : "Load a few at a time and keep your place", icon: "inbox", color: MeminaPieceTheme.muted, id: "studio-load-idle")
            }
            MeminaStudioAction(title: loadedCount > 0 ? "Load more" : "Load conversations", icon: "refresh", id: "studio-load-start", role: loadedCount > 0 ? .secondary : .primary,
                               phase: operation.phase.isRunning ? .running : operation.phase.error != nil ? operation.phase : .idle, loadingTitle: "Loading") { start() }
                .disabled(loadedCount == MeminaStudioConversation.examples.count)
            if operation.phase.isRunning {
                MeminaStudioAction(title: "Cancel loading", id: "studio-load-cancel", role: .secondary, compact: true, inline: true) {
                    operation.invalidate(); cancelled = true
                }
            }
            if loadedCount > 0 {
                Text("\(loadedCount) of \(MeminaStudioConversation.examples.count)").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("studio-load-count")
            }
        }.sheet(item: $detail) { item in MeminaStudioDetail(item: item) { detail = nil } }
            .onDisappear { operation.invalidate() }
    }
    private func reset() {
        operation.invalidate(); loadedCount = 0; started = false; cancelled = false; failedOnce = false
    }
    private func start() {
        let selected = scenario
        let shouldFail = selected == 2 && !failedOnce
        if shouldFail { failedOnce = true }
        started = true; cancelled = false
        operation.save(value: loadedCount, resourceID: "load", operation: { _, count in
            try await Task.sleep(for: MeminaLaunchOptions.current.contains(.studySlowOperations) ? .seconds(2) : .milliseconds(750))
            if shouldFail { throw MeminaStudioError.interrupted }
            return selected == 1 ? 0 : min(MeminaStudioConversation.examples.count, count + 3)
        }, onSaved: { value in loadedCount = value })
    }
}

nonisolated enum MeminaStudioError: LocalizedError {
    case interrupted
    var errorDescription: String? { "The connection was interrupted. Try again to continue." }
}

struct MeminaStudioComposer: View {
    struct Message: Identifiable { let id = UUID(); let text: String }
    @State private var draft = ""
    @State private var messages: [Message] = []
    @State private var recording = false
    @State private var paused = false
    @State private var failNext = false
    @State private var operation = MeminaControlSaveOperation<String, UUID>()
    @State private var key = UUID()
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @FocusState private var focused: Bool
    private var sendable: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !recording && !operation.phase.isRunning }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if messages.isEmpty {
                Text("What would you like to keep from today?").font(MeminaPieceFont.headline).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(messages) { message in
                    Text(message.text).font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true)
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(accent.fill.opacity(0.22), in: .rect(cornerRadius: 18))
                        .accessibilityIdentifier("studio-composer-message")
                }
                MeminaStudioResult(title: "Message saved", detail: "Ready for the next conversation", id: "studio-composer-sent")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    MeminaAgentLuminousOrb(size: 30, level: recording && !paused ? 0.55 : 0,
                        waveform: recording ? [0.2, 0.4, 0.7, 0.35, 0.85, 0.5, 0.3, 0.65] : [])
                    Text(operation.phase.isRunning ? "Sending your message" : recording ? (paused ? "Paused" : "Listening") : "Ready to listen")
                        .font(MeminaPieceFont.subheadline).foregroundStyle(recording ? (paused ? MeminaPieceTheme.warning : accent.tint) : MeminaPieceTheme.muted)
                        .contentTransition(.opacity).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.frame(minHeight: 44).padding(.horizontal, 16).padding(.top, 8)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(recording ? (paused ? "Paused" : "Listening") : "Ready to listen")
                    .accessibilityIdentifier(recording ? "studio-composer-voice" : "agent-voice-indicator")
                if recording {
                    HStack(spacing: 4) {
                        MeminaStudioAction(title: paused ? "Resume" : "Pause", icon: paused ? "microphone" : "player-pause", id: "studio-composer-pause", role: paused ? .pending : .secondary, compact: true, inline: true) { paused.toggle() }
                        MeminaStudioAction(title: "Finish", icon: "checkmark", id: "studio-composer-finish", compact: true, inline: true) { finishVoice() }
                        MeminaStudioIconButton("Cancel voice input", icon: "xmark", id: "studio-composer-cancel-voice") { recording = false; paused = false }
                    }.padding(.horizontal, 8).transition(reduced ? .opacity : .opacity.combined(with: .offset(y: -6)))
                }
                TextField("Message", text: $draft, prompt: Text("Write a message").foregroundStyle(MeminaPieceTheme.muted), axis: .vertical)
                    .font(MeminaPieceFont.body).lineLimit(1...6).focused($focused).tint(accent.tint)
                    .disabled(recording || operation.phase.isRunning).accessibilityIdentifier("studio-composer-input")
                    .padding(.horizontal, 16).padding(.vertical, 8)
                HStack(spacing: 8) {
                    MeminaStudioIconButton(recording ? "Stop voice input" : "Start voice input", icon: "microphone", id: "studio-composer-mic", selected: recording) {
                        focused = false
                        if recording { finishVoice() } else { operation.invalidate(); recording = true; paused = false }
                    }.disabled(operation.phase.isRunning)
                    Spacer(minLength: 0)
                    Text("\(draft.count)/500").font(MeminaPieceFont.caption).monospacedDigit().foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("studio-composer-count")
                    MeminaStudioAction(title: operation.phase.error != nil ? "Retry" : "Send", icon: "arrow-up", id: "studio-composer-send", compact: true, inline: true,
                        phase: operation.phase.isRunning ? .running : operation.phase.error != nil ? operation.phase : .idle, loadingTitle: "Sending") { send() }
                        .fixedSize(horizontal: true, vertical: false).disabled(!sendable)
                }.padding(8)
            }.background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(operation.phase.error != nil ? MeminaPieceTheme.error : focused || recording ? accent.tint : .clear, lineWidth: 1.5) }
            if let error = operation.phase.error {
                MeminaStudioResult(title: "Message not sent", detail: "Your draft is still here. \(error)", icon: "exclamation-mark", color: MeminaPieceTheme.error, id: "studio-composer-error")
            }
            if operation.phase.isRunning {
                MeminaStudioAction(title: "Cancel sending", id: "studio-composer-cancel-send", role: .secondary, compact: true, inline: true) { operation.invalidate() }
            }
            MeminaStudioToggle(title: "Interrupt next send", detail: "Try the recovery and keep your draft", value: $failNext, id: "studio-composer-fail", kind: .check, enabled: !operation.phase.isRunning)
        }.animation(reduced ? nil : .easeOut(duration: 0.2), value: recording)
            .onChange(of: draft) { _, next in
                if next.count > 500 { draft = String(next.prefix(500)) }
                if !operation.phase.isRunning { operation.invalidate() }
            }.onChange(of: scene) { _, phase in if phase != .active { paused = recording; focused = false } }
            .onDisappear { operation.invalidate(); recording = false }
    }
    private func finishVoice() {
        recording = false; paused = false
        let sample = "Keep the next decision small"
        draft = String((draft.isEmpty ? sample : draft + "\n" + sample).prefix(500))
    }
    private func send() {
        guard sendable else { return }
        focused = false
        let snapshot = draft
        let shouldFail = failNext
        failNext = false
        operation.save(value: snapshot, resourceID: key, operation: { key, text in
            if shouldFail { try await Task.sleep(for: MeminaStudioStorage.delay); throw MeminaStudioError.interrupted }
            return try await MeminaStudioStorage.write(text, key: key)
        }, onSaved: { text in messages.append(Message(text: text)); draft = "" })
    }
}

struct MeminaStudioNavigation: View {
    enum Place: Int, CaseIterable { case home, talks, saved
        var title: String { switch self { case .home: "Home"; case .talks: "Talks"; case .saved: "Saved" } }
        var icon: String { switch self { case .home: "home"; case .talks: "message-circle"; case .saved: "bookmarks" } }
    }
    @State private var place = 0
    @State private var bookmarks = Set<String>()
    @State private var detail: MeminaStudioConversation?
    @State private var homeNote = ""
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Namespace private var current
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                Text(Place(rawValue: place)?.title ?? "Home").font(MeminaPieceFont.title3).accessibilityIdentifier("studio-nav-title")
                if place == 0 {
                    Text("Keep one thought close").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
                    MeminaStudioInput(title: "Today's thought", text: $homeNote, id: "studio-nav-note", prompt: "A thought for later", limit: 80, multiline: true)
                } else if place == 1 {
                    ForEach(MeminaStudioConversation.examples.prefix(3)) { item in
                        HStack(spacing: 8) {
                            MeminaStudioConversationRow(item: item, id: "studio-nav-row-\(item.id)") { detail = item }
                            MeminaStudioIconButton(bookmarks.contains(item.id) ? "Remove bookmark" : "Bookmark", icon: bookmarks.contains(item.id) ? "bookmark.fill" : "bookmark", id: "studio-nav-save-\(item.id)", selected: bookmarks.contains(item.id)) {
                                if bookmarks.contains(item.id) { bookmarks.remove(item.id) } else { bookmarks.insert(item.id) }
                            }
                        }
                    }
                } else {
                    let saved = MeminaStudioConversation.examples.filter { bookmarks.contains($0.id) }
                    if saved.isEmpty {
                        MeminaStudioResult(title: "No bookmarks yet", detail: "Keep a conversation from Talks and find it here", icon: "bookmark", color: MeminaPieceTheme.muted, id: "studio-nav-empty")
                    } else {
                        ForEach(saved) { item in MeminaStudioConversationRow(item: item, id: "studio-nav-saved-\(item.id)") { detail = item } }
                    }
                }
            }.frame(maxWidth: .infinity, minHeight: 240, alignment: .topLeading)
                .id(place).transition(.opacity).animation(.easeOut(duration: reduced ? 0.15 : 0.18), value: place)
            HStack(spacing: 4) {
                ForEach(Place.allCases, id: \.rawValue) { item in
                    Button { MeminaStudioKeyboard.dismiss(); place = item.rawValue } label: {
                        VStack(spacing: 7) {
                            ZStack(alignment: .topTrailing) {
                                MeminaPieceIcon(item.icon, size: 22)
                                if item == .saved && !bookmarks.isEmpty {
                                    Text("\(bookmarks.count)").font(MeminaPieceFont.caption2).foregroundStyle(MeminaPieceTheme.ink)
                                        .padding(3).background(MeminaPieceTheme.success, in: .capsule).offset(x: 14, y: -8)
                                }
                            }
                            Text(item.title).font(MeminaPieceFont.caption)
                        }.frame(maxWidth: .infinity, minHeight: 68)
                            .foregroundStyle(place == item.rawValue ? accent.ink : MeminaPieceTheme.muted)
                            .background {
                                if place == item.rawValue { RoundedRectangle(cornerRadius: 16).fill(accent.fill).matchedGeometryEffect(id: "destination", in: current) }
                            }
                    }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityIdentifier("studio-nav-tab-\(item.rawValue)")
                        .accessibilityAddTraits(place == item.rawValue ? .isSelected : [])
                        .accessibilityValue(item == .saved ? "\(bookmarks.count) bookmarks" : "")
                }
            }.padding(6).background(MeminaPieceTheme.raised, in: .rect(cornerRadius: 22))
                .animation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.25, bounce: 0.05), value: place)
        }.sheet(item: $detail) { item in MeminaStudioDetail(item: item) { detail = nil } }
    }
}
#endif
