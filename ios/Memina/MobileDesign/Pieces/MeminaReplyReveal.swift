import Foundation

/// Schedules visible graphemes independently of network chunk boundaries.
/// Existing text keeps its timing. Replacements discard the old tail, and even a
/// very large chunk finishes revealing within 650 ms instead of building a queue.
struct MeminaReplyReveal {
    private(set) var characters: [Character] = []
    private(set) var births: [Double] = []

    mutating func update(_ text: String, at now: Double, animated: Bool) {
        let next = Array(text)
        guard animated else {
            characters = next
            births = Array(repeating: -1_000, count: next.count)
            return
        }
        let common = zip(characters, next).prefix { $0 == $1 }.count
        births = Array(births.prefix(common))
        // A second burst can arrive before the first one has finished. Compress
        // only its not-yet-visible tail, keeping order and already-visible text.
        if let last = births.last, last > now + 0.18 {
            let ratio = 0.18 / (last - now)
            births = births.map { $0 > now ? now + ($0 - now) * ratio : $0 }
        }
        let added = next.count - common
        if added > 0 {
            let first = max(now, (births.last ?? now - 0.018) + 0.018)
            let interval = min(0.018, (now + 0.65 - first) / Double(max(added - 1, 1)))
            births += (0..<added).map { first + Double($0) * interval }
        }
        characters = next
    }
}
