// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Glass Segments
// description: "A segmented control whose glass indicator you can grab and drag: it lifts under the finger, rubber-bands past the ends, stretches with velocity and settles with a spring, while the label ink flips exactly under its edge; tap still works."
// category: glass
// minIOSVersion: "17.0"
// version: "2.0.0"
// pro: lens-tab-bar
// tags: [segmented, picker, glass, drag, haptics]

import SwiftUI

/// Visual tuning for `MeminaGlassSegments`. `standard` is a solid track with a glass indicator; set `indicatorTint` for a color block indicator.
struct MeminaGlassSegmentsStyle: Sendable {
    /// Track fill behind the segments.
    var track: Color
    /// Label color outside the indicator.
    var ink: Color
    /// Label color under the indicator. It is masked to the indicator's shape, so it flips mid-drag.
    var selectedInk: Color
    /// Indicator fill. `nil` uses `indicatorSurface`; a color draws a solid block. On iOS 26 the fill sits under clear Liquid Glass.
    var indicatorTint: Color?
    /// Raised indicator fill when `indicatorTint` is `nil`.
    var indicatorSurface: Color
    /// Label font.
    var font: Font
    /// Opacity of the control while disabled with `.disabled(true)`.
    var disabledOpacity: Double

    init(
        track: Color = MDSTheme.adaptive(\.surface2),
        ink: Color = MDSTheme.adaptive(\.secondary),
        selectedInk: Color = MDSTheme.adaptive(\.text),
        indicatorTint: Color? = nil,
        indicatorSurface: Color = MDSTheme.adaptive(\.surface2).mix(with: MDSTheme.adaptive(\.text), by: 0.12),
        font: Font = MeminaPieceFont.subheadline.weight(.semibold),
        disabledOpacity: Double = 0.45
    ) {
        self.track = track
        self.ink = ink
        self.selectedInk = selectedInk
        self.indicatorTint = indicatorTint
        self.indicatorSurface = indicatorSurface
        self.font = font
        self.disabledOpacity = disabledOpacity
    }

    static let standard = MeminaGlassSegmentsStyle()

    /// A block indicator in `fill` with dark ink under it.
    static func block(_ fill: Color) -> MeminaGlassSegmentsStyle {
        MeminaGlassSegmentsStyle(selectedInk: MDSTheme.adaptive(\.onAccent), indicatorTint: fill)
    }
}

/// Segmented control over any `Hashable` option type with a draggable indicator.
/// - Parameters:
///   - options: Segments in display order.
///   - selection: Bound selected option. Changing it externally slides the indicator.
///   - height: Height of the segment row, excluding the 3pt track inset. Scales with Dynamic Type.
///   - label: Display text for an option.
///   - systemImage: Optional Tabler icon for an option, shown before its label.
///   - style: Track, label inks, indicator fill and font. `MeminaGlassSegmentsStyle.block(_:)` makes a color block indicator.
struct MeminaGlassSegments<Option: Hashable>: View {
    typealias Style = MeminaGlassSegmentsStyle

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .subheadline) private var typeScale: CGFloat = 1
    @Binding private var selection: Option
    @State private var displayedIndex: Int
    @State private var dragCenter: CGFloat?
    @State private var grabOffset: CGFloat = 0
    @State private var dragging = false
    @State private var touching = false
    @State private var hoverIndex: Int?
    @State private var stretch: CGFloat = 0
    @State private var crossings = 0

    private let options: [Option]
    private let height: CGFloat
    private let label: (Option) -> String
    private let systemImage: ((Option) -> String?)?
    private let style: Style

    init(options: [Option], selection: Binding<Option>, height: CGFloat = 40, style: Style = .standard, label: @escaping (Option) -> String, systemImage: ((Option) -> String?)? = nil) {
        self.options = options.isEmpty ? [selection.wrappedValue] : options
        self._selection = selection
        self.height = height
        self.label = label
        self.systemImage = systemImage
        self.style = style
        self._displayedIndex = State(initialValue: options.firstIndex(of: selection.wrappedValue) ?? 0)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let segmentWidth = width / CGFloat(max(options.count, 1))
            let center = dragCenter ?? (CGFloat(displayedIndex) + 0.5) * segmentWidth
            ZStack(alignment: .leading) {
                indicator
                    .frame(width: segmentWidth, height: proxy.size.height)
                    .scaleEffect(x: 1 + stretch, y: 1 - stretch * 0.35)
                    .scaleEffect(dragging && !reduceMotion ? 1.04 : 1)
                    .shadow(color: .black.opacity(dragging ? 0.2 : 0.08), radius: dragging ? 10 : 3, y: dragging ? 5 : 1)
                    .offset(x: center - segmentWidth / 2)
                    .animation(.spring(duration: 0.25, bounce: 0.2), value: dragging)
                labels(segmentWidth: segmentWidth, height: proxy.size.height, color: style.ink, accessible: true)
                // The same row in the selected ink, cut to the indicator, so the color hands over under its edge.
                labels(segmentWidth: segmentWidth, height: proxy.size.height, color: style.selectedInk, accessible: false)
                    .mask(alignment: .topLeading) {
                        Capsule()
                            .frame(width: segmentWidth, height: proxy.size.height)
                            .scaleEffect(x: 1 + stretch, y: 1 - stretch * 0.35)
                            .scaleEffect(dragging && !reduceMotion ? 1.04 : 1)
                            .offset(x: center - segmentWidth / 2)
                            .animation(.spring(duration: 0.25, bounce: 0.2), value: dragging)
                    }
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
            .gesture(drag(segmentWidth: segmentWidth, width: width), including: isEnabled ? .all : .none)
        }
        .frame(height: height * min(typeScale, 1.5))
        .padding(3)
        .background(style.track, in: .capsule)
        .opacity(isEnabled ? 1 : style.disabledOpacity)
        .animation(.smooth(duration: 0.25), value: isEnabled)
        .sensoryFeedback(.selection, trigger: crossings)
        .onChange(of: selection) { _, new in
            guard let index = options.firstIndex(of: new), index != displayedIndex else { return }
            withAnimation(reduceMotion ? .smooth(duration: 0.2) : .snappy(duration: 0.32)) { displayedIndex = index }
        }
        .accessibilityElement(children: .contain)
    }

    private func labels(segmentWidth: CGFloat, height: CGFloat, color: Color, accessible: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                segmentLabel(options[index])
                    .font(style.font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 8)
                    .frame(width: segmentWidth, height: height)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(index == displayedIndex ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(index) }
                    .accessibilityHidden(!accessible)
            }
        }
    }

    @ViewBuilder private func segmentLabel(_ option: Option) -> some View {
        if let image = systemImage.flatMap({ $0(option) }) {
            MeminaPieceLabel(label(option), icon: image)
        } else {
            Text(label(option))
        }
    }

    @ViewBuilder private var indicator: some View {
        if #available(iOS 26, *), !reduceTransparency {
            // A solid fill under clear glass: the indicator reads on any track in both appearances and still lenses the edge.
            Capsule()
                .fill(style.indicatorTint ?? style.indicatorSurface)
                .glassEffect(.clear, in: .capsule)
        } else {
            Capsule().fill(style.indicatorTint ?? style.indicatorSurface)
        }
    }

    // MARK: Interaction

    /// A touch that starts on the indicator drags it; a touch elsewhere is a tap on that segment.
    private func drag(segmentWidth: CGFloat, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !touching {
                    touching = true
                    let resting = (CGFloat(displayedIndex) + 0.5) * segmentWidth
                    dragging = abs(value.startLocation.x - resting) <= segmentWidth / 2
                    grabOffset = value.startLocation.x - resting
                    hoverIndex = displayedIndex
                    if dragging { dragCenter = resting }
                }
                guard dragging else { return }
                let raw = value.location.x - grabOffset
                let banded = rubberBand(raw, lower: segmentWidth / 2, upper: width - segmentWidth / 2, limit: segmentWidth)
                let velocityStretch = reduceMotion ? 0 : min(abs(value.velocity.width) / 4000, 0.12)
                withAnimation(.interactiveSpring(duration: 0.15)) {
                    dragCenter = banded
                    stretch = velocityStretch
                }
                let nearest = clampIndex(Int(banded / segmentWidth))
                if nearest != hoverIndex {
                    hoverIndex = nearest
                    crossings += 1
                }
            }
            .onEnded { value in
                defer { touching = false; dragging = false; hoverIndex = nil }
                if dragging {
                    // Commit to where the flick would land, not just where the finger let go.
                    let projected = value.predictedEndLocation.x - grabOffset
                    let index = clampIndex(Int(projected / segmentWidth))
                    if index != hoverIndex { crossings += 1 }
                    withAnimation(.spring(duration: 0.45, bounce: 0.3)) {
                        displayedIndex = index
                        selection = options[index]
                        dragCenter = nil
                        stretch = 0
                    }
                } else if abs(value.translation.width) < 10, abs(value.translation.height) < 10 {
                    select(clampIndex(Int(value.location.x / segmentWidth)))
                }
            }
    }

    private func select(_ index: Int) {
        guard index != displayedIndex else { return }
        crossings += 1
        withAnimation(reduceMotion ? .smooth(duration: 0.2) : .snappy(duration: 0.32)) {
            displayedIndex = index
            selection = options[index]
        }
    }

    private func clampIndex(_ index: Int) -> Int { min(max(index, 0), options.count - 1) }

    /// Past either end the indicator keeps moving with diminishing returns, never more than `limit` beyond.
    private func rubberBand(_ x: CGFloat, lower: CGFloat, upper: CGFloat, limit: CGFloat) -> CGFloat {
        func band(_ distance: CGFloat) -> CGFloat { (1 - 1 / (distance * 0.55 / limit + 1)) * limit }
        if x < lower { return lower - band(lower - x) }
        if x > upper { return upper + band(x - upper) }
        return x
    }
}

