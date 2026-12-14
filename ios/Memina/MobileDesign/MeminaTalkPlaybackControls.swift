import SwiftUI

/// A single 44 pt scrub target, with the current time and the three playback controls.
struct MeminaTalkPlaybackControls: View {
    let player: AudioPlayerService
    let loadingAudio: Bool
    let play: () -> Void
    let seek: (Double) -> Void
    let scrubbing: (Bool) -> Void
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @GestureState private var touchingScrubber = false
    @State private var scrubbingActive = false
    private var motion: Animation? { appReduced ? nil : T3LoginTheme.transition }
    private var elapsed: Double { player.progress * player.duration }

    var body: some View {
        Group {
            if player.duration > 0 {
                controls
            } else {
                status
            }
        }
        .padding(4)
        .meminaPanel()
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-playback-panel")
    }

    private var controls: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 2))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 0) {
            if player.errorMessage != nil { status }
            layout {
                scrubber
                HStack(spacing: 0) {
                    skip(-5)
                    playButton
                    skip(5)
                }
                .buttonStyle(T3HomeControlStyle(visualHeight: 36))
            }
        }
    }

    private var status: some View {
        let message = player.errorMessage ?? (loadingAudio ? String(memina: "Loading audio") : String(memina: "Audio unavailable"))
        return Text(message).meminaText(.caption)
            .foregroundStyle(T3LoginTheme.muted).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(.horizontal, 8)
            .accessibilityIdentifier("talk-playback-error")
    }

    private var scrubber: some View {
        GeometryReader { proxy in
            let fraction = min(1, max(0, player.progress))
            VStack(alignment: .leading, spacing: 6) {
                timeReadout
                ZStack(alignment: .leading) {
                    Capsule().fill(T3LoginTheme.input)
                    Capsule().fill(T3LoginTheme.primary).frame(width: proxy.size.width * fraction)
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
            .frame(width: proxy.size.width, height: 44, alignment: .center)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touchingScrubber) { _, touching, _ in touching = true }
                    .onChanged { value in
                        if !scrubbingActive {
                            scrubbingActive = true
                            scrubbing(true)
                        }
                        seek(time(at: value.location.x, width: proxy.size.width))
                    }
                    .onEnded { value in
                        seek(time(at: value.location.x, width: proxy.size.width))
                        finishScrubbing()
                    }
            )
        }
        .frame(height: 44)
        .padding(.leading, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(memina: LocalizedStringResource("Recording position", table: "Talks")))
        .accessibilityValue(TalkVoicesContent.spokenTime(elapsed))
        .accessibilityAdjustableAction { direction in
            seek(elapsed + (direction == .increment ? 5 : -5))
        }
        .accessibilityIdentifier("talk-playback-scrubber")
        .onChange(of: touchingScrubber) { _, touching in
            if !touching { finishScrubbing() }
        }
        .onDisappear { finishScrubbing() }
    }

    private var timeReadout: some View {
        HStack(spacing: 4) {
            Text(TalkVoicesContent.timestamp(elapsed))
                .meminaText(.counter)
                .foregroundStyle(T3LoginTheme.text)
                .contentTransition(.numericText(value: elapsed))
                .animation(scrubbingActive ? nil : motion, value: Int(elapsed))
                .accessibilityLabel(TalkVoicesContent.spokenTime(elapsed))
                .accessibilityIdentifier("talk-playback-time")
            Text("/").accessibilityHidden(true)
            Text(TalkVoicesContent.timestamp(player.duration))
                .accessibilityLabel(String(memina: "of \(TalkVoicesContent.spokenTime(player.duration))"))
        }
        .meminaText(.counter).monospacedDigit()
        .foregroundStyle(T3LoginTheme.muted)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var playButton: some View {
        Button(action: play) {
            T3LoginIcon(name: player.isPlaying ? "pause" : "play")
                .foregroundStyle(.white)
                .contentTransition(.opacity)
                .frame(width: 36, height: 36)
                .background(T3LoginTheme.primary, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .animation(motion, value: player.isPlaying)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(player.isPlaying ? "Pause recording" : "Play recording")
        .accessibilityIdentifier("talk-play-recording")
    }

    private func skip(_ seconds: Double) -> some View {
        Button { seek(elapsed + seconds) } label: {
            MeminaPieceIcon(seconds < 0 ? "rewind-backward-5" : "rewind-forward-5", size: 20, scales: false)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(seconds < 0 ? "Back 5 seconds" : "Forward 5 seconds")
        .accessibilityIdentifier(seconds < 0 ? "talk-skip-back" : "talk-skip-forward")
    }

    private func time(at location: CGFloat, width: CGFloat) -> Double {
        Double(min(1, max(0, location / max(1, width)))) * player.duration
    }

    private func finishScrubbing() {
        guard scrubbingActive else { return }
        scrubbingActive = false
        scrubbing(false)
    }
}

/// Holds a control's latest on-screen frame without invalidating any view. Rows record their
/// position while scrolling and hand it over only when tapped, so scrolling never redraws a list.
final class MeminaTalkFrameBox {
    var rect = CGRect.zero
}

extension View {
    func meminaTrackFrame(_ box: MeminaTalkFrameBox) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.rect = $0 }
    }
}
