import Foundation
import Synchronization

/// A manual clock for timers under test: `now` moves only when the test advances it, and `sleep` returns
/// when the advanced time reaches its deadline or its task is cancelled. Nothing waits in real time.
nonisolated final class TestClock: Sendable {
    private struct Sleeper {
        let id: UUID
        let deadline: Date
        let continuation: CheckedContinuation<Void, any Error>
    }
    private struct State {
        var now: Date
        var sleepers: [Sleeper] = []
    }
    private let state: Mutex<State>

    init(_ start: Date = Date(timeIntervalSince1970: 1_790_000_000)) {
        state = Mutex(State(now: start))
    }

    var now: Date { state.withLock { $0.now } }
    /// Number of sleeps waiting for the clock to move.
    var pendingSleeps: Int { state.withLock { $0.sleepers.count } }

    /// Pass as an injected `now` closure.
    var date: @Sendable () -> Date { { [self] in now } }
    /// Pass as an injected `sleep` closure.
    var sleep: @Sendable (Duration) async throws -> Void { { [self] duration in try await sleep(for: duration) } }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome: Result<Void, any Error>? = state.withLock { state in
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if seconds <= 0 { return .success(()) }
                    state.sleepers.append(Sleeper(id: id, deadline: state.now.addingTimeInterval(seconds),
                                                  continuation: continuation))
                    return nil
                }
                if let outcome { continuation.resume(with: outcome) }
            }
        } onCancel: {
            let sleeper = state.withLock { state -> Sleeper? in
                guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return state.sleepers.remove(at: index)
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Waits (bounded) until at least `count` sleeps are registered. Timers start their sleep
    /// asynchronously, so advance the clock only after this returns true.
    @MainActor
    func waitForSleeps(_ count: Int = 1) async -> Bool {
        await eventually { pendingSleeps >= count }
    }

    /// Moves the clock and resumes every sleep whose deadline has passed.
    func advance(by seconds: TimeInterval) {
        let due = state.withLock { state -> [Sleeper] in
            state.now = state.now.addingTimeInterval(seconds)
            let now = state.now
            let due = state.sleepers.filter { $0.deadline <= now }
            state.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        due.forEach { $0.continuation.resume() }
    }
}

/// Waits until `condition` holds, checking between short sleeps, and gives up after `timeout`
/// instead of hanging the suite. Returns whether the condition was met.
@MainActor
func eventually(within timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return true
}
