import SwiftUI

/// One interruptible spring for the shell, selection shape, and inline labels.
enum MeminaDockMotion {
    static let selectionSpring = Spring(duration: 0.3, bounce: 0.08)
    static let selection = Animation.spring(selectionSpring)
}

/// A persistent path morphs in dock coordinates rather than being recreated per tab.
struct MeminaDockCapsule: Shape {
    var x: CGFloat
    var width: CGFloat
    var cornerRadius: CGFloat? = nil

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(x, width) }
        set { x = newValue.first; width = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let bounds = CGRect(x: rect.minX + x, y: rect.minY,
                            width: max(0, width), height: rect.height)
        if let cornerRadius {
            return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: bounds)
        }
        return Capsule().path(in: bounds)
    }
}
