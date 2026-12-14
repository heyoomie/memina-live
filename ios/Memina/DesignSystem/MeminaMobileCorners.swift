import SwiftUI

nonisolated enum MeminaMobileCorners {
    static let control: CGFloat = 12
    static let container: CGFloat = 18
    static let largeContainer: CGFloat = 24
    static let cardInset: CGFloat = 4
    static let cardFace = innerRadius(outerRadius: largeContainer, inset: cardInset)

    static func innerRadius(outerRadius: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, outerRadius - inset)
    }
}

/// Memina's card contour. CSS corner-shape: squircle uses x⁴ + y⁴ = 1.
/// A shared inset moves both edges and reduces the radius by the same amount.
nonisolated struct MeminaSquircle: RoundedRectangularShape {
    var top: CGFloat
    var bottom: CGFloat
    private var insetAmount: CGFloat = 0

    init(cornerRadius: CGFloat) {
        self.init(top: cornerRadius, bottom: cornerRadius)
    }

    init(top: CGFloat, bottom: CGFloat) {
        self.top = top
        self.bottom = bottom
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    private func radius(_ value: CGFloat, in size: CGSize?) -> CGFloat {
        let limit = size.map { min($0.width, $0.height) / 2 } ?? value
        return MeminaMobileCorners.innerRadius(outerRadius: min(value, limit), inset: insetAmount)
    }

    func corners(in size: CGSize?) -> Corners? {
        let upper = Edge.Corner.Style.fixed(radius(top, in: size))
        let lower = Edge.Corner.Style.fixed(radius(bottom, in: size))
        return Corners(topLeading: upper, topTrailing: upper, bottomLeading: lower, bottomTrailing: lower)
    }

    func path(in rect: CGRect) -> Path {
        guard min(rect.width, rect.height) > 2 * insetAmount else { return Path() }
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        // Tokens measure the visible radius. Match the circular corner's diagonal
        // cut-in: (1 - 2⁻¹ᐟ²) / (1 - 2⁻¹ᐟ⁴) = 1 + 2⁻¹ᐟ⁴. This preserves the gap
        // at 45° as well as on both straight edges when a layer is inset.
        let diagonal: CGFloat = 0.8408964153
        let limit = min(r.width, r.height) / 2
        let upper = min(limit, radius(top, in: rect.size) * (1 + diagonal))
        let lower = min(limit, radius(bottom, in: rect.size) * (1 + diagonal))
        var path = Path()
        path.move(to: CGPoint(x: r.minX + upper, y: r.minY))

        // Two mirrored cubics per quadrant. The diagonal passes through 2^(-1/4).
        // The first three points are collinear for zero curvature at the straight edge.
        // The fitted handle limits radial error to < 0.001 of the corner radius.
        func turn(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            let handle: CGFloat = 0.4384994462
            let shoulder = 2 * diagonal - 1
            func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
                CGPoint(x: x + a * dx - b * dy, y: y + a * dy + b * dx)
            }
            path.addLine(to: point(0, -1))
            guard dx != 0 || dy != 0 else { return }
            path.addCurve(to: point(diagonal, -diagonal), control1: point(handle, -1), control2: point(shoulder, -1))
            path.addCurve(to: point(1, 0), control1: point(1, -shoulder), control2: point(1, -handle))
        }
        turn(r.maxX - upper, r.minY + upper, upper, 0)
        turn(r.maxX - lower, r.maxY - lower, 0, lower)
        turn(r.minX + lower, r.maxY - lower, -lower, 0)
        turn(r.minX + upper, r.minY + upper, 0, -upper)
        path.closeSubpath()
        return path
    }
}
