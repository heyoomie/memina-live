// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Swipe Action Row
// description: Wraps any row in a soft card with swipe actions drawn as solid color blocks. Tiles grow in as the row opens, the drag rubber-bands, a full swipe arms with a haptic and lets the edge block take the whole bar, and a shared binding keeps one row open at a time.
// category: lists
// minIOSVersion: "17.0"
// version: "2.0.0"
// pro: transaction-row
// tags: [list, swipe, gesture, actions, blocks]

import SwiftUI
import Synchronization
import UIKit

/// Row with swipe-to-reveal actions that works in a plain `VStack` or `ScrollView`, not only in `List`.
/// - Parameters:
///   - id: Identity used with `open`. Defaults to a private id, which still lets a parent close the row.
///   - leading: Actions revealed by swiping right. The first one sits at the edge and fires on a full swipe.
///   - trailing: Actions revealed by swiping left. The first one sits at the edge and fires on a full swipe.
///   - background: Opaque surface of the row card, which covers the tiles when closed. `nil` uses `style.surface`.
///   - open: Shared binding to the id of the open row. Swiping a row stores its id here and closes every other row bound to it; set it to `nil` to close all, or to a row id to reveal that row's trailing actions.
///   - style: Card surface, corner radius, tile ink, tile width and gap. Defaults to the house palette.
///   - content: Row content.
struct MeminaSwipeActionRow<Content: View>: View {
    typealias Style = MeminaSwipeActionRowStyle

    /// One swipe action, drawn as a solid block with dark ink.
    struct Action: Identifiable {
        let id: String
        let title: String
        let labelWidth: CGFloat
        let systemImage: String
        let tint: Color
        let role: ButtonRole?
        let filled: Bool
        let accessibilityTitle: String?
        let handler: () -> Void

        /// - Parameters:
        ///   - title: Label under the glyph, and the VoiceOver action name.
        ///   - systemImage: Tabler icon for the tile.
        ///   - tint: Block color. Light blocks read best with the default dark ink.
        ///   - role: Pass `.destructive` for delete-style actions.
        ///   - handler: Runs when the tile is tapped, the full swipe fires, or VoiceOver performs the action.
        init(_ title: String, systemImage: String, tint: Color = MeminaPieceTheme.ice, role: ButtonRole? = nil, filled: Bool = false,
             accessibilityTitle: String? = nil,
             id: String = UUID().uuidString, handler: @escaping () -> Void) {
            self.id = id
            self.title = title
            self.labelWidth = MeminaTextRole.badge.labelWidth(title)
            self.systemImage = systemImage
            self.tint = tint
            self.role = role
            self.filled = filled
            self.accessibilityTitle = accessibilityTitle
            self.handler = handler
        }
    }

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.meminaStudioActive) private var studioFeedback
    @ScaledMetric(relativeTo: .caption) private var t3ActionHeight: CGFloat = 52
    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat? = nil
    @State private var armed = false
    @State private var rowWidth: CGFloat = 0
    @State private var fallbackID = UUID()
    @State private var presentation = MeminaSwipePresentation()
    @State private var confirmingActionID: String?

    private let id: AnyHashable?
    private let leading: [Action]
    private let trailing: [Action]
    private let background: Color?
    private let open: Binding<AnyHashable?>?
    private let style: Style
    private let content: Content

    init(id: AnyHashable? = nil, leading: [Action] = [], trailing: [Action] = [], background: Color? = nil,
         open: Binding<AnyHashable?>? = nil, style: Style = .standard,
         @ViewBuilder content: () -> Content) {
        self.id = id
        self.leading = leading
        self.trailing = trailing
        self.background = background
        self.open = open
        self.style = style
        self.content = content()
    }

    private var rowID: AnyHashable { id ?? AnyHashable(fallbackID) }
    private var isOpen: Bool { offset != 0 }
    private var t3Reduced: Bool { reduceMotion }
    private var lift: Double { Double(min(1, abs(offset) / 40)) }
    private var card: MeminaSquircle { MeminaSquircle(cornerRadius: style.cornerRadius) }
    private var t3MinimumActionHeight: CGFloat { max(44, t3ActionHeight) }
    private var separatesActions: Bool { style.tileGap > 0 }

    private var rowContent: some View {
        content
            .disabled(studioFeedback && dragStart != nil)
            .accessibilityElement(children: style.exposesChildControls ? .contain : .combine)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var slidingRow: some View {
        if style.usesT3Actions {
            t3Track()
        } else {
            rowContent
                .background(background ?? style.surface, in: card)
                .shadow(color: .black.opacity(studioFeedback ? 0 : 0.16 * lift), radius: 14, x: offset > 0 ? -3 : 3, y: 4 * lift)
                .offset(x: offset)
                .background(alignment: .leading) { tileBar(leading, edge: .leading) }
                .background(alignment: .trailing) { tileBar(trailing, edge: .trailing) }
                // Clip sideways only, so the lifted card keeps its shadow above and below.
                .mask { Rectangle().padding(.vertical, -24) }
        }
    }

    var body: some View {
        slidingRow
            .contentShape(card)
            .modifier(MeminaSwipeStudyAccessibility(active: studioFeedback, open: isOpen))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
            .meminaSwipeStudyTap(TapGesture().onEnded { if isOpen { settle(to: nil) } }, active: studioFeedback || style.usesT3Actions)
            .meminaSwipeStudyGesture(drag, simultaneous: studioFeedback, t3Pan: style.usesT3Actions ? t3Pan : nil)
            .onChange(of: open?.wrappedValue) { _, current in
                if current == rowID, !isOpen, !style.usesT3Actions || dragStart == nil {
                    settle(to: trailing.isEmpty ? .leading : .trailing, notify: false)
                }
                if current != rowID, isOpen || (style.usesT3Actions && dragStart != nil) {
                    if style.usesT3Actions { dragStart = nil }
                    settle(to: nil, notify: false)
                }
            }
            .sensoryFeedback(.impact(flexibility: .rigid), trigger: armed) { _, isArmed in isArmed }
            .accessibilityActions {
                ForEach(leading + trailing) { action in
                    Button(action.accessibilityTitle ?? action.title, role: action.role, action: action.handler)
                }
            }
    }

    // MARK: Tiles

    @ViewBuilder private func t3Track() -> some View {
        let track = MeminaT3SwipeTrack(x: offset, presentation: presentation) {
            t3Row(at: $0)
        }
        if separatesActions {
            track.clipped()
        } else {
            track.clipShape(card)
                .overlay {
                    if style.drawsBorder {
                        card.strokeBorder(T3LoginTheme.border).allowsHitTesting(false)
                    }
                }
        }
    }

    private func t3Row(at x: CGFloat) -> some View {
        // A closing spring may travel past zero. There is no track on an unavailable edge.
        let hasActions = x < 0 ? !trailing.isEmpty : !leading.isEmpty
        let position = hasActions ? x : 0
        return rowContent
            .frame(minHeight: t3MinimumActionHeight)
            .containerShape(card)
            .background {
                let color = background ?? style.surface
                if separatesActions {
                    card.fill(color).overlay {
                        if style.drawsBorder {
                            card.strokeBorder(T3LoginTheme.border).allowsHitTesting(false)
                        }
                    }
                } else {
                    color
                }
            }
            .overlay {
                if position != 0 {
                    Button {
                        if confirmingActionID == nil { settle(to: nil) }
                    } label: { Color.clear.contentShape(.rect) }
                        .buttonStyle(.plain).accessibilityHidden(true)
                }
            }
            .offset(x: position)
            .background(alignment: .leading) {
                if position > 0 { t3ActionPanel(leading, edge: .leading, position: position) }
            }
            .background(alignment: .trailing) {
                if position < 0 { t3ActionPanel(trailing, edge: .trailing, position: position) }
            }
    }

    @ViewBuilder
    private func tileBar(_ actions: [Action], edge: HorizontalEdge) -> some View {
        let revealed = edge == .leading ? max(offset, 0) : max(-offset, 0)
        if let first = actions.first, revealed > 0 {
            // 0 as the row starts to move, 1 once the tiles are fully revealed.
            let reveal = min(1, revealed / width(of: actions))
            // The first declared action sits at the screen edge, like `.swipeActions`.
            let ordered = edge == .leading ? actions : Array(actions.reversed())
            let room = max(revealed - style.tileGap * CGFloat(actions.count), 0)
            HStack(spacing: 0) {
                if edge == .trailing { Color.clear.frame(width: style.tileGap) }
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, action in
                    let expanded = armed && action.id == first.id
                    let tileWidth = armed ? (expanded ? room + style.tileGap * CGFloat(actions.count - 1) : 0) : room / CGFloat(actions.count)
                    Button(role: action.role) { perform(action) } label: {
                        tile(action, reveal: reveal, expanded: expanded)
                    }
                    .accessibilityIdentifier(action.id)
                    .modifier(MeminaStudioSwipeFeedback(active: studioFeedback, reduced: reduceMotion))
                    .frame(width: tileWidth)
                    .background(action.tint, in: card)
                    .clipShape(card)
                    .opacity(tileWidth < 1 ? 0 : 1)
                    if index < ordered.count - 1, !armed { Color.clear.frame(width: style.tileGap) }
                }
                if edge == .leading { Color.clear.frame(width: style.tileGap) }
            }
            .frame(width: revealed, alignment: edge == .leading ? .leading : .trailing)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: armed)
            .accessibilityHidden(true)
        }
    }

    private func t3ActionPanel(_ actions: [Action], edge: HorizontalEdge, position: CGFloat) -> some View {
        let span = width(of: actions)
        let stride = span / CGFloat(actions.count)
        let tileWidth = stride - style.tileGap
        let atLeft = edge == .leading
        let target = atLeft ? span : -span
        let available = offset == target && abs(position) >= span - 1 && dragStart == nil
        let panel = HStack(spacing: style.tileGap) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                let outsideOrder = atLeft ? index : actions.count - index - 1
                if separatesActions {
                    let extra = max(0, abs(position) - span)
                    let travel = max(0, offset * (atLeft ? 1 : -1))
                    let slot = CGFloat(outsideOrder) * stride
                    let start = slot + 3 * style.tileGap
                    let end = slot + stride
                    let progress = min(1, max(0, (travel - start) / max(1, end - start)))
                    let alpha = outsideOrder > 0 && travel > span
                        ? 1 - 0.7 * min(1, travel / overswipeLimit(span)) : progress
                    let buttonWidth = tileWidth + (outsideOrder == 0 ? extra : 0)
                    t3Button(action, reveal: 1)
                        .frame(width: buttonWidth)
                        .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.control))
                        .scaleEffect(t3Reduced ? 1 : progress)
                        .animation(t3Reduced ? nil : .spring(response: 0.5, dampingFraction: 0.7), value: progress)
                        .opacity(alpha)
                        .animation(t3Reduced ? nil : .spring(response: dragStart == nil ? 0.5 : 0.25, dampingFraction: 1), value: alpha)
                } else {
                    let insideOrder = actions.count - outsideOrder - 1
                    t3Button(action, reveal: abs(position) / stride - CGFloat(insideOrder))
                        .frame(width: tileWidth)
                        .clipped()
                }
            }
        }
        .padding(atLeft ? .trailing : .leading, style.tileGap)
        .overlay(alignment: atLeft ? .leading : .trailing) {
            // The outer color extends to the fixed contour during the spring's overtravel.
            if !separatesActions, let outer = atLeft ? actions.first : actions.last {
                Rectangle().fill(t3Fill(for: outer))
                    .frame(width: tileWidth)
                    .offset(x: atLeft ? -tileWidth : tileWidth)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        return Group {
            if separatesActions {
                // Each button grows at its resting slot while the card opens the visible strip.
                panel.mask(alignment: atLeft ? .leading : .trailing) {
                    Rectangle().frame(width: abs(position))
                }
            } else {
                panel.offset(x: position - target)
            }
        }
        .accessibilityHidden(!available)
        .allowsHitTesting(available && confirmingActionID == nil)
    }

    private func t3Button(_ action: Action, reveal: CGFloat) -> some View {
        Button(action.title, role: action.role) { performWithFeedback(action) }
            .buttonStyle(MeminaSwipeActionButtonStyle(
                icon: action.systemImage, fill: t3Fill(for: action),
                ink: action.filled ? T3LoginTheme.background : action.tint,
                minimumHeight: t3MinimumActionHeight, reveal: reveal,
                confirmsTap: confirmingActionID == action.id, reduceMotion: t3Reduced
            ))
            .accessibilityLabel(action.accessibilityTitle ?? action.title)
            .accessibilityIdentifier(action.id)
    }

    private func t3Fill(for action: Action) -> Color {
        action.filled ? action.tint : T3LoginTheme.raised
    }

    private func tile(_ action: Action, reveal: CGFloat, expanded: Bool) -> some View {
        VStack(spacing: 6) {
            MeminaPieceIcon(action.systemImage)
                .font(MeminaPieceFont.fixed(20, weight: .semibold))

                // The glyph grows in with the reveal, so a short peek shows a small icon, not a cropped one.
                .scaleEffect(reduceMotion ? 1 : 0.55 + 0.45 * reveal + (expanded ? 0.12 : 0))
            Text(action.title)
                .meminaText(.badge)
                .lineLimit(1)
                .opacity(reduceMotion ? 1 : max(0, (reveal - 0.45) / 0.55))
        }
        .foregroundStyle(style.tileInk)
        .frame(width: style.tileWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
    }

    // MARK: Gesture

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                if dragStart == nil {
                    // Only claim drags that start horizontally; vertical ones belong to the scroll view.
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragStart = offset
                    // Claiming the shared binding closes whichever row was open.
                    if let open, open.wrappedValue != rowID { open.wrappedValue = rowID }
                }
                guard let dragStart else { return }
                offset = clamp(dragStart + value.translation.width)
                let nowArmed = fullSwipeAction != nil
                if nowArmed != armed { armed = nowArmed }
            }
            .onEnded { value in
                guard let start = dragStart else { return }
                dragStart = nil
                if let action = fullSwipeAction {
                    armed = false
                    settle(to: nil)
                    action.handler()
                    return
                }
                let projected = start + value.predictedEndTranslation.width
                if projected > width(of: leading) / 2 { settle(to: .leading) }
                else if projected < -width(of: trailing) / 2 { settle(to: .trailing) }
                else { settle(to: nil) }
            }
    }

    private var t3Pan: MeminaT3SwipePan {
        MeminaT3SwipePan(canStart: { velocity in
            confirmingActionID == nil && (presentation.x.withLock { abs($0) > 0.5 }
                || (velocity < 0 ? !trailing.isEmpty : !leading.isEmpty))
        }) { state, translation, velocity in
            switch state {
            case .began:
                let presented = presentation.x.withLock { $0 }
                let start = separatesActions ? separatedDragPosition(presented, restoring: true) : presented
                dragStart = start
                if let open, open.wrappedValue != rowID { open.wrappedValue = rowID }
                trackSwipe(clamp(start + translation))
            case .changed:
                if let dragStart { trackSwipe(clamp(dragStart + translation)) }
            case .ended, .cancelled, .failed:
                guard let start = dragStart else { return }
                dragStart = nil
                let releaseVelocity = state == .ended ? velocity : 0
                if separatesActions {
                    let distance = state == .ended ? start + translation : start
                    let edge: HorizontalEdge?
                    if abs(releaseVelocity) > 50 {
                        edge = releaseVelocity < 0 && !trailing.isEmpty ? .trailing
                            : releaseVelocity > 0 && !leading.isEmpty ? .leading : nil
                    } else {
                        edge = distance < -width(of: trailing) / 2 && !trailing.isEmpty ? .trailing
                            : distance > width(of: leading) / 2 && !leading.isEmpty ? .leading : nil
                    }
                    settle(to: edge, velocity: releaseVelocity)
                    return
                }
                let projection = state == .ended ? start + translation + releaseVelocity * 0.12 : start
                let trailingSpan = width(of: trailing)
                let leadingSpan = width(of: leading)
                let threshold: (CGFloat, CGFloat) -> CGFloat = { offset, span in
                    offset > span / 2 ? max(span - 44, span / 2) : min(44, span / 2)
                }
                if trailingSpan > 0 && projection < -threshold(-start, trailingSpan) {
                    settle(to: .trailing, velocity: releaseVelocity)
                } else if leadingSpan > 0 && projection > threshold(start, leadingSpan) {
                    settle(to: .leading, velocity: releaseVelocity)
                } else {
                    settle(to: nil, velocity: releaseVelocity)
                }
            default:
                break
            }
        }
    }

    private func clamp(_ x: CGFloat) -> CGFloat {
        if style.usesT3Actions {
            let span = width(of: x < 0 ? trailing : leading)
            guard span > 0 else { return 0 }
            if separatesActions { return separatedDragPosition(x) }
            let distance = abs(x)
            let excess = max(0, distance - span)
            let damped = min(distance, span) + (t3Reduced ? 0 : 12 * excess / (48 + excess))
            return x < 0 ? -damped : damped
        }
        if x > 0 { return leading.isEmpty ? rubberBand(x) : x }
        if x < 0 { return trailing.isEmpty ? -rubberBand(-x) : x }
        return 0
    }

    private func overswipeLimit(_ span: CGFloat) -> CGFloat {
        max(span, rowWidth - 29)
    }

    private func separatedDragPosition(_ x: CGFloat, restoring: Bool = false) -> CGFloat {
        let span = width(of: x < 0 ? trailing : leading)
        let limit = overswipeLimit(span)
        let distance = abs(x)
        guard distance > limit else { return x }
        let exponent = restoring ? 1 / 0.7 : 0.7
        let resisted = limit + pow(distance - limit, exponent)
        let available = restoring ? resisted : min(resisted, max(span, rowWidth))
        return x < 0 ? -available : available
    }

    /// Eases the drag toward a 40pt limit when there is nothing to reveal.
    private func rubberBand(_ x: CGFloat) -> CGFloat { 40 * (1 - 1 / (1 + x / 40)) }

    private func width(of actions: [Action]) -> CGFloat {
        guard !actions.isEmpty else { return 0 }
        let count = CGFloat(actions.count)
        guard style.usesT3Actions else { return (style.tileWidth + style.tileGap) * count }
        // All tiles share a stride. Allow 4 pt of breathing room per side when space permits.
        let labelWidth = actions.map(\.labelWidth).max() ?? 0
        let tile = max(style.tileWidth, (labelWidth + 8) * (t3ActionHeight / 52))
        let preferred = (tile + style.tileGap) * count
        let available = rowWidth > 0 ? rowWidth - 44 : preferred
        return max((44 + style.tileGap) * count, min(preferred, available))
    }

    private func trackSwipe(_ value: CGFloat) {
        presentation.x.withLock { $0 = value }
        withTransaction(Transaction(animation: nil)) { offset = value }
    }

    /// The action a full swipe would fire, once the drag passes 60% of the row.
    private var fullSwipeAction: Action? {
        let threshold = max(rowWidth * 0.6, style.tileWidth * 2)
        if offset > threshold { return leading.first }
        if offset < -threshold { return trailing.first }
        return nil
    }

    private func settle(to edge: HorizontalEdge?, velocity: CGFloat = 0, notify: Bool = true) {
        let target: CGFloat = switch edge {
        case .leading: width(of: leading)
        case .trailing: -width(of: trailing)
        case nil: 0
        }
        if style.usesT3Actions {
            if t3Reduced { trackSwipe(target) }
            else {
                // SwiftUI takes velocity in units of the remaining travel, rather than points per second.
                let remaining = target - presentation.x.withLock { $0 }
                let initial = abs(remaining) < 1 ? 0 : min(6, max(0, velocity / remaining))
                // Settle at zero without exposing the actions on the opposite edge.
                let spring = target == 0 ? Spring(duration: MeminaMotion.swipe.duration, bounce: 0) : MeminaMotion.swipe
                withAnimation(.interpolatingSpring(spring, initialVelocity: Double(initial))) {
                    offset = target
                }
            }
        } else {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.18)) { offset = target }
        }
        guard notify, let open else { return }
        if target == 0, open.wrappedValue == rowID { open.wrappedValue = nil }
        if target != 0, open.wrappedValue != rowID { open.wrappedValue = rowID }
    }

    private func perform(_ action: Action) {
        settle(to: nil)
        action.handler()
    }

    private func performWithFeedback(_ action: Action) {
        guard confirmingActionID == nil else { return }
        if t3Reduced {
            perform(action)
            return
        }
        confirmingActionID = action.id
        Task { @MainActor in
            // Keep quick taps visible for one short beat before the confirmed action closes the panel.
            try? await Task.sleep(for: .milliseconds(120))
            confirmingActionID = nil
            perform(action)
        }
    }
}

/// Records the rendered position so a new pan can grab a card during spring settling.
nonisolated final class MeminaSwipePresentation: Sendable {
    let x = Mutex<CGFloat>(0)
}

/// The card, colors and labels all use the same interpolated frame position.
struct MeminaT3SwipeTrack<Content: View>: View, Animatable {
    var x: CGFloat
    let presentation: MeminaSwipePresentation?
    @ViewBuilder let render: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { x }
        set {
            x = newValue
            presentation?.x.withLock { $0 = newValue }
        }
    }

    var body: some View {
        render(x).transaction { $0.animation = nil }
    }
}

/// Look of a `MeminaSwipeActionRow`. Start from `.standard` and change what you need.
struct MeminaSwipeActionRowStyle: Sendable {
    /// Row card fill. Adapts to light and dark.
    var surface: Color = MDSTheme.adaptive(\.surface)
    /// Ink for tile glyphs and labels. Dark, so it reads on every light block.
    var tileInk: Color = MDSTheme.adaptive(\.onAccent)
    /// Corner radius of the card and the tiles.
    var cornerRadius: CGFloat = 26
    /// Width of one revealed tile.
    var tileWidth: CGFloat = 78
    /// Gap between the card and the tiles, and between tiles.
    var tileGap: CGFloat = 6
    var usesT3Actions = false
    var exposesChildControls = false
    var drawsBorder = true

    init() {}

    /// The house palette: white or charcoal cards, 26pt radius, blocks with dark ink.
    static let standard = MeminaSwipeActionRowStyle()

    /// T3 swipe actions share a contour and require a separate tap to run.
    static let t3: Self = {
        var style = Self()
        style.surface = T3LoginTheme.surface
        style.cornerRadius = MeminaMobileCorners.container
        style.tileWidth = 68
        style.tileGap = 0
        style.usesT3Actions = true
        return style
    }()

    static let t3Separated: Self = {
        var style = Self.t3
        style.tileGap = Self.standard.tileGap
        return style
    }()

    static let t3LibraryCard: Self = {
        var style = Self.t3Separated
        style.cornerRadius = MeminaMobileCorners.largeContainer
        style.exposesChildControls = true
        return style
    }()

    static let t3ListRow: Self = {
        var style = Self.t3Separated
        style.surface = T3LoginTheme.background
        style.cornerRadius = MeminaMobileCorners.control
        style.exposesChildControls = true
        style.drawsBorder = false
        return style
    }()
}

/// Tiles dip slightly under the finger.
private struct TilePress: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// Opt-in only in the new workbench; existing rows retain their reviewed gesture style.
private struct MeminaStudioSwipeFeedback: ViewModifier {
    let active: Bool
    let reduced: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if active { content.buttonStyle(MeminaStudioGestureFeedbackStyle()) }
        else { content.buttonStyle(TilePress(reduceMotion: reduced)) }
    }
}

/// Cancels the card's tap only after a horizontal pan is recognized. Vertical pans remain available to the scroll view.
struct MeminaT3SwipePan: UIGestureRecognizerRepresentable {
    let canStart: (CGFloat) -> Bool
    let onPan: (UIGestureRecognizer.State, CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.canStart = canStart
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        onPan(recognizer.state, recognizer.translation(in: nil).x, recognizer.velocity(in: nil).x)
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canStart: (CGFloat) -> Bool = { _ in false }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return abs(velocity.x) > abs(velocity.y) && canStart(velocity.x)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer.view is UIScrollView
        }
    }
}

private extension View {
    @ViewBuilder func meminaSwipeStudyTap<G: Gesture>(_ tap: G, active: Bool) -> some View {
        if active { self }
        else { simultaneousGesture(tap) }
    }
    @ViewBuilder func meminaSwipeStudyGesture<G: Gesture>(_ drag: G, simultaneous: Bool, t3Pan: MeminaT3SwipePan?) -> some View {
        if let t3Pan { gesture(t3Pan) }
        else if simultaneous { simultaneousGesture(drag) }
        else { gesture(drag) }
    }
}
private struct MeminaSwipeStudyAccessibility: ViewModifier {
    let active: Bool
    let open: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if active { content.accessibilityValue(open ? "Actions shown" : "Actions hidden") }
        else { content }
    }
}
