#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import Observation

/// Authored alignment for the existing isolated tone file. It is never ASR evidence.
@MainActor enum MeminaStudioTranscript {
    static var data: MeminaConversationAudio {
        let source = MeminaStudioAudio.data
        return .init(recordingID: source.recordingID, revision: source.revision, title: "First drawing review",
            audioURL: source.audioURL, duration: source.duration, peaks: source.peaks,
            speakers: [.init(id: "mira", name: "Mira", colorHex: MeminaReferenceColors.blue), .init(id: "anton", name: "Anton", colorHex: MeminaReferenceColors.coral)],
            segments: [
                .init(id: "first", speakerID: "mira", start: 0, end: 4, text: "Let's keep the first version simple. Start with one drawing.", words: []),
                .init(id: "second", speakerID: "anton", start: 4, end: 8, text: "I'll send the revised sketch to Mira tomorrow before ten.", words: []),
                .init(id: "third", speakerID: "mira", start: 8, end: 12, text: "Let's review it at eleven with Leah and agree on the next step.", words: [])
            ])
    }
    static func clock(_ value: Double) -> String { String(format: "%02d:%02d", max(0, Int(value)) / 60, max(0, Int(value)) % 60) }
}

struct MeminaStudioTimeline: View {
    @State private var transport = MeminaConversationTransport(data: MeminaStudioTranscript.data)
    @State private var selected = "first"
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.scenePhase) private var scene
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MeminaStudioCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(transport.data.title).font(MeminaPieceFont.headline)
                    HStack {
                        MeminaStudioAction(title: transport.phase == .playing ? "Pause" : transport.phase == .ended ? "Play again" : "Play",
                            icon: transport.phase == .playing ? "player-pause" : "player-play", id: "timeline-play", role: transport.phase == .playing ? .pending : .primary, compact: true, inline: true) {
                            if transport.phase == .playing { transport.pause() } else { transport.play() }
                        }
                        Text("\(MeminaStudioTranscript.clock(transport.time)) / 00:12").font(MeminaPieceFont.footnote).monospacedDigit()
                            .foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("timeline-time").accessibilityValue(String(Int(transport.time)))
                    }
                    MeminaStudioScrubber(value: Binding(get: { transport.time }, set: { transport.seek($0) }), total: transport.data.duration, id: "timeline-seek")
                }
            }
            Text("Tap a fragment to move to that moment").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
            ForEach(transport.data.segments) { segment in
                let active = selected == segment.id
                Button { selected = segment.id; transport.seek(segment.start) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(transport.data.speaker(segment.speakerID)?.name ?? "Speaker").font(MeminaPieceFont.headline)
                                .foregroundStyle(active ? accent.tint : MeminaPieceTheme.text)
                            Spacer(minLength: 0)
                            Text(MeminaStudioTranscript.clock(segment.start)).font(MeminaPieceFont.caption).monospacedDigit().foregroundStyle(MeminaPieceTheme.muted)
                        }
                        Text(segment.text).font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.text).fixedSize(horizontal: false, vertical: true)
                    }.padding(14).frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                        .background(active ? MeminaPieceTheme.raised : MeminaPieceTheme.surface, in: .rect(cornerRadius: 14))
                }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityIdentifier("timeline-segment-\(segment.id)")
                    .accessibilityAddTraits(active ? .isSelected : []).accessibilityValue(active ? "Current fragment" : "Jump to \(MeminaStudioTranscript.clock(segment.start))")
            }
            if let error = transport.error { MeminaStudioResult(title: "Recording unavailable", detail: error, icon: "exclamation-mark", color: MeminaPieceTheme.error, id: "timeline-error") }
        }.onChange(of: transport.time) { _, time in if let segment = transport.data.segment(at: time) { selected = segment.id } }
            .onChange(of: scene) { _, next in if next != .active { transport.pause() } }
            .onDisappear { transport.stop() }
    }
}

@Observable @MainActor final class MeminaStudioPreparation {
    enum Phase: Equatable {
        case idle, waiting, preparing, ready, failed(String), cancelled
        var busy: Bool { self == .waiting || self == .preparing }
        var title: String {
            switch self {
            case .idle: "Conversation ready"
            case .waiting: "Waiting to prepare"
            case .preparing: "Preparing your results"
            case .ready: "Results ready"
            case .failed: "Couldn't prepare results"
            case .cancelled: "Preparation cancelled"
            }
        }
        var detail: String {
            switch self {
            case .idle: "Keep the source and choose when to continue"
            case .waiting: "Your conversation stays available"
            case .preparing: "Opening the conversation's saved suggestions"
            case .ready: "Review the suggestions before confirming them"
            case .failed(let message): message
            case .cancelled: "Start again when you're ready"
            }
        }
    }
    enum Scenario: Int, CaseIterable { case normal, interrupted, offline }
    private(set) var phase: Phase = .idle
    private(set) var results: [MeminaStudioOutcome] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    isolated deinit { task?.cancel() }
    /// Tests pass their own sleep so the waiting step needs no real time.
    init(sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }
    /// Returns the preparation, so tests can await it instead of sleeping.
    @discardableResult
    func start(_ scenario: Scenario = .normal) -> Task<Void, Never> {
        task?.cancel(); let ticket = UUID(); generation = ticket; phase = .waiting
        let snapshot = MeminaStudioOutcome.examples()
        let sleep = sleep
        let preparation = Task { [weak self] in
            guard let self else { return }
            do {
                try await sleep(.milliseconds(350))
                guard generation == ticket, !Task.isCancelled else { return }
                if scenario == .offline { throw MeminaPreparationError.offline }
                phase = .preparing
                let encoded = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
                let payload = try await MeminaStudioStorage.write(encoded, key: ticket)
                guard generation == ticket, !Task.isCancelled else { return }
                if scenario == .interrupted { throw MeminaPreparationError.interrupted }
                let decoded = try JSONDecoder().decode([MeminaStudioOutcome].self, from: Data(payload.utf8))
                results = decoded; phase = .ready; task = nil
            } catch {
                guard generation == ticket, !Task.isCancelled else { return }
                phase = .failed(error.localizedDescription); task = nil
            }
        }
        task = preparation
        return preparation
    }
    func cancel() {
        generation = UUID(); task?.cancel(); task = nil
        if phase.busy { phase = .cancelled }
    }
}

private enum MeminaPreparationError: LocalizedError {
    case offline, interrupted
    var errorDescription: String? {
        switch self {
        case .offline: "Connection unavailable. Your conversation stays here."
        case .interrupted: "The operation was interrupted. Try again without losing the source."
        }
    }
}

struct MeminaStudioPreparationPanel: View {
    let model: MeminaStudioPreparation
    var scenario: MeminaStudioPreparation.Scenario = .normal
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    private var signal: Color {
        switch model.phase {
        case .ready: MeminaPieceTheme.success
        case .failed: MeminaPieceTheme.error
        case .waiting, .preparing: MeminaPieceTheme.warning
        default: MeminaPieceTheme.muted
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MeminaStudioCard {
                HStack(alignment: .top, spacing: 12) {
                    if model.phase.busy {
                        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduced || scene != .active)) { context in
                            Circle().trim(from: 0.08, to: 0.8).stroke(signal, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .frame(width: 20, height: 20).rotationEffect(.degrees(reduced ? 0 : context.date.timeIntervalSinceReferenceDate * 240))
                        }.accessibilityHidden(true)
                    } else {
                        MeminaPieceIcon(model.phase == .ready ? "checkmark" : "info-circle", size: 20).foregroundStyle(signal)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.phase.title).font(MeminaPieceFont.headline).foregroundStyle(signal).accessibilityIdentifier("processing-title")
                        Text(model.phase.detail).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("processing-detail")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.phase != .ready {
                MeminaStudioAction(title: retrying ? "Try again" : "Prepare results", icon: "refresh", id: "processing-start",
                    phase: model.phase.busy ? .running : .idle, loadingTitle: "Preparing") { model.start(scenario) }
                if model.phase.busy {
                    MeminaStudioAction(title: "Cancel", id: "processing-cancel", role: .secondary, compact: true, inline: true) { model.cancel() }
                }
            }
        }.animation(reduced ? nil : .easeOut(duration: 0.18), value: model.phase)
            .onChange(of: scene) { _, value in if value != .active { model.cancel() } }
    }
    private var retrying: Bool { if case .failed = model.phase { return true }; return model.phase == .cancelled }
}

struct MeminaStudioProcessing: View {
    @State private var model = MeminaStudioPreparation()
    @State private var scenario = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MeminaStudioSegments(values: ["Normal", "Interrupted", "Offline"], selection: $scenario, id: "processing-scenario")
            MeminaStudioCard {
                HStack(spacing: 12) {
                    MeminaPieceIcon("wave-sine", size: 24)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("First drawing review").font(MeminaPieceFont.headline)
                        Text("Mira and Anton, 12 seconds").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                    }
                }.accessibilityIdentifier("processing-source")
            }
            MeminaStudioPreparationPanel(model: model, scenario: MeminaStudioPreparation.Scenario(rawValue: scenario) ?? .normal)
            if model.phase == .ready {
                ForEach(model.results) { outcome in
                    HStack(spacing: 10) {
                        MeminaPieceIcon(outcome.kind.icon, size: 20)
                        Text(outcome.title).font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true)
                    }.padding(.vertical, 8).accessibilityIdentifier("processing-result-\(outcome.id)")
                }
                MeminaStudioAction(title: "Prepare again", id: "processing-again", role: .secondary, compact: true, inline: true) { model.start(MeminaStudioPreparation.Scenario(rawValue: scenario) ?? .normal) }
            }
        }.onChange(of: scenario) { _, _ in model.cancel() }.onDisappear { model.cancel() }
    }
}

struct MeminaStudioJourney: View {
    enum Stage: Int { case source, capture, prepare, review, summary }
    @Environment(MeminaLibraryScroll.self) private var libraryScroll: MeminaLibraryScroll?
    @State private var stage = Stage.source
    @State private var paused = false
    @State private var preparation = MeminaStudioPreparation()
    @State private var outcomes: [MeminaStudioOutcome] = []
    @State private var included: Set<String> = ["task", "note", "meeting"]
    @State private var day = MeminaStudioDay()
    @State private var save = MeminaControlSaveOperation<[MeminaStudioOutcome], UUID>()
    @State private var transaction = UUID()
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ForEach(["Conversation", "Review", "Today"].indices, id: \.self) { index in
                    let current = stage.rawValue < Stage.review.rawValue ? 0 : stage == .review ? 1 : 2
                    Text(["Conversation", "Review", "Today"][index]).font(MeminaPieceFont.caption)
                        .foregroundStyle(index == current ? accent.tint : MeminaPieceTheme.muted)
                    if index < 2 { MeminaPieceIcon("chevron-right", size: 12).foregroundStyle(MeminaPieceTheme.muted) }
                }
            }.accessibilityIdentifier("journey-progress")
            switch stage {
            case .source:
                MeminaStudioCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Start with a conversation").font(MeminaPieceFont.headline)
                        Text("A first drawing, a revised sketch and a time to review it together.")
                            .font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                MeminaStudioAction(title: "Start conversation", icon: "microphone", id: "journey-start") { paused = false; stage = .capture }
            case .capture:
                MeminaStudioCard {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            MeminaAgentLuminousOrb(size: 34, level: paused ? 0 : 0.55, waveform: [0.1, 0.5, 0.7, 0.3, 0.8, 0.2])
                            Text(paused ? "Paused" : "Conversation in progress").font(MeminaPieceFont.headline).foregroundStyle(paused ? MeminaPieceTheme.warning : accent.tint)
                                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("journey-capture-state")
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 4) {
                            MeminaStudioAction(title: paused ? "Resume" : "Pause", icon: "player-pause", id: "journey-pause", role: paused ? .pending : .secondary, compact: true, inline: true) { paused.toggle() }
                            MeminaStudioAction(title: "Finish", icon: "checkmark", id: "journey-finish", compact: true, inline: true) { stage = .prepare; preparation.start() }
                            MeminaStudioIconButton("Cancel conversation", icon: "xmark", id: "journey-cancel-capture") { stage = .source; paused = false }
                        }
                    }
                }
            case .prepare:
                Text("First drawing review").font(MeminaPieceFont.headline)
                MeminaStudioPreparationPanel(model: preparation)
                MeminaStudioAction(title: "Back to conversation", icon: "arrow-left", id: "journey-back-source", role: .secondary, compact: true, inline: true) { preparation.cancel(); stage = .source }
            case .review:
                Text("Choose what to keep").font(MeminaPieceFont.headline)
                Text("Review the details before confirming. Tasks remain planned until you mark them done.")
                    .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
                ForEach($outcomes) { $outcome in
                    MeminaStudioOutcomeCard(outcome: $outcome, id: "journey-\(outcome.id)", inclusion: Binding(
                        get: { included.contains(outcome.id) }, set: { value in if value { included.insert(outcome.id) } else { included.remove(outcome.id) } }))
                        .disabled(save.phase.isRunning)
                }
                if let error = save.phase.error { MeminaStudioResult(title: "Couldn't save", detail: error, icon: "exclamation-mark", color: MeminaPieceTheme.error, id: "journey-save-error") }
                MeminaStudioAction(title: "Confirm \(included.count) \(included.count == 1 ? "item" : "items")", icon: "checkmark", id: "journey-confirm", phase: save.phase) { confirm() }
                    .disabled(included.isEmpty || outcomes.filter { included.contains($0.id) }.contains { $0.validationError != nil })
            case .summary:
                summary
            }
        }.animation(reduced ? nil : .easeOut(duration: 0.2), value: stage)
            .onChange(of: stage) { _, _ in libraryScroll?.showTop() }
            .onChange(of: preparation.phase) { _, value in
                if value == .ready && stage == .prepare { outcomes = preparation.results; included = Set(outcomes.map(\.id)); stage = .review }
            }.onChange(of: scene) { _, next in if next != .active { if stage == .capture { paused = true }; preparation.cancel(); save.invalidate() } }
            .onDisappear { preparation.cancel(); save.invalidate() }
    }
    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Today").font(MeminaPieceFont.title3).accessibilityIdentifier("journey-summary")
            Text("Discussed").font(MeminaPieceFont.headline)
            Text("A simpler first drawing, an updated sketch and the next review.").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
            MeminaStudioResult(title: "\(day.items.count) \(day.items.count == 1 ? "item" : "items") saved", detail: "\(day.plannedTasks) planned \(day.plannedTasks == 1 ? "task" : "tasks"), \(day.completedTasks) completed", id: "journey-saved-count")
            ForEach(day.items) { item in
                MeminaStudioOutcomeCard(outcome: .constant(item), id: "journey-saved-\(item.id)", editable: false)
            }
            MeminaStudioAction(title: "Review the source", icon: "wave-sine", id: "journey-review-source", role: .secondary, compact: true, inline: true) { sourcePresented = true }
            MeminaStudioAction(title: "Start another conversation", icon: "plus", id: "journey-restart", role: .secondary) {
                preparation.cancel(); save.invalidate(); transaction = UUID(); outcomes = []; included = []; day = .init(); paused = false; stage = .source
            }
        }.sheet(isPresented: $sourcePresented) {
            VStack(spacing: 0) {
                MeminaStudioSheetHeader("Conversation source") { sourcePresented = false }
                ScrollView { MeminaStudioTimeline().padding(20) }
            }.background(MeminaPieceTheme.background).presentationBackground(MeminaPieceTheme.background)
                .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(24).preferredColorScheme(.dark)
        }
    }
    @State private var sourcePresented = false
    private func confirm() {
        let snapshot = outcomes.filter { included.contains($0.id) }
        guard !snapshot.isEmpty, snapshot.allSatisfy({ $0.validationError == nil }), !save.phase.isRunning else { return }
        save.save(value: snapshot, resourceID: transaction, operation: { key, values in
            let encoded = String(decoding: try JSONEncoder().encode(values), as: UTF8.self)
            let read = try await MeminaStudioStorage.write(encoded, key: key)
            return try JSONDecoder().decode([MeminaStudioOutcome].self, from: Data(read.utf8))
        }, onSaved: { saved in
            var accepted = MeminaStudioDay()
            guard accepted.confirm(saved, selected: Set(saved.map(\.id))) else { return }
            day = accepted; stage = .summary
        })
    }
}
#endif
