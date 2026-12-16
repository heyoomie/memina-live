import SwiftUI

/// Each library remembers arrivals so scrolling or returning to a row cannot replay them.
@MainActor final class MeminaCardArrivalLedger {
    private var seen = Set<String>()
    private var batchStart: Date?
    private var batchCount = 0

    func contains(_ key: String) -> Bool { seen.contains(key) }
    func claim(_ key: String) -> Double? {
        guard seen.insert(key).inserted else { return nil }
        let now = Date()
        if batchStart.map({ now.timeIntervalSince($0) > 0.4 }) ?? true {
            batchStart = now
            batchCount = 0
        }
        defer { batchCount += 1 }
        return Double(min(batchCount, 5)) * MeminaMotion.cardStagger
    }
}

@MainActor private struct MeminaCardArrival: ViewModifier {
    let ledger: MeminaCardArrivalLedger
    let key: String
    let enabled: Bool
    let startsImmediately: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.meminaPieceReduceMotion) private var appStill
    @State private var arrived: Bool

    init(ledger: MeminaCardArrivalLedger, key: String, enabled: Bool, startsImmediately: Bool) {
        self.ledger = ledger
        self.key = key
        self.enabled = enabled
        self.startsImmediately = startsImmediately
        _arrived = State(initialValue: !enabled || ledger.contains(key))
    }
    private var still: Bool { voiceOver || appStill }
    func body(content: Content) -> some View {
        content.opacity(arrived ? 1 : 0)
            .offset(y: arrived || still ? 0 : MeminaMotion.cardOffset)
            .task(id: key) {
                guard enabled, let delay = ledger.claim(key) else { arrived = true; return }
                if !still && !startsImmediately && delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay)) }
                    catch { arrived = true; return }
                } else { await Task.yield() }
                guard !Task.isCancelled else { arrived = true; return }
                withAnimation(still ? nil : MeminaMotion.card) {
                    arrived = true
                }
            }
            .onDisappear { arrived = true }
    }
}

extension View {
    func meminaCardArrival(_ ledger: MeminaCardArrivalLedger, key: String,
                           enabled: Bool = true, startsImmediately: Bool = false) -> some View {
        modifier(MeminaCardArrival(ledger: ledger, key: key, enabled: enabled, startsImmediately: startsImmediately))
    }
}
