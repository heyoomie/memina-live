import SwiftUI
import UIKit

struct MeminaHomeNoticeDeck: View {
    let cards: [MeminaHomeNotice]
    let isVisible: Bool
    let open: (MeminaHomeNotice) -> Void
    let dismiss: (MeminaHomeNotice) -> Void

    @Environment(\.meminaPieceReduceMotion) private var appReducedMotion
    @State private var renderedCards: [MeminaHomeNotice]?
    @State private var pendingCards: [MeminaHomeNotice]?
    @State private var width: CGFloat = 0
    @State private var swipe = MeminaHomeDeckSwipe()

    private var reducedMotion: Bool { appReducedMotion }
    private var stack: [MeminaHomeNotice] { renderedCards ?? cards }
    private var exitDistance: CGFloat { width + 32 }

    var body: some View {
        Group {
            if let front = stack.first {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    deck(front)
                }
                .padding(.bottom, 12)
                .accessibilityIdentifier("home-notices")
            }
        }
        .onChange(of: cards, initial: true) { _, _ in reconcile() }
        .onChange(of: isVisible) { _, visible in if visible { reconcile() } }
    }

    private var header: some View {
        HStack(spacing: 7) {
            MeminaHomeSectionTitle(text: Text(memina: "To review"), fillsWidth: false)
                .foregroundStyle(MeminaT3.text)
            MeminaHomeCountBadge(count: cards.count)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(memina: "To review"))
        .accessibilityValue(Text(cards.count, format: .number))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home-notice-count")
    }

    private func deck(_ front: MeminaHomeNotice) -> some View {
        MeminaT3SwipeTrack(x: swipe.offset, presentation: swipe.presentation) {
            layers(at: $0, front: front)
        }
        .padding(.bottom, CGFloat(min(2, stack.count - 1)) * 7)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(swipe.pan(width: width, reduced: reducedMotion, canStart: { pendingCards == nil }) { direction, velocity in
            dismissFront(to: direction * exitDistance, velocity: velocity, opensAction: direction > 0)
        })
        .sensoryFeedback(.alignment, trigger: swipe.armedDirection) { _, direction in direction != 0 }
        .sensoryFeedback(.selection, trigger: cards.first?.id)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-notice-deck")
    }

    private func layers(at x: CGFloat, front: MeminaHomeNotice) -> some View {
        let lift = reducedMotion ? 0 : MeminaHomeDeckSwipe.lift(x, width: width)
        let visible = Array(stack.prefix(3))

        return MeminaHomeNoticeDeckLayout {
            ForEach(visible) { card in
                let slot = visible.firstIndex { $0.id == card.id } ?? 0
                let isFront = slot == 0
                let depth = isFront ? 0 : CGFloat(slot) - lift
                MeminaHomeNoticeCard(notice: card, showsContent: slot < 2,
                                     open: isFront ? { activate(card) } : nil,
                                     dismiss: isFront ? { dismissFront(to: -exitDistance) } : nil)
                    .equatable()
                    .scaleEffect(x: max(0.7, 1 - 19 * depth / max(1, width)), y: 1 - 0.035 * depth, anchor: .bottom)
                    .offset(y: depth * 7)
                    .rotationEffect(MeminaHomeDeckSwipe.tilt(isFront && !reducedMotion ? x : 0, width: width))
                    .offset(x: isFront ? x : 0, y: isFront && !reducedMotion ? -5 * lift : 0)
                    .zIndex(isFront ? 3 : -Double(slot))
                    .allowsHitTesting(isFront && pendingCards == nil)
                    .accessibilityHidden(!isFront)
            }
            MeminaHomeDeckSwipeAction(x: x, width: width, reduced: reducedMotion, isExiting: pendingCards != nil,
                                      title: x > 0 ? front.actionLabel : String(memina: "Dismiss"),
                                      glyph: x > 0 ? .open : .dismiss, armedDirection: swipe.armedDirection,
                                      tint: x > 0 ? MeminaT3.link : MeminaT3.error)
                .zIndex(1)
        }
    }

    private func dismissFront(to travel: CGFloat, velocity: CGFloat = 0, opensAction: Bool = false) {
        guard pendingCards == nil, let front = cards.first, stack.first?.id == front.id else {
            swipe.settle(to: 0, reduced: reducedMotion)
            return
        }
        exit(to: Array(cards.dropFirst()), travel: travel, velocity: velocity) {
            if opensAction { open(front) }
        }
        dismiss(front)
    }

    private func activate(_ card: MeminaHomeNotice) {
        guard pendingCards == nil, let current = cards.first, current.id == card.id else { return }
        open(current)
    }

    private func reconcile() {
        if pendingCards != nil {
            pendingCards = cards
            return
        }
        guard let previous = renderedCards, let front = previous.first,
              !cards.contains(where: { $0.id == front.id }) else {
            if stack.first?.id != cards.first?.id {
                replace(with: cards)
            } else {
                renderedCards = cards
            }
            return
        }

        // Keep the previous face mounted until Home returns from a confirmation.
        guard isVisible || reducedMotion else { return }
        exit(to: cards, travel: -exitDistance)
    }

    private func exit(to updated: [MeminaHomeNotice], travel: CGFloat, velocity: CGFloat = 0,
                      completion: @escaping () -> Void = {}) {
        guard !reducedMotion, width > 0 else {
            replace(with: updated)
            completion()
            return
        }

        pendingCards = updated
        swipe.settle(to: travel, velocity: velocity, reduced: reducedMotion) {
            if let pendingCards { replace(with: pendingCards) }
            completion()
        }
    }

    private func replace(with updated: [MeminaHomeNotice]) {
        withTransaction(Transaction(animation: nil)) {
            renderedCards = updated
            pendingCards = nil
            swipe.reset()
        }
    }
}

struct MeminaHomeCountBadge: View {
    let count: Int
    var hasMore = false
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.locale) private var locale

    var body: some View {
        let reduced = appReduced
        let label = hasMore ? Text(verbatim: count.formatted(.number.locale(locale)) + "+") : Text(count, format: .number)
        label
            .meminaText(.counter)
            .monospacedDigit()
            .foregroundStyle(MeminaT3.muted)
            .contentTransition(reduced ? .identity : .numericText(value: Double(count)))
            .animation(reduced ? nil : T3HomeMotion.transition, value: count)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(MeminaT3.raised, in: .capsule)
    }
}

/// Every card receives the largest intrinsic height, so changing front cards keeps Home anchored.
private struct MeminaHomeNoticeDeckLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let proposal = ProposedViewSize(width: proposal.width, height: nil)
        return subviews.reduce(.zero) { largest, subview in
            let size = subview.sizeThatFits(proposal)
            return CGSize(width: max(largest.width, size.width), height: max(largest.height, size.height))
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
        }
    }
}

@MainActor @Observable final class MeminaHomeDeckSwipe {
    private(set) var offset: CGFloat = 0
    private(set) var armedDirection: CGFloat = 0
    private var origin: CGFloat?
    let presentation = MeminaSwipePresentation()

    private static func threshold(_ width: CGFloat) -> CGFloat { width * 0.35 }

    static func lift(_ x: CGFloat, width: CGFloat) -> CGFloat {
        progress(abs(x), from: 0, to: width * 0.68)
    }

    static func progress(_ value: CGFloat, from lower: CGFloat, to upper: CGFloat) -> CGFloat {
        let progress = min(1, max(0, (value - lower) / max(.ulpOfOne, upper - lower)))
        return progress * progress * (3 - 2 * progress)
    }

    static func tilt(_ x: CGFloat, width: CGFloat) -> Angle {
        .degrees(7 * Double(x / max(1, width + 32)))
    }

    func pan(width: CGFloat, reduced: Bool, canStart: @escaping () -> Bool,
             commit: @escaping (CGFloat, CGFloat) -> Void) -> MeminaT3SwipePan {
        MeminaT3SwipePan(canStart: { _ in width > 0 && canStart() }) { [self] state, translation, velocity in
            if state == .began {
                origin = inputPosition(for: presentation.x.withLock { $0 }, width: width)
            }
            guard let origin else { return }
            let input = origin + translation
            let release = damped(input, width: width)
            switch state {
            case .began, .changed:
                track(release)
                armedDirection = abs(release) >= Self.threshold(width) ? (release < 0 ? -1 : 1) : 0
            case .ended, .cancelled, .failed:
                self.origin = nil
                track(release)
                let velocity = velocity * dragVelocityScale(input, width: width)
                let projected = release + min(100, max(-100, velocity * 0.12))
                if state == .ended, abs(release) >= 28, release * projected > 0,
                   abs(projected) >= Self.threshold(width) {
                    let direction: CGFloat = release < 0 ? -1 : 1
                    armedDirection = direction
                    commit(direction, velocity)
                } else {
                    settle(to: 0, velocity: state == .ended ? velocity : 0, reduced: reduced)
                }
            default:
                break
            }
        }
    }

    func settle(to target: CGFloat, velocity: CGFloat = 0, reduced: Bool, keepsArmed: Bool = false,
                completion: @escaping () -> Void = {}) {
        origin = nil
        if target == 0 && !keepsArmed { armedDirection = 0 }
        guard !reduced else {
            track(target)
            if target == 0 { armedDirection = 0 }
            completion()
            return
        }
        let remaining = target - presentation.x.withLock { $0 }
        let initial = abs(remaining) < 1 ? 0 : Double(min(4, max(-2, velocity / remaining)))
        let settle = Spring(duration: target == 0 ? 0.32 : 0.36, bounce: 0)
        let spring = Animation.interpolatingSpring(settle, initialVelocity: initial)
        withAnimation(spring, completionCriteria: .logicallyComplete) {
            offset = target
        } completion: {
            if target == 0 && self.origin == nil && self.offset == 0 { self.armedDirection = 0 }
            completion()
        }
    }

    func reset() {
        origin = nil
        armedDirection = 0
        track(0)
    }

    private func damped(_ translation: CGFloat, width: CGFloat) -> CGFloat {
        let distance = abs(translation)
        let limit = width * 0.78
        let travel = width + 32 - limit
        let excess = max(0, distance - limit)
        let resisted = min(distance, limit) + travel * excess / (travel + excess)
        return translation < 0 ? -resisted : resisted
    }

    private func inputPosition(for position: CGFloat, width: CGFloat) -> CGFloat {
        let limit = width * 0.78
        let travel = width + 32 - limit
        let excess = max(0, abs(position) - limit)
        let input = min(abs(position), limit) + travel * excess / max(1, travel - excess)
        return position < 0 ? -input : input
    }

    private func dragVelocityScale(_ input: CGFloat, width: CGFloat) -> CGFloat {
        let limit = width * 0.78
        let travel = width + 32 - limit
        let excess = max(0, abs(input) - limit)
        let ratio = travel / (travel + excess)
        return ratio * ratio
    }

    private func track(_ value: CGFloat) {
        presentation.x.withLock { $0 = value }
        withTransaction(Transaction(animation: nil)) { offset = value }
    }
}

struct MeminaHomeDeckSwipeAction: View {
    let x: CGFloat
    let width: CGFloat
    let reduced: Bool
    let isExiting: Bool
    let title: String
    let glyph: Glyph
    let armedDirection: CGFloat
    let tint: Color
    @ScaledMetric(relativeTo: .caption) private var labelScale: CGFloat = 1
    @ScaledMetric(relativeTo: .caption) private var preferredHalfHeight: CGFloat = 78

    enum Glyph { case accept, delete, open, dismiss }

    var body: some View {
        let labelFraction: CGFloat = 0.82
        let preferredDepth = max(78, (MeminaTextRole.badge.labelWidth(title) + 6) / labelFraction)
        let depthLimit = min(preferredDepth * labelScale, width * 0.44)
        let distance = abs(x)
        let progress = distance / max(1, width)
        let retreat = isExiting ? MeminaHomeDeckSwipe.progress(progress, from: 0.65, to: 1.02) : 0
        let depth = pullDepth(distance * 0.72, limit: depthLimit) * (1 - retreat)
        let leading = x > 0
        let iconReveal = MeminaHomeDeckSwipe.progress(depth, from: 14, to: 42)
        let titleReveal = MeminaHomeDeckSwipe.progress(depth, from: depthLimit * 0.73, to: depthLimit * 0.94)
        let fill = leading ? tint : MeminaT3.destructiveFill

        Color.clear.overlay {
            if depth > 0.5 {
                GeometryReader { geometry in
                    let halfHeight = geometry.size.height / 2
                        * (0.86 + 0.14 * MeminaHomeDeckSwipe.progress(depth, from: 0, to: depthLimit))
                    let shape = EdgeCurve(depth: depth, leading: leading, halfHeight: halfHeight)
                    let distanceFromEdge = depth * 0.46
                    ZStack {
                        fill
                        VStack(spacing: 4) {
                            EdgeGlyph(glyph: glyph, armed: armedDirection * x > 0, reduced: reduced)
                                .scaleEffect(reduced ? 1 : 0.90 + 0.10 * iconReveal)
                                .opacity(iconReveal)
                            Text(verbatim: title)
                                .meminaText(.badge)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .offset(y: reduced ? 0 : 3 * (1 - titleReveal))
                                .opacity(titleReveal)
                        }
                        .foregroundStyle(leading ? MeminaT3.background : .white)
                        .frame(width: depthLimit * labelFraction)
                        .position(x: leading ? distanceFromEdge : geometry.size.width - distanceFromEdge,
                                  y: geometry.size.height / 2 + (reduced ? 0 : 4 * (1 - titleReveal)))
                    }
                    .clipShape(shape)
                }
                // Anchor to the card center, and give both decks the same contour height.
                .frame(height: preferredHalfHeight * 2)
                .padding(.horizontal, -MeminaHomeSectionLayout.pageInset)
                .opacity(MeminaHomeDeckSwipe.progress(depth, from: 0, to: 6))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func pullDepth(_ travel: CGFloat, limit: CGFloat) -> CGFloat {
        let knee = limit * 0.58
        let room = limit - knee
        let progress = min(1, max(0, travel - knee) / max(1, room * 2))
        return min(travel, knee) + room * progress * (2 - progress)
    }

    private struct EdgeGlyph: View {
        let glyph: Glyph
        let armed: Bool
        let reduced: Bool
        private var accents: Bool { armed && !reduced }
        private let stroke = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)

        var body: some View {
            ZStack {
                switch glyph {
                case .accept:
                    drawing { path in
                        path.move(to: CGPoint(x: 4, y: 12))
                        path.addLine(to: CGPoint(x: 9, y: 17))
                        path.addLine(to: CGPoint(x: 20, y: 6))
                    }
                    .trim(from: 0, to: accents || reduced ? 1 : 0.73)
                    .stroke(style: stroke)
                    .scaleEffect(accents ? 1.14 : 1)
                case .delete:
                    can.stroke(style: stroke)
                        .offset(y: accents ? 1.1 : 0)
                    lid.stroke(style: stroke)
                        .rotationEffect(.degrees(accents ? -17 : 0), anchor: UnitPoint(x: 0.14, y: 0.25))
                        .offset(y: accents ? -2.2 : 0)
                case .open:
                    drawing { path in
                        path.move(to: CGPoint(x: 5, y: 12))
                        path.addLine(to: CGPoint(x: 18, y: 12))
                    }
                    .trim(from: accents ? 0 : 1, to: 1)
                    .stroke(style: stroke)
                    T3LoginIcon(name: "chevron-right", size: 20)
                        .offset(x: accents ? 2.5 : 0)
                case .dismiss:
                    T3LoginIcon(name: "x", size: 20)
                        .scaleEffect(accents ? 1.17 : 1)
                        .rotationEffect(.degrees(accents ? 10 : 0))
                }
            }
            .frame(width: 20, height: 20)
            .animation(reduced ? nil : .spring(duration: 0.24, bounce: 0.24), value: accents)
        }

        private var can: Path {
            drawing { path in
                path.move(to: CGPoint(x: 19, y: 6))
                path.addLine(to: CGPoint(x: 19, y: 20))
                path.addQuadCurve(to: CGPoint(x: 17, y: 22), control: CGPoint(x: 19, y: 22))
                path.addLine(to: CGPoint(x: 7, y: 22))
                path.addQuadCurve(to: CGPoint(x: 5, y: 20), control: CGPoint(x: 5, y: 22))
                path.addLine(to: CGPoint(x: 5, y: 6))
                for rib in [10.0, 14.0] {
                    path.move(to: CGPoint(x: rib, y: 11))
                    path.addLine(to: CGPoint(x: rib, y: 17))
                }
            }
        }

        private var lid: Path {
            drawing { path in
                path.move(to: CGPoint(x: 3, y: 6))
                path.addLine(to: CGPoint(x: 21, y: 6))
                path.move(to: CGPoint(x: 8, y: 6))
                path.addLine(to: CGPoint(x: 8, y: 4))
                path.addQuadCurve(to: CGPoint(x: 10, y: 2), control: CGPoint(x: 8, y: 2))
                path.addLine(to: CGPoint(x: 14, y: 2))
                path.addQuadCurve(to: CGPoint(x: 16, y: 4), control: CGPoint(x: 16, y: 2))
                path.addLine(to: CGPoint(x: 16, y: 6))
            }
        }

        private func drawing(_ draw: (inout Path) -> Void) -> Path {
            Path(draw).applying(CGAffineTransform(scaleX: 20.0 / 24, y: 20.0 / 24))
        }
    }

    private struct EdgeCurve: Shape {
        let depth: CGFloat
        let leading: Bool
        let halfHeight: CGFloat

        func path(in rect: CGRect) -> Path {
            let edge = leading ? rect.minX : rect.maxX
            let reach = leading ? depth : -depth
            let step: CGFloat = 0.25
            let shoulder: CGFloat = 2.15

            // The profile flattens into the screen edge. Its derivative determines every control point.
            func sample(at phase: CGFloat) -> (point: CGPoint, tangent: CGFloat) {
                let square = phase * phase
                let taper = 1 - square
                let center = 1 + shoulder * square
                let profile = taper * taper * taper * center
                let slope = 2 * phase * taper * taper * (shoulder * taper - 3 * center)
                return (CGPoint(x: edge + reach * profile, y: rect.midY + halfHeight * phase), reach * slope)
            }

            return Path { path in
                var start = sample(at: -1)
                path.move(to: start.point)
                for segment in 1...8 {
                    let end = sample(at: -1 + CGFloat(segment) * step)
                    let offset = step / 3
                    path.addCurve(to: end.point,
                                  control1: CGPoint(x: start.point.x + start.tangent * offset,
                                                    y: start.point.y + halfHeight * offset),
                                  control2: CGPoint(x: end.point.x - end.tangent * offset,
                                                    y: end.point.y - halfHeight * offset))
                    start = end
                }
            }
        }
    }
}
