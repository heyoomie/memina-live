import SwiftUI

/// Dictation and thinking loop only while the assistant is visible.
struct MeminaMiLiveMark: View {
    let clip: MiMarkMotion
    var playing = true
    var level: Double = 0
    var typing: MiTypingMotion?

    @Environment(\.bandIsVisible) private var tabVisible
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var onScreen = true
    @State private var hasGreeted = false
    @State private var start: TimeInterval?
    @State private var attentive = false
    @State private var followingEdits = false

    private var canPlay: Bool {
        playing && tabVisible && onScreen && scenePhase == .active && !reduced
    }
    private var continuous: Bool { clip == .voice || clip == .thinking }
    private var editTime: TimeInterval? { canPlay && clip == .focus ? typing?.time : nil }
    private var running: Bool { canPlay && (start != nil || followingEdits) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            let edit = followingEdits && canPlay ? typing?.sample(at: now) : nil
            MiMarkArt(clip: clip, progress: progress(at: now),
                      voiceLevel: running ? level : 0, typing: edit ?? MiTypingMotion.Sample())
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onGeometryChange(for: Bool.self) { proxy in
            guard let bounds = proxy.bounds(of: .scrollView) else { return true }
            let shown = bounds.intersection(CGRect(origin: .zero, size: proxy.size))
            return !shown.isNull && shown.height > proxy.size.height * 0.1
        } action: { onScreen = $0 }
        // An edit wakes just this canvas. The initial lean has its own clock and never restarts per key.
        .task(id: editTime) {
            guard let editTime else { followingEdits = false; return }
            let remaining = editTime + MiTypingMotion.settlingTime - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { followingEdits = false; return }
            followingEdits = true
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            followingEdits = false
        }
        .task(id: canPlay ? clip : nil) {
            start = nil
            attentive = false
            guard canPlay else { return }
            if clip == .welcome {
                guard !hasGreeted else { return }
                hasGreeted = true
            }
            do {
                repeat {
                    start = ProcessInfo.processInfo.systemUptime
                    if continuous { return }
                    // Stay attentive while the field is active, with no ticking clock.
                    try await Task.sleep(for: .seconds(clip.duration * endPhase))
                    if clip == .focus { attentive = true }
                    start = nil
                    guard clip == .idle else { return }
                    try await Task.sleep(for: .seconds(9))
                } while !Task.isCancelled
            } catch { return }
        }
        .onDisappear { start = nil; followingEdits = false }
    }

    private var endPhase: Double { clip == .focus ? 0.36 / clip.duration : 1 }

    private func progress(at now: TimeInterval) -> Double {
        guard running, let start else { return canPlay && attentive && clip == .focus ? endPhase : 0 }
        let phase = max(0, now - start) / clip.duration
        return continuous ? phase.truncatingRemainder(dividingBy: 1) : min(phase,endPhase)
    }
}

/// A canvas without an independent timer, also used by the scrubber and static avatars.
struct MiMarkArt: View {
    let clip: MiMarkMotion
    let progress: Double
    var voiceLevel: Double?
    var typing: MiTypingMotion.Sample?

    var body: some View {
        Canvas { canvas, size in
            canvas.withCGContext { context in
                MiMarkFrame(motion: clip, t: progress, context: context,
                            voiceLevel: voiceLevel, typing: typing).draw(size: size)
            }
        }
        .accessibilityHidden(true)
    }
}
