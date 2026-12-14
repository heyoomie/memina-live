import SwiftUI

/// Playback is local to the illustration. The surrounding card and scroll layout stay stable.
struct MeminaHomeEmptyIllustration: View {
    private static let canvasSize = CGSize(width: 108, height: 84)

    let artwork: MeminaHomeEmptyArtwork
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var activeTab
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var visible = false
    @State private var played = false
    @State private var atEnd = false
    @State private var start: Date?

    private var allowsPlayback: Bool { !appReduced && !voiceOver }
    private var canRun: Bool { allowsPlayback && visible && activeTab && scenePhase == .active }
    private var isIdle: Bool { canRun && start == nil }

    var body: some View {
        Group {
            if allowsPlayback {
                Button(action: play) {
                    image.contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(memina: "Replay"))
                .accessibilityIdentifier("home-empty-replay-\(artwork.rawValue)")
            } else {
                image.accessibilityHidden(true)
            }
        }
        .onScrollVisibilityChange(threshold: 0.42) { visible = $0 }
        .onChange(of: canRun) { _, canRun in
            if !canRun { start = nil }
        }
        .task(id: isIdle) {
            guard isIdle else { return }
            let delay = played ? artwork.idleInterval : .milliseconds(130)
            do { try await Task.sleep(for: delay) } catch { return }
            if !Task.isCancelled { play() }
        }
        .task(id: start) {
            guard let start else { return }
            let remaining = max(0, start.addingTimeInterval(artwork.duration).timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            guard !Task.isCancelled, canRun, self.start == start else { return }
            atEnd.toggle()
            self.start = nil
        }
        .onDisappear { start = nil }
    }

    private var image: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: start == nil || !canRun)) { time in
            let position = progress(at: time.date)
            Canvas { context, size in
                draw(progress: position, in: context, size: size)
            }
        }
        .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
    }

    private func play() {
        guard isIdle else { return }
        played = true
        start = .now
    }

    private func progress(at date: Date) -> Double {
        guard allowsPlayback else { return 1 }
        let elapsed = canRun ? start.map { date.timeIntervalSince($0) / artwork.duration } ?? 0 : 0
        // Alternate between the two resting poses so an idle replay starts with no jump.
        return atEnd ? 1 - elapsed : elapsed
    }

    private static let endpointFrames = Dictionary(uniqueKeysWithValues:
        MeminaHomeEmptyArtwork.allCases.map { ($0, (first: $0.frame(progress: 0), last: $0.frame(progress: 1))) })

    private func frame(at progress: Double) -> MeminaIsoFrame {
        if let endpoints = Self.endpointFrames[artwork] {
            if progress <= 0 { return endpoints.first }
            if progress >= 1 { return endpoints.last }
        }
        return artwork.frame(progress: progress)
    }

    private func draw(progress: Double, in context: GraphicsContext, size: CGSize) {
        let viewport = artwork.viewport
        let scale = min((size.width - 4) / viewport.width, (size.height - 4) / viewport.height)
        let origin = CGPoint(x: size.width / 2 - viewport.midX * scale, y: size.height / 2 - viewport.midY * scale)
        for mark in frame(at: progress).marks {
            var path = Path()
            path.addLines(mark.points.map { CGPoint(x: origin.x + $0.x * scale, y: origin.y + $0.y * scale) })
            if mark.closed { path.closeSubpath() }
            if let fill = mark.fill { context.fill(path, with: .color(fill.color.opacity(mark.opacity))) }
            if let ink = mark.ink {
                context.stroke(path, with: .color(ink.color.opacity(mark.opacity)), style: StrokeStyle(lineWidth: mark.width,
                    lineCap: .round, lineJoin: .round, dash: mark.dashed ? [1.4, 2.2] : []))
            }
        }
    }
}

private extension MeminaIsoFrame.Tone {
    var color: Color {
        switch self {
        case .outline: T3LoginTheme.muted
        case .guide: T3LoginTheme.muted.opacity(0.52)
        case .face: T3LoginTheme.surface
        case .side: T3LoginTheme.raised
        case .recess: T3LoginTheme.background
        case .blue: T3LoginTheme.link
        // Same low-fill blue faces as the approved illustration study.
        case .blueFace: Color(hex: 0x13253B)
        case .blueSide: Color(hex: 0x1F3F63)
        }
    }
}
