#if DEBUG
import SwiftUI

/// The animation, playhead and paused frame use the same local clock.
@Observable final class MotionTransport {
    enum DeckAction { case accepted, confirm, declined }
    var deckAction: DeckAction?
    private(set) var offset = 0.0
    private(set) var start: TimeInterval?
    var playing: Bool { start != nil }
    func time(duration: Double, speed: Double, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double {
        min(duration, offset + max(0, now - (start ?? now)) * speed)
    }
    func seek(_ seconds: Double) {
        start = nil
        offset = seconds
        deckAction = nil
    }
    func reset() { seek(0) }
    func pause(duration: Double, speed: Double) {
        guard playing else { return }
        seek(time(duration: duration, speed: speed))
    }
    func play(duration: Double) {
        if offset >= duration { offset = 0 }
        deckAction = nil
        start = ProcessInfo.processInfo.systemUptime
    }
    func replay() { reset(); play(duration: .infinity) }
}

struct MotionPlayer: View {
    private struct Playback: Equatable {
        let start: TimeInterval?
        let looping: Bool
    }
    let item: MotionExample
    let variant: MotionVariant
    let transport: MotionTransport
    let speed: Double
    let looping: Bool
    let reduced: Bool
    @Environment(\.scenePhase) private var phase
    @State private var opened = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !transport.playing)) { _ in
            let time = transport.time(duration: item.duration, speed: speed)
            VStack(spacing: 0) {
                scene(time: time)
                    .frame(maxWidth: .infinity, minHeight: 256)
                    .contentShape(.rect)
                    .onTapGesture { transport.replay() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: item.title))
                    .accessibilityHint("Повторить анимацию")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { transport.replay() }
                scrubber(time: time)
            }
        }
        .task(id: phase == .active && !reduced) {
            guard phase == .active, !opened else { return }
            opened = true
            // Let the catalogue dismiss before the first movement. Manual input wins.
            guard !reduced else { return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            guard phase == .active, !transport.playing, transport.offset == 0,
                  transport.deckAction == nil else { return }
            transport.replay()
        }
        .task(id: Playback(start: transport.start, looping: looping)) {
            guard transport.playing else { return }
            let remaining = item.duration - transport.time(duration: item.duration, speed: speed)
            do { try await Task.sleep(for: .seconds(remaining / speed)) } catch { return }
            guard !Task.isCancelled else { return }
            if looping && !reduced { transport.replay() } else { transport.seek(item.duration) }
        }
    }

    @ViewBuilder private func scene(time: Double) -> some View {
        switch item {
        case .study(let study):
            let frame = MotionFrame(study: study, time: time, variant: variant, reduced: reduced,
                                    playbackRate: transport.playing ? speed : 0)
            if study.group == .deck {
                MotionDeck(frame: frame, transport: transport)
            } else {
                MotionScenes(frame: frame)
            }
        case .clip(let clip):
            VStack(spacing: 18) {
                MeminaMiSprite(clip: clip, width: 184, playing: false, loops: false, seekTime: time)
                    .environment(\.meminaPieceReduceMotion, reduced)
                Text(verbatim: "\(clip.frame(at: time, loops: false) + 1) / \(clip.frameCount) кадров")
                    .monospacedDigit().motionCaption()
            }
        case .component, .reference: EmptyView()
        }
    }

    private func scrubber(time: TimeInterval) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: String(format: "%.2f", time))
            GeometryReader { geo in
                let travel = max(1, geo.size.width - 12)
                let x = travel * time / item.duration
                ZStack(alignment: .leading) {
                    Capsule().fill(MeminaT3.raised).frame(height: 4)
                    Capsule().fill(MeminaT3.primary).frame(width: x + 6, height: 4)
                    Circle().fill(MeminaT3.text).frame(width: 12, height: 12).offset(x: x)
                }.frame(maxHeight: .infinity).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        transport.seek(item.duration * min(1, max(0, (value.location.x - 6) / travel)))
                    })
            }.frame(height: 44)
            Text(verbatim: String(format: "%.2f", item.duration))
        }
        .monospacedDigit().motionCaption().padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Позиция")
        .accessibilityValue(Text(verbatim: String(format: "%.2f с", time)))
        .accessibilityAdjustableAction { direction in
            transport.seek(max(0, min(item.duration, time + (direction == .increment ? 0.1 : -0.1))))
        }
    }
}

/// Values are sampled directly so stepping backwards never runs a second animation.
struct MotionFrame {
    let study: MotionStudy
    let time: Double
    let variant: MotionVariant
    let reduced: Bool
    var playbackRate: Double = 1

    var distance: Double {
        if reduced { return 0 }
        switch variant {
        case .base: return 1
        case .quiet: return 0.35
        case .spring: return 1.15
        case .accent: return 1.65
        }
    }
    func linear(_ start: Double, _ duration: Double) -> Double {
        min(1, max(0, (time - start) / duration))
    }
    private func spring(_ duration: Double) -> Spring? {
        switch variant {
        case .spring: MeminaMotion.spring(duration)
        case .accent: MeminaMotion.accent(duration)
        default: nil
        }
    }
    private var curve: UnitCurve {
        variant == .quiet ? .easeOut : .bezier(startControlPoint: .init(x: 0.4, y: 0), endControlPoint: .init(x: 0.2, y: 1))
    }
    private func curveDuration(_ duration: Double) -> Double {
        variant == .quiet ? MeminaMotion.quietDuration(duration) : duration
    }
    /// Manual gestures and the native dock use the same timing as the playhead.
    func animation(_ duration: Double, base: Animation) -> Animation? {
        guard !reduced else { return nil }
        if variant == .base { return base }
        if let spring = spring(duration) { return .spring(spring) }
        return .easeOut(duration: curveDuration(duration))
    }
    func step(_ start: Double, _ duration: Double = 0.2) -> Double {
        if reduced { return linear(start, 0.12) }
        if let spring = spring(duration) { return spring.value(target: 1.0, time: max(0, time - start)) }
        return curve.value(at: linear(start, curveDuration(duration)))
    }
    func pulse(_ start: Double, _ end: Double, _ duration: Double = 0.2) -> Double {
        step(start, duration) - step(end, duration)
    }
}
#endif
