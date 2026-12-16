import SwiftUI
import UIKit

private extension EnvironmentValues {
    @Entry var meminaMiPressed = false
}

/// Mi inside the 44 pt assistant touch target.
/// The timeline ticks at the drawn sequence's own frame rate and stops while Mi rests.
struct MeminaMiDockView: View {
    var playback: MeminaMiDockPlayback
    var visible: Bool
    var thinking: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reducedMotion
    @Environment(\.meminaMiPressed) private var pressed

    private var presentation: Presentation {
        .init(visible: visible && scenePhase == .active, thinking: thinking, reduced: reducedMotion)
    }
    private struct Presentation: Equatable {
        var visible: Bool
        var thinking: Bool
        var reduced: Bool
    }
    /// Changes whenever the next automatic change (greeting end, rest) must be rescheduled.
    private struct Schedule: Equatable {
        var running: Bool
        var resting: Bool
        var sequence: MeminaMiDockSequence
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / playback.sequence.fps, paused: !playback.isRunning)) { _ in
            let frame = playback.frame(at: ProcessInfo.processInfo.systemUptime,
                                       reducedMotion: reducedMotion, pressed: pressed)
            MeminaMiDockImages.image(for: frame)
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
        .onChange(of: presentation, initial: true) { _, next in
            playback.update(visible: next.visible, thinking: next.thinking,
                            reducedMotion: next.reduced, now: ProcessInfo.processInfo.systemUptime)
        }
        // A touch on Mi wakes it from rest; the pressed pose shows immediately either way.
        .onChange(of: pressed) { _, down in
            if down { playback.wake(at: ProcessInfo.processInfo.systemUptime) }
        }
        .task(id: Schedule(running: playback.isRunning, resting: playback.isResting, sequence: playback.sequence)) {
            guard let delay = playback.nextChange(at: ProcessInfo.processInfo.systemUptime) else { return }
            // A small margin keeps the wake-up after the boundary, never just before it.
            do { try await Task.sleep(for: .seconds(delay + 0.02)) } catch { return }
            playback.advance(at: ProcessInfo.processInfo.systemUptime)
        }
        .onDisappear { playback.pause(at: ProcessInfo.processInfo.systemUptime) }
    }
}

/// Keep the native Button as the touch owner. The ray tucks its wings on touch-down.
struct MeminaMiDockPressStyle: ButtonStyle {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.meminaMiPressed, configuration.isPressed)
            .background(configuration.isPressed || hovered ? T3LoginTheme.control : .clear, in: .rect(cornerRadius: 8))
            .overlay {
                if focused { RoundedRectangle(cornerRadius: 8).strokeBorder(T3LoginTheme.primary, lineWidth: 2) }
            }
            .opacity(enabled ? 1 : 0.64)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : T3LoginTheme.transition, value: configuration.isPressed)
            .animation(reduceMotion ? nil : T3LoginTheme.transition, value: hovered)
    }
}

/// PNGs are decoded/cropped once, never during an animation tick.
@MainActor enum MeminaMiDockImages {
    static let columns = 8
    private static var cache: [MeminaMiDockSequence: [CGImage]] = [:]

    private static func frames(for sequence: MeminaMiDockSequence) -> [CGImage] {
        if let cached = cache[sequence] { return cached }
        guard let atlas = UIImage(named: "MiDock\(sequence.rawValue)")?.cgImage else {
            assertionFailure("Missing Mi atlas: \(sequence.rawValue)")
            return []
        }
        let cellSize = atlas.width / columns
        let images = (0..<sequence.frameCount).compactMap { index in
            atlas.cropping(to: CGRect(x: (index % columns) * cellSize, y: (index / columns) * cellSize,
                                     width: cellSize, height: cellSize))
        }
        assert(images.count == sequence.frameCount, "Incomplete Mi atlas")
        cache[sequence] = images
        return images
    }

    static func image(for frame: MeminaMiDockFrame) -> Image {
        let sequence = frames(for: frame.sequence)
        guard sequence.indices.contains(frame.index) else {
            return Image("MiDockFallback")
        }
        return Image(decorative: sequence[frame.index], scale: 1, orientation: .up)
    }

    static func frameCount(for sequence: MeminaMiDockSequence) -> Int { frames(for: sequence).count }
}

#if DEBUG
/// Exercises the real navigation shell's keyboard lifecycle independently of People search.
struct MeminaMiDockKeyboardFixture: View {
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 24) {
            Text("Memina").font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.text)
            TextField("Write to Memina", text: $text)
                .font(MeminaPieceFont.subheadline)
                .foregroundStyle(MeminaPieceTheme.text)
                .padding(.horizontal, 16).frame(height: 48)
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                .focused($focused).submitLabel(.done)
                .onSubmit { focused = false }
                .accessibilityIdentifier("mi-keyboard-fixture-input")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MeminaPieceTheme.background)
    }
}
#endif
