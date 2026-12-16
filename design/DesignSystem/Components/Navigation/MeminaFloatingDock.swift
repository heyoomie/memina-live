// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Floating Dock
// description: "A floating dock on a solid surface where the selected item becomes a color block with its label, a drag across the dock lifts each item under the finger with a name bubble and commits on release, badges count in a signal pill, and the whole dock tucks away on scroll."
// category: navigation
// version: "2.0.0"
// pro: lens-tab-bar
// minIOSVersion: "17.0"
// tags: [tab bar, dock, navigation, gesture, badge]

import SwiftUI

/// Floating bottom dock of 4–5 icon items with a solid block selection and a scrub-to-pick gesture.
/// - Parameters:
///   - items: Dock items in order. Four or five work best.
///   - selection: Index of the selected item.
///   - tint: Fill of the selected item's block. Defaults to the style's indicator, a butter block.
///   - scrollProgress: 0 keeps the dock in place, 1 tucks it below the screen. Feed it a value derived from scroll direction to hide the dock while scrolling down.
///   - style: Surface, indicator, ink, and badge colors. Defaults to `.standard`, the house palette.
struct MeminaFloatingDock: View {
    /// One dock item.
    struct Item: Identifiable {
        let id: String
        let title: String
        let systemImage: String
        let badge: Int?
        let accessibilityDetail: String?

        init(_ title: String, systemImage: String, badge: Int? = nil, id: String? = nil, accessibilityDetail: String? = nil) {
            self.id = id ?? title
            self.title = title
            self.systemImage = systemImage
            self.badge = badge
            self.accessibilityDetail = accessibilityDetail
        }
    }

    /// Colors for the dock, built from the Free house palette.
    struct Style: Sendable {
        /// Solid capsule behind the items.
        var surface: Color
        /// Block behind the selected item.
        var indicator: Color
        /// Icon and label color on the indicator.
        var selectedInk: Color
        /// Icon color for unselected items.
        var inactive: Color
        /// Badge pill fill; badge text uses `selectedInk`.
        var badge: Color
        /// Uses Liquid Glass on iOS 26 (and a material before it) instead of the solid surface.
        var usesGlass: Bool
        /// Nil preserves the capsule used by existing docks.
        var selectionCornerRadius: CGFloat?
        /// Draws the selected block with the MDS Glow material instead of the flat indicator.
        var glowSelection = false

        init(surface: Color, indicator: Color, selectedInk: Color, inactive: Color, badge: Color, usesGlass: Bool = false, selectionCornerRadius: CGFloat? = nil, glowSelection: Bool = false) {
            self.glowSelection = glowSelection
            self.surface = surface
            self.indicator = indicator
            self.selectedInk = selectedInk
            self.inactive = inactive
            self.badge = badge
            self.usesGlass = usesGlass
            self.selectionCornerRadius = selectionCornerRadius
        }

        /// White or charcoal surface, butter indicator, ink selection, signal badges.
        static var standard: Style { Style(
            surface: MDSTheme.adaptive(\.surface),
            indicator: MeminaPieceTheme.ice,
            selectedInk: MDSTheme.adaptive(\.onAccent),
            inactive: MDSTheme.adaptive(\.secondary),
            badge: MeminaPieceTheme.ice
        ) }
    }

    enum LayoutStyle { case regular, navigation, icons }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(MeminaGlyphStreams.self) private var streams: MeminaGlyphStreams?
    @Binding private var selection: Int
    @State private var frames: [Int: CGRect] = [:]
    @State private var touchFrames: [Int: CGRect] = [:]
    @State private var scrubbing: Int? = nil
    @State private var pressed: Int? = nil
    @State private var nativePressed: Int? = nil
    @State private var touchOrigin: CGPoint = .zero
    @State private var tracking = false

    private let items: [Item]
    private let tint: Color
    private let scrollProgress: CGFloat
    private let style: Style
    private let layout: LayoutStyle
    private let identifierPrefix: String
    private let navigationSelectionWidth: CGFloat?
    private let allowsScrubbing: Bool
    private let compactNavigation: Bool
    private let navigationItemSpacing: CGFloat

    init(items: [Item], selection: Binding<Int>, tint: Color? = nil, scrollProgress: CGFloat = 0, style: Style = .standard, layout: LayoutStyle = .regular, identifierPrefix: String = "floating-dock", navigationSelectionWidth: CGFloat? = nil, allowsScrubbing: Bool = true, compactNavigation: Bool = false, navigationItemSpacing: CGFloat = 2) {
        self.items = items
        self._selection = selection
        self.tint = tint ?? style.indicator
        self.scrollProgress = scrollProgress
        self.style = style
        self.layout = layout
        self.identifierPrefix = identifierPrefix
        self.navigationSelectionWidth = navigationSelectionWidth
        self.allowsScrubbing = allowsScrubbing
        self.compactNavigation = compactNavigation
        self.navigationItemSpacing = navigationItemSpacing
    }

    private var spring: Animation? { reduceMotion ? nil : MeminaDockMotion.selection }

    private var itemSpacing: CGFloat { layout == .navigation ? navigationItemSpacing : 2 }

    var body: some View {
        HStack(spacing: itemSpacing) {
            ForEach(items.indices, id: \.self) { index in
                Button { selection = index } label: {
                    item(at: index, activeInk: false)
                }
                    .buttonStyle(DockPressObserver { down in
                        guard compactNavigation else { return }
                        if down { nativePressed = index }
                        else if nativePressed == index { nativePressed = nil }
                    })
                    .id(items[index].id)
                    .frame(maxWidth: layout == .icons ? .infinity : nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("\(identifierPrefix)-\(items[index].id)")
                    .accessibilityLabel(items[index].title)
                    .accessibilityValue(items[index].accessibilityDetail ?? items[index].badge.map { String(memina: "\($0) new") } ?? "")
                    .accessibilityAddTraits(index == selection ? .isSelected : [])
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("floatingDock")) } action: { frames[index] = $0 }
                    .onGeometryChange(for: CGPoint.self) { proxy in
                        let frame = proxy.frame(in: .global)
                        return CGPoint(x: frame.midX, y: frame.midY)
                    } action: { streams?.targets[items[index].id] = $0 }
                    .zIndex(scrubbing == index ? 1 : 0)
                    .accessibilityAction { selection = index }
            }
        }
        .background {
            if style.glowSelection { selectionGlow } else { selectionMask.foregroundStyle(tint) }
        }
        .overlay {
            if compactNavigation {
                // Root glyphs have one animated layout. Move the two ink colors
                // beneath its alpha mask, so a second label cannot trail behind.
                Rectangle().fill(style.inactive)
                    .overlay { selectionMask.foregroundStyle(style.selectedInk) }
                    .mask(inkItems)
                    .allowsHitTesting(false).accessibilityHidden(true)
            } else {
                inkItems.mask(selectionMask)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .padding(compactNavigation && layout != .regular ? 2 : 6)
        .coordinateSpace(.named("floatingDock"))
        .background { surface }
        .contentShape(Capsule())
        .overlay {
            if layout == .regular {
                MeminaPressSurface(enabled: isEnabled && scrollProgress < 0.5, margin: 12, onEvent: trackTouch)
                    .accessibilityHidden(true)
            }
        }
        // Navigation lives inside an adaptive layout and survives modal presentation.
        // Native SwiftUI hit testing prevents an inactive UIKit overlay from stealing the orb's touch.
        .highPriorityGesture(navigationScrub, including: !allowsScrubbing ? .subviews : layout == .regular ? .subviews : .all)
        .onDisappear { clearTouch() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { clearTouch() } }
        .onChange(of: isEnabled) { _, enabled in if !enabled { clearTouch() } }
        .onChange(of: scrollProgress) { _, progress in if progress >= 0.5 { clearTouch() } }
        .animation(spring, value: selection)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.28, bounce: 0.35), value: scrubbing)
        .animation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0.2), value: pressed)
        .padding(.horizontal, layout == .regular ? 24 : 0)
        .offset(y: scrollProgress * 120)
        .opacity(Double(1 - scrollProgress))
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.1), value: scrollProgress)
        .sensoryFeedback(.selection, trigger: scrubbing) { _, new in new != nil }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(scrollProgress > 0.5)
    }

    private var inkItems: some View {
        HStack(spacing: itemSpacing) {
            ForEach(items.indices, id: \.self) { index in
                item(at: index, activeInk: true)
                    .frame(maxWidth: layout == .icons ? .infinity : nil)
            }
        }
    }

    @ViewBuilder
    private func item(at index: Int, activeInk: Bool) -> some View {
        let content = DockItem(item: items[index], selected: index == selection,
                 hovered: scrubbing == index, pressed: pressed == index,
                 tint: tint, style: style, layout: layout,
                 navigationSelectionWidth: navigationSelectionWidth, compactNavigation: compactNavigation, activeInk: activeInk)
        if compactNavigation && activeInk {
            // Animate the single visible glyph mask; the native hit area stays stationary.
            MeminaButtonGestureFeedbackStyle().feedback(content,
                pressed: nativePressed == index || pressed == index || scrubbing == index)
        } else {
            content
        }
    }

    private func selectionFrame(in size: CGSize) -> (x: CGFloat, width: CGFloat) {
        let inactive: CGFloat = layout == .regular ? 48 : 44
        let gaps = CGFloat(max(0, items.count - 1)) * itemSpacing
        let width = layout == .icons
            ? max(0, (size.width - gaps) / CGFloat(max(1, items.count)))
            : max(inactive, size.width - CGFloat(max(0, items.count - 1)) * inactive - gaps)
        return (CGFloat(selection) * ((layout == .icons ? width : inactive) + itemSpacing), width)
    }

    private var selectionMask: some View {
        GeometryReader { geometry in
            let frame = selectionFrame(in: geometry.size)
            MeminaDockCapsule(x: frame.x, width: frame.width, cornerRadius: style.selectionCornerRadius).fill()
        }.allowsHitTesting(false)
    }

    // The Glow keeps its highlights on the block's own edges while it travels with the selection.
    private var selectionGlow: some View {
        GeometryReader { geometry in
            let frame = selectionFrame(in: geometry.size)
            MDSGlow(radius: min(style.selectionCornerRadius ?? geometry.size.height / 2, geometry.size.height / 2))
                .frame(width: frame.width, height: geometry.size.height)
                .offset(x: frame.x)
        }.allowsHitTesting(false)
    }

    // MARK: Surface

    @ViewBuilder
    private var surface: some View {
        if style.usesGlass, !reduceTransparency, #available(iOS 26, *) {
            Color.clear.glassEffect(.regular, in: .capsule)
        } else if style.usesGlass, !reduceTransparency {
            Capsule().fill(.regularMaterial)
                .shadow(color: .black.opacity(0.14), radius: 24, y: 10)
        } else {
            // Solid surface with a tight contact shadow and a wide ambient one; no hairline.
            Capsule()
                .fill(style.surface)
                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                .shadow(color: .black.opacity(0.16), radius: 26, y: 12)
        }
    }

    // MARK: Scrub

    private var navigationScrub: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("floatingDock"))
            .onChanged { value in
                guard allowsScrubbing, layout != .regular, isEnabled, scrollProgress < 0.5 else { return }
                if !tracking { trackTouch(.began(value.startLocation, .zero)) }
                trackTouch(.moved(value.translation))
            }
            .onEnded { value in
                guard tracking else { return }
                let height = frames.values.map(\.maxY).max() ?? 64
                if value.location.y < -12 || value.location.y > height + 12 {
                    trackTouch(.cancelled)
                } else {
                    // A drag ending outside every item cancels rather than retaining the initial tab.
                    scrubbing = index(at: value.location)
                    pressed = nil
                    trackTouch(.released)
                }
            }
    }

    /// Fixed input geometry: only release commits, so hovering never rebuilds a page.
    private func trackTouch(_ event: MeminaPressSurface.Event) {
        switch event {
        case let .began(point, _):
            touchOrigin = point
            touchFrames = frames
            tracking = true
            pressed = index(at: point)
        case let .moved(translation):
            guard tracking else { return }
            let point = CGPoint(x: touchOrigin.x + translation.width, y: touchOrigin.y + translation.height)
            if abs(translation.width) > 8 || abs(translation.height) > 8 || scrubbing != nil {
                pressed = nil
                scrubbing = index(at: point)
            }
        case .released:
            let destination = scrubbing ?? pressed
            clearTouch()
            if isEnabled, let destination { selection = destination }
        case .cancelled:
            clearTouch()
        }
    }

    private func index(at point: CGPoint) -> Int? {
        (tracking ? touchFrames : frames).first(where: { $0.value.minX...$0.value.maxX ~= point.x })?.key
    }

    private func clearTouch() { tracking = false; scrubbing = nil; pressed = nil; nativePressed = nil }

    /// Observes native tracking without replacing tap or the dock's drag cancellation.
    private struct DockPressObserver: ButtonStyle {
        let changed: (Bool) -> Void
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .onChange(of: configuration.isPressed) { _, down in changed(down) }
        }
    }

    // MARK: Item

    private struct DockItem: View {
        let item: Item
        let selected: Bool
        let hovered: Bool
        let pressed: Bool
        let tint: Color
        let style: Style
        let layout: LayoutStyle
        let navigationSelectionWidth: CGFloat?
        let compactNavigation: Bool
        let activeInk: Bool
        @Environment(\.meminaPieceReduceMotion) private var reduceMotion

        var body: some View {
            HStack(spacing: selected ? (compactNavigation ? 6 : 7) : 0) {
                MeminaPieceIcon(item.systemImage, size: 20, scales: layout == .regular)
                    .overlay(alignment: .topTrailing) { if !selected { badge } }
                if layout != .icons {
                    Text(item.title)
                        .font(layout == .regular ? MeminaPieceFont.subheadline.weight(.bold)
                              : .custom("Sora-SemiBold", size: 14, relativeTo: .subheadline))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: selected ? nil : 0, alignment: .leading)
                        .opacity(selected ? 1 : 0)
                        .clipped()
                    if selected, let count = item.badge, count > 0 {
                        // On the block the count sits inline as an ink pill instead of covering the label.
                        Text(count > 99 ? "99+" : "\(count)")
                            .font(MeminaPieceFont.fixed(11, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(count)))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(style.selectedInk, in: Capsule())
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            // Compact root Buttons keep their native hit areas and accessibility;
            // the shared glyph mask above is their only visible ink.
            .foregroundStyle(compactNavigation && !activeInk ? Color.clear
                             : activeInk ? style.selectedInk : style.inactive)
            .padding(.horizontal, selected && layout != .icons ? (layout == .regular ? 18 : compactNavigation ? 10 : 7) : 12)
            .frame(minWidth: layout == .regular ? 48 : 44, maxWidth: layout == .icons ? .infinity : nil, minHeight: layout == .regular ? 48 : compactNavigation ? 44 : 52)
            .frame(width: layout == .navigation ? (selected ? navigationSelectionWidth : 44) : nil)
            .clipped()
            .contentShape(.rect)
            .scaleEffect(reduceMotion || compactNavigation ? 1 : pressed ? 0.92 : hovered && !selected && layout == .regular ? 1.14 : 1)
            .offset(y: hovered && !reduceMotion && layout == .regular ? -5 : 0)
            .overlay(alignment: .top) {
                if hovered && layout == .regular {
                    Text(item.title)
                        .font(MeminaPieceFont.footnote.weight(.bold))
                        .foregroundStyle(style.selectedInk)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(style.indicator, in: Capsule())
                        .offset(y: -50)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
        }

        @ViewBuilder
        private var badge: some View {
            if let count = item.badge, count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(MeminaPieceFont.fixed(11, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(style.selectedInk)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(style.badge, in: Capsule())
                    // A ring in the dock's surface color cuts the pill out of the icon.
                    .background(style.surface, in: Capsule().inset(by: -2))
                    .offset(x: 11, y: -9)
                    .transition(.scale.combined(with: .opacity))
                    .animation(.snappy(duration: 0.25), value: count)
            }
        }
    }
}
