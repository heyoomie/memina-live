import SwiftUI

extension EnvironmentValues {
    @Entry var meminaHomeArrivalEnabled = false
}

extension View {
    func meminaHomeArrival(_ element: MeminaHomeArrival.Element = .row, order: Int = 0,
                           on placement: MeminaHomeArrival.Placement = .scroll) -> some View {
        modifier(MeminaHomeArrival(element: element, order: order, placement: placement))
    }
}

/// One short entrance per visible element. Retained tabs keep the same row identity and scroll position.
struct MeminaHomeArrival: ViewModifier {
    enum Element {
        case row, label, icon

        var distance: CGFloat {
            switch self {
            case .row: MeminaMotion.cardOffset
            case .label, .icon: 3
            }
        }

        var scale: CGFloat { self == .icon ? 0.94 : 1 }
    }
    enum Placement { case scroll, mount }

    let element: Element
    let order: Int
    let placement: Placement
    @Environment(\.meminaHomeArrivalEnabled) private var enabled
    @Environment(\.bandIsVisible) private var activeTab
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var reachedViewport = false
    @State private var arrived = false

    private var ready: Bool { enabled && activeTab && scenePhase == .active && reachedViewport }
    private var reduced: Bool { appReduced || voiceOver }
    private var entranceMotion: Animation? {
        guard !reduced else { return nil }
        let row = element == .row
        let stagger = row ? MeminaMotion.cardStagger : 0.032
        return (row ? MeminaMotion.card : T3HomeMotion.transition).delay(Double(min(order, 3)) * stagger)
    }

    func body(content: Content) -> some View {
        // Appearances change only rendering properties. Scrolling and hit geometry remain stable.
        let shown = !enabled || !activeTab || scenePhase != .active || reduced || arrived
        let entrance = content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : element.distance)
            .scaleEffect(shown ? 1 : element.scale)
            .animation(entranceMotion, value: arrived)
            .onChange(of: ready, initial: true) { _, ready in
                if ready && !arrived { arrived = true }
            }

        if placement == .scroll {
            entrance.onScrollVisibilityChange(threshold: 0.14) { visible in
                if visible && !reachedViewport { reachedViewport = true }
            }
        } else {
            entrance.onAppear { reachedViewport = true }
        }
    }
}
