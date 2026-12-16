import SwiftUI

enum MeminaMiDockSequence: String, CaseIterable {
    case rest = "Rest", pressed = "Pressed", idle = "Idle", hello = "Hello", thinking = "Thinking"

    var frameCount: Int {
        switch self {
        case .rest, .pressed: 1
        case .idle: 96
        case .hello: 72
        case .thinking: MeminaMiClip.thinking.frameCount
        }
    }

    var fps: Double {
        switch self {
        case .rest, .pressed: 1
        case .idle: 12
        case .hello: 24
        case .thinking: MeminaMiClip.thinking.framesPerSecond
        }
    }

    var duration: TimeInterval { Double(frameCount) / fps }
}

struct MeminaMiDockFrame: Equatable {
    var sequence: MeminaMiDockSequence
    var index: Int = 0
}

/// Owned by the navigation root, so a keyboard roundtrip cannot restart the greeting.
/// Only presentation changes mutate this clock. Drawing never publishes per-frame state.
/// After a few calm idle loops Mi settles into the rest pose and the clock stops until
/// an interaction (a touch, a tab change, thinking) wakes it.
@Observable @MainActor final class MeminaMiDockPlayback {
    /// Idle loops (8 s each) before Mi rests.
    static let idleLoopsBeforeRest = 3
    private static let greetingDuration: TimeInterval = 3

    private(set) var isRunning = false
    private(set) var isThinking = false
    private(set) var hasGreeted = false
    private(set) var isResting = false
    /// The sequence being drawn; the view's timeline follows its frame rate.
    private(set) var sequence: MeminaMiDockSequence = .rest
    private var includesGreeting = false
    private var elapsed: TimeInterval = 0
    private var anchor: TimeInterval?
    private var visible = false
    private var reduced = false

    func update(visible: Bool, thinking: Bool, reducedMotion: Bool, now: TimeInterval) {
        elapsed = activeTime(at: now)
        if thinking != isThinking {
            isThinking = thinking
            includesGreeting = false
            isResting = false
            elapsed = 0
        }
        if visible && !hasGreeted {
            hasGreeted = true
            includesGreeting = !thinking && !reducedMotion
            isResting = false
            elapsed = 0
        }
        if reducedMotion { includesGreeting = false }
        self.visible = visible
        reduced = reducedMotion
        refresh(at: now)
    }

    func pause(at now: TimeInterval) {
        elapsed = activeTime(at: now)
        visible = false
        refresh(at: now)
    }

    /// An interaction brings a resting Mi back into a fresh idle loop. A playing Mi is left as it is.
    func wake(at now: TimeInterval) {
        guard isResting else { return }
        isResting = false
        includesGreeting = false
        elapsed = 0
        refresh(at: now)
    }

    /// Seconds until the drawn sequence changes on its own (greeting into idle, idle into rest).
    func nextChange(at now: TimeInterval) -> TimeInterval? {
        guard isRunning, !isThinking else { return nil }
        let time = activeTime(at: now)
        if includesGreeting && time < Self.greetingDuration { return Self.greetingDuration - time }
        return max(0, restTime - time)
    }

    /// Applies a time-based change: the greeting hands over to idle, finished idle loops rest.
    func advance(at now: TimeInterval) {
        guard isRunning, !isThinking else { return }
        // Fold the running time in first: refresh restarts the anchor at `now`.
        elapsed = activeTime(at: now)
        if elapsed >= restTime - 0.001 {
            elapsed = restTime
            isResting = true
        }
        refresh(at: now)
    }

    func frame(at now: TimeInterval, reducedMotion: Bool = false, pressed: Bool = false) -> MeminaMiDockFrame {
        if reducedMotion {
            // A prop still conveys thought when motion is disabled.
            return .init(sequence: isThinking ? .thinking : .rest, index: isThinking ? 53 : 0)
        }
        if pressed { return .init(sequence: .pressed) }
        let time = activeTime(at: now)
        if isThinking { return frame(.thinking, at: time) }
        if isResting || time >= restTime { return .init(sequence: .rest) }
        if includesGreeting && time < Self.greetingDuration { return frame(.hello, at: time) }
        return frame(.idle, at: time - greetingOffset)
    }

    private var greetingOffset: TimeInterval { includesGreeting ? Self.greetingDuration : 0 }
    private var restTime: TimeInterval {
        greetingOffset + Double(Self.idleLoopsBeforeRest) * MeminaMiDockSequence.idle.duration
    }

    private func refresh(at now: TimeInterval) {
        isRunning = visible && !reduced && (isThinking || !isResting)
        anchor = isRunning ? now : nil
        let time = activeTime(at: now)
        sequence = isThinking ? .thinking
            : isResting ? .rest
            : includesGreeting && time < Self.greetingDuration ? .hello : .idle
    }

    private func activeTime(at now: TimeInterval) -> TimeInterval {
        elapsed + (anchor.map { max(0, now - $0) } ?? 0)
    }

    private func frame(_ sequence: MeminaMiDockSequence, at time: TimeInterval) -> MeminaMiDockFrame {
        .init(sequence: sequence, index: Int(max(0, time) * sequence.fps) % sequence.frameCount)
    }
}
