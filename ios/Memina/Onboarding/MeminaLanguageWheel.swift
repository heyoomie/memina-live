import SwiftUI

/// A circular language wheel with native scroll snapping.
struct MeminaLanguageWheel: View {
    private let choices = MeminaAppLanguage.allCases
    @Binding var selection: MeminaAppLanguage
    let onPreview: (MeminaAppLanguage) -> Void
    @State private var position: ScrollPosition
    @State private var centeredRow: Int
    @State private var trackingDrag = false
    @State private var pendingTap = false
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 56
    nonisolated private enum Space: Hashable, Sendable { case viewport }
    // Reserve room for momentum or interrupted flings before recentering at rest.
    private static let middleCycle = 32
    private var wheelRowHeight: CGFloat { max(52, rowHeight) }
    private var rowCount: Int { choices.count * (Self.middleCycle * 2 + 1) }
    private var motion: Animation? { reduced ? nil : .smooth(duration: 0.32) }

    init(selection: Binding<MeminaAppLanguage>, onPreview: @escaping (MeminaAppLanguage) -> Void) {
        _selection = selection
        self.onPreview = onPreview
        let row = Self.middleCycle * choices.count + (choices.firstIndex(of: selection.wrappedValue) ?? 0)
        _position = State(initialValue: ScrollPosition(id: row, anchor: .center))
        _centeredRow = State(initialValue: row)
    }

    var body: some View {
        GeometryReader { available in
            if voiceOver || typeSize.isAccessibilitySize || choices.count < 2 || available.size.height < wheelRowHeight * 2 {
                ScrollView { accessibleChoices.padding(.vertical, 16) }
                    .scrollIndicators(.hidden)
            } else {
                wheel(viewport: min(available.size.height, wheelRowHeight * 5))
                    .frame(maxHeight: .infinity)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func wheel(viewport: CGFloat) -> some View {
        let rowHeight = wheelRowHeight
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<rowCount, id: \.self) { row in
                    button(choices[row % choices.count], row: row, viewport: viewport)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.vertical, (viewport - rowHeight) / 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never, anchor: .center))
        .scrollPosition($position, anchor: .center)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("setup-language-wheel")
        .defaultScrollAnchor(.top, for: .alignment)
        .frame(height: viewport)
        .coordinateSpace(.named(Space.viewport))
        .onScrollGeometryChange(for: Int.self) { geometry in
            Self.centeredIndex(in: geometry, rowHeight: rowHeight)
        } action: { _, index in
            updateCenter(to: index)
        }
        .onScrollPhaseChange { _, phase, context in
            if phase == .interacting {
                trackingDrag = true
                pendingTap = false
            } else if phase == .idle {
                updateCenter(to: Self.centeredIndex(in: context.geometry, rowHeight: rowHeight))
                if trackingDrag || pendingTap { commit(choices[centeredRow % choices.count]) }
                trackingDrag = false
                pendingTap = false
                recenterIfNeeded()
            }
        }
        .onAppear {
            centeredRow = Self.middleCycle * choices.count + (choices.firstIndex(of: selection) ?? 0)
            position.scrollTo(id: centeredRow, anchor: .center)
        }
    }

    nonisolated private static func centeredIndex(in geometry: ScrollGeometry, rowHeight: CGFloat) -> Int {
        Int(((geometry.contentOffset.y + geometry.contentInsets.top) / rowHeight).rounded())
    }

    private func updateCenter(to index: Int) {
        centeredRow = min(max(0, index), rowCount - 1)
        if trackingDrag { onPreview(choices[centeredRow % choices.count]) }
    }

    private func commit(_ choice: MeminaAppLanguage) {
        if choice != selection { selection = choice }
        onPreview(choice)
    }

    private func recenterIfNeeded() {
        let cycle = centeredRow / choices.count
        let index = centeredRow % choices.count
        guard abs(cycle - Self.middleCycle) > 1, choices[index] == selection else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            let equivalentRow = Self.middleCycle * choices.count + index
            centeredRow = equivalentRow
            position.scrollTo(id: equivalentRow, anchor: .center)
        }
    }

    private var accessibleChoices: some View {
        VStack(spacing: 8) {
            ForEach(choices, id: \.self) { choice in
                button(choice)
            }
        }
    }

    private func button(_ choice: MeminaAppLanguage, row index: Int? = nil, viewport: CGFloat? = nil) -> some View {
        let inWheel = index != nil
        let selected = index.map { $0 == centeredRow } ?? (choice == selection)
        let rowHeight = wheelRowHeight
        let reduced = reduced
        let accessibleStart = centeredRow - choices.count / 2
        // Expose one semantic copy of each language even at the seam between cycles.
        let accessible = index.map { (accessibleStart..<(accessibleStart + choices.count)).contains($0) } ?? true
        return Button {
            trackingDrag = false
            if let index, !reduced, index != centeredRow {
                onPreview(choice)
                pendingTap = true
                withAnimation(motion) { position.scrollTo(id: index, anchor: .center) }
            } else {
                pendingTap = false
                commit(choice)
                // An immediate jump may not change the scroll phase, so use the middle copy.
                if let index, reduced {
                    position.scrollTo(id: Self.middleCycle * choices.count + index % choices.count, anchor: .center)
                }
            }
        } label: {
            let row = HStack(spacing: 12) {
                LanguageIcon(language: choice.flag, size: inWheel ? 32 : 24)
                    .frame(width: inWheel ? 42 : 32)
                    .accessibilityHidden(true)
                Text(verbatim: choice.title)
                    .meminaText(inWheel ? .screenTitle : .item)
                    .lineLimit(inWheel ? 1 : nil)
                    .minimumScaleFactor(inWheel ? 0.65 : 1)
                    .frame(maxWidth: inWheel ? nil : .infinity, alignment: .leading)
                if !inWheel { T3OnboardingRadio(selected: selected) }
            }
            .padding(.horizontal, 14)
            if let viewport {
                row
                    .visualEffect { content, proxy in
                        let center = proxy.frame(in: .named(Space.viewport)).midY
                        let distance = min(3, abs(center - viewport / 2) / rowHeight)
                        let depth = distance * distance
                        return content
                            .opacity(reduced ? 1 : exp(-0.5 * depth))
                            .blur(radius: reduced ? 0 : 0.32 * depth)
                            .scaleEffect(reduced ? 1 : 1 - 0.015 * depth)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: rowHeight)
                    .contentShape(.rect)
            } else {
                row.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(.rect)
                    .t3OnboardingCard(open: selected)
            }
        }
        .buttonStyle(T3OnboardingRowStyle(radius: MeminaMobileCorners.container))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHidden(!accessible)
        .accessibilityIdentifier("setup-app-\(choice.rawValue)")
    }
}
