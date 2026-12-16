import SwiftUI

enum MeminaRefreshOutcome: Equatable {
    case updated
    case skipped
    case unavailable(String)
}

/// Gesture state is independent of rendering and cannot start a second request.
struct MeminaRefreshState: Equatable {
    enum Phase: Equatable { case idle, pulling, armed, refreshing, complete, failed }
    private(set) var phase: Phase = .idle
    private(set) var distance: CGFloat = 0
    private(set) var message = ""
    static let threshold: CGFloat = 92
    var progress: CGFloat { min(1, distance / Self.threshold) }
    var isHolding: Bool { phase == .refreshing || phase == .complete || phase == .failed }

    mutating func pull(_ value: CGFloat) {
        guard !isHolding else { return }
        distance = max(0, value)
        phase = distance >= Self.threshold ? .armed : distance > 0 ? .pulling : .idle
    }
    mutating func release() -> Bool {
        guard phase == .armed else {
            if !isHolding { reset() }
            return false
        }
        phase = .refreshing
        return true
    }
    mutating func beginAccessibleRefresh() -> Bool {
        guard !isHolding else { return false }
        phase = .refreshing
        return true
    }
    mutating func finish(_ outcome: MeminaRefreshOutcome) {
        guard phase == .refreshing else { return }
        switch outcome {
        case .updated: phase = .complete
        case .skipped: reset()
        case .unavailable(let reason): phase = .failed; message = reason
        }
    }
    mutating func reset() { self = Self() }
}

extension AppSession {
    /// Recovers only work in the recording journal, never arbitrary opened Talks.
    @discardableResult
    func refreshSubmittedRecordings() async -> Bool {
        guard usesOwnLibrary, !developer.busy, let client = serverPairing.client else { return false }
        return await developer.capture.refreshSubmitted(using: client, serverURL: serverPairing.baseURLText,
            store: developer.store, automaticallyAnalyze: true)
    }

    /// No audio upload or regeneration of completed/failed work.
    func refreshForUser() async -> MeminaRefreshOutcome {
        guard !demoEnabled else { return .skipped }
        guard !usesOwnLibrary || (!developer.capture.isBusy && !developer.busy) else { return .unavailable(String(memina: "Recording is being processed\nTry again when it finishes")) }
        guard let client = serverPairing.client else { return .unavailable(String(memina: "Connect to the server to refresh\nSettings → Connections → Server connection")) }
        do {
            // An authenticated read also verifies reachability when there are no pending jobs.
            if usesOwnLibrary {
                await developer.refreshProfiles(using: client)
                guard developer.errorMessage == nil else { return .unavailable(String(memina: "Could not reach the server\nCheck the connection and try again")) }
            } else {
                let profiles = try await client.voiceProfiles()
                guard livePeople.importRegisteredVoices(profiles, serverIdentity: client.serverIdentity) else {
                    throw LocalAudioClientError.invalidResponse
                }
                if ownVoice.belongs(to: client) {
                    guard ownVoice.reconcileRegisteredProfiles(profiles, serverIdentity: client.serverIdentity) else {
                        throw LocalAudioClientError.invalidResponse
                    }
                    synchronizeOwnVoice()
                }
            }
            guard !Task.isCancelled else { return .unavailable(String(memina: "Refresh cancelled")) }
            // Only the own library keeps a recording journal.
            let refreshed = usesOwnLibrary ? await refreshSubmittedRecordings() : true
            return refreshed ? .updated : .unavailable(String(memina: "Could not update every recording\nPull again to retry"))
        } catch {
            return .unavailable(String(memina: "Could not reach the server\nCheck the connection and try again"))
        }
    }
}

/// Owned by the app shell, so navigating away from the recorder cannot stop recovery.
struct MeminaRecordingRecovery: ViewModifier {
    let session: AppSession
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await session.refreshSubmittedRecordings()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }
}

/// The scroll view keeps native scrolling and overscroll; only the refresh presentation is custom.
struct MeminaRefreshScroll<Content: View>: View {
    var scrollsBehindHeader = false
    @ViewBuilder var content: Content
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.bandIsVisible) private var isVisible
    @State private var state = MeminaRefreshState()
    @State private var request = 0
    private var settle: Animation? { reduceMotion ? nil : MeminaMotion.refreshEnd }
    private var reveal: Animation? { reduceMotion ? nil : MeminaMotion.refresh }

    var body: some View {
        VStack(spacing: 0) {
            if state.isHolding {
                indicator
                    .frame(height: state.phase == .failed ? nil : 52)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            ScrollView {
                content
            }
            .scrollClipDisabled(scrollsBehindHeader)
            .scrollBounceBehavior(.always)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -geometry.contentOffset.y - geometry.contentInsets.top)
            } action: { _, distance in
                guard isVisible else { return }
                state.pull(distance)
            }
            .onScrollPhaseChange { old, new in
                guard old == .interacting, new != .interacting, isVisible else { return }
                withAnimation(reveal) { if state.release() { request += 1 } }
            }
            .overlay(alignment: .top) {
                if !state.isHolding, state.distance > 0 {
                    indicator.frame(height: min(80, state.distance)).clipped().allowsHitTesting(false)
                }
            }
            .accessibilityAction(named: Text("Refresh")) {
                withAnimation(reveal) { if state.beginAccessibleRefresh() { request += 1 } }
            }
        }
        .modifier(MeminaRefreshViewportClip(enabled: !scrollsBehindHeader))
        .sensoryFeedback(.selection, trigger: state.phase == .armed) { _, new in new }
        .sensoryFeedback(.success, trigger: state.phase == .complete) { _, new in new }
        .task(id: request) {
            guard request > 0, state.phase == .refreshing else { return }
            let result = await session.refreshForUser()
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { state.finish(result) }
            guard case .updated = result else { return }
            // A short success acknowledgement follows completion, never simulates network work.
            do { try await Task.sleep(for: .milliseconds(480)) } catch { return }
            withAnimation(settle) { state.reset() }
        }
        .onChange(of: isVisible) { _, visible in
            if !visible { request = 0; state.reset() }
        }
        .onDisappear { state.reset() }
    }

    private var indicator: some View {
        MeminaRefreshIndicator(phase: state.phase, progress: state.progress, message: state.message) {
            withAnimation(settle) { state.reset() }
        }
    }
}

private struct MeminaRefreshViewportClip: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.clipped() }
        else { content }
    }
}

/// A compact, conventional spinner for pull-to-refresh and actual refresh work.
struct MeminaRefreshIndicator: View {
    let phase: MeminaRefreshState.Phase
    let progress: CGFloat
    var message = ""
    var dismiss: () -> Void = {}
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var began = Date()

    var body: some View {
        Group {
            if phase == .failed {
                VStack(spacing: 4) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(message).bandFont(.caption)
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("memina-refresh-error-message")
                    }
                    Button("Dismiss", action: dismiss)
                        .meminaText(.button).foregroundStyle(Palette.ink)
                        .frame(minWidth: 80, minHeight: 44)
                        .buttonStyle(PeoplePressStyle())
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(16)
                .meminaPanel()
                .padding(.horizontal, 20).padding(.vertical, 8)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 60,
                    paused: reduceMotion || phase != .refreshing || scenePhase != .active)) { timeline in
                    MeminaRefreshArtwork(phase: phase, progress: progress,
                        elapsed: timeline.date.timeIntervalSince(began), reducedMotion: reduceMotion)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.background)
        .accessibilityElement(children: phase == .failed ? .contain : .ignore)
        .accessibilityLabel(accessibilityStatus)
        .accessibilityIdentifier("memina-refresh-\(String(describing: phase))")
        .onChange(of: phase) { _, phase in
            if phase == .refreshing { began = Date() }
        }
    }

    private var accessibilityStatus: String {
        switch phase {
        case .idle, .pulling: String(memina: "Pull to refresh")
        case .armed: String(memina: "Release to refresh")
        case .refreshing: String(memina: "Updating")
        case .complete: String(memina: "Updated")
        case .failed: message
        }
    }
}

/// Rotation stops under Reduce Motion and outside an active refresh.
struct MeminaRefreshMotion: Equatable {
    let travel: Double

    init(phase: MeminaRefreshState.Phase, progress: CGFloat, elapsed: TimeInterval, reducedMotion: Bool) {
        let running = phase == .refreshing && !reducedMotion
        let cycle = running ? max(0, elapsed) / 0.9 : 0
        travel = cycle - floor(cycle)
    }
}

struct MeminaRefreshArtwork: View {
    let phase: MeminaRefreshState.Phase
    let progress: CGFloat
    let elapsed: TimeInterval
    var reducedMotion = false

    var body: some View {
        let motion = MeminaRefreshMotion(phase: phase, progress: progress, elapsed: elapsed, reducedMotion: reducedMotion)
        let pulling = phase == .pulling || phase == .armed
        let amount = pulling ? min(1, max(0, progress)) : 1
        let angle = reducedMotion ? 0 : phase == .refreshing ? motion.travel * 360 : Double(amount) * 270
        Group {
            if phase == .complete {
                MeminaPieceIcon("checkmark", size: 20, scales: false)
            } else {
                Circle()
                    .trim(from: 0, to: 0.75 * amount)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(angle - 90))
            }
        }
        .foregroundStyle(MeminaPieceTheme.muted)
        .frame(width: 22, height: 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Refresh spinner") {
    MeminaRefreshIndicator(phase: .refreshing, progress: 1)
        .frame(height: 52)
        .preferredColorScheme(.dark)
}
