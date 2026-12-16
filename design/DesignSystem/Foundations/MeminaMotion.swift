import SwiftUI

/// Shared by the product and the scrubber in the debug gallery. Durations are in seconds.
nonisolated enum MeminaMotion {
    static func quietDuration(_ duration: Double) -> Double { duration * 0.85 }
    static func spring(_ duration: Double) -> Spring { Spring(duration: duration * 1.45, bounce: 0.15) }
    static func accent(_ duration: Double) -> Spring { Spring(duration: duration * 1.9, bounce: 0.32) }

    static let acceptance = Animation.spring(accent(0.33))
    static let press = Animation.easeOut(duration: quietDuration(0.12))
    static let pressScale: CGFloat = 1 - 0.03 * 0.35
    static let card = Animation.spring(spring(0.26))
    static let cardOffset: CGFloat = -10 * 1.15
    static let cardStagger = 0.045
    static let swipe = spring(0.32)
    static let expansion = Animation.spring(spring(0.26))
    static let tab = Animation.spring(accent(0.21))
    static let push = spring(0.26)
    static let panel = Animation.spring(spring(0.26))
    static let notice = Animation.easeOut(duration: quietDuration(0.26))
    static let refresh = Animation.spring(spring(0.42))
    static let refreshEnd = Animation.spring(spring(0.2))

    static func noticeTransition(reduced: Bool) -> AnyTransition {
        reduced ? .opacity : .opacity.combined(with: .offset(y: 12 * 0.35))
    }
}
