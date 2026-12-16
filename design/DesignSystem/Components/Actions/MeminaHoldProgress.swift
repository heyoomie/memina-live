import Foundation

/// Monotonic deadlines and generation checks prevent a cancelled hold from firing later.
struct MeminaHoldProgress {
    enum Phase { case idle, holding, cancelled, committed }
    private(set) var phase: Phase = .idle
    private(set) var generation = 0
    private(set) var started: TimeInterval = 0
    private(set) var duration: TimeInterval = 1.2

    @discardableResult
    mutating func begin(at time: TimeInterval, duration: TimeInterval, enabled: Bool) -> Bool {
        guard enabled, phase == .idle || phase == .cancelled else { return false }
        generation += 1
        started = time
        self.duration = max(0.3, duration)
        phase = .holding
        return true
    }

    func progress(at time: TimeInterval) -> Double {
        phase == .committed ? 1 : (phase == .holding ? min(1, max(0, (time - started) / duration)) : 0)
    }

    mutating func commit(generation ticket: Int, at time: TimeInterval, enabled: Bool) -> Bool {
        guard enabled, ticket == generation, phase == .holding, time >= started + duration else { return false }
        phase = .committed
        return true
    }

    mutating func activateAccessibly(enabled: Bool) -> Bool {
        guard enabled, phase != .committed else { return false }
        generation += 1
        phase = .committed
        return true
    }

    mutating func cancel() {
        guard phase == .holding else { return }
        generation += 1
        phase = .cancelled
    }

    mutating func reset(generation ticket: Int) {
        guard ticket == generation else { return }
        generation += 1
        phase = .idle
    }
}
