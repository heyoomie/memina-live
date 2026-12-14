import SwiftUI

/// Uses the library's existing filter and query, so search and Favorites share the same results.
struct T3TalksSearch: View {
    static let topInset: CGFloat = 4
    static let bottomSpacing: CGFloat = 12
    static let controlSize: CGFloat = 44

    @Binding var query: String
    @Binding var isOpen: Bool
    @Binding var filter: MeminaSearchUnit.Filter
    var placeholder = String(memina: "Search talks")
    var allTitle = String(memina: "All talks")
    var favoritesTitle = String(memina: "Favorites")
    var favoritesIcon = "bookmark"
    var favoritesColor: Color? = nil
    var onFocusChanged: (Bool) -> Void = { _ in }
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var inputHeight = T3TalksSearch.controlSize
    @State private var segmentHeight = T3TalksSearch.controlSize
    @State private var segmentFrames: [MeminaSearchUnit.Filter: CGRect] = [:]
    @Namespace private var segmentSpace
    @FocusState private var focused: Bool

    private let buttonSize = T3TalksSearch.controlSize
    private let gap: CGFloat = 8
    private let faceInset: CGFloat = 6
    private var motion: Animation? { appReduced ? nil : T3LoginTheme.transition }
    private var closedHeight: CGFloat { max(buttonSize, segmentHeight) }
    private var height: CGFloat { isOpen ? max(buttonSize, inputHeight) : closedHeight }
    private var segmentFaceInset: CGFloat { typeSize.isAccessibilitySize ? 0 : faceInset }
    private var selectionPadding: CGFloat { segmentFaceInset + T3TalkSegmentGeometry.inset }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: gap) {
                searchRail(width: isOpen ? width : buttonSize)
                // The fixed-width segments slide together as the rail takes their space.
                segments
                    .frame(width: max(0, width - buttonSize - gap))
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { segmentHeight = $0 }
                    .allowsHitTesting(!isOpen)
                    .accessibilityHidden(isOpen)
            }
            .frame(width: width, height: proxy.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: height)
        .foregroundStyle(T3LoginTheme.text)
        .onChange(of: isOpen) { _, open in focused = open }
        .onChange(of: focused) { _, value in onFocusChanged(value) }
        .onDisappear { focused = false; onFocusChanged(false) }
    }

    private func searchRail(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Button { setOpen(true) } label: {
                T3LoginIcon(name: "search")
                    .foregroundStyle(isOpen ? T3LoginTheme.muted : T3LoginTheme.text)
                    .frame(width: buttonSize, height: height)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(visualHeight: height - 2 * faceInset))
            .accessibilityLabel("Open search")
            .accessibilityIdentifier("selected-search-open")
            .allowsHitTesting(!isOpen)
            .accessibilityHidden(isOpen)
            if isOpen {
                TextField(placeholder, text: $query)
                    .meminaText(.secondary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .onSubmit { focused = false }
                    .accessibilityIdentifier("selected-search-input")
                Button {
                    query = ""
                    setOpen(false)
                } label: {
                    T3LoginIcon(name: "x", size: 16)
                        .foregroundStyle(T3LoginTheme.muted)
                        .frame(width: buttonSize, height: height)
                        .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(visualHeight: height - 2 * faceInset))
                .accessibilityLabel("Close search")
                .accessibilityIdentifier("selected-search-close")
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .background {
            if isOpen {
                RoundedRectangle(cornerRadius: MeminaMobileCorners.control)
                    .fill(T3LoginTheme.surface)
                    .padding(.vertical, faceInset)
            }
        }
        .overlay {
            if isOpen {
                RoundedRectangle(cornerRadius: MeminaMobileCorners.control)
                    .strokeBorder(focused ? T3LoginTheme.primary : T3LoginTheme.border, lineWidth: 1)
                    .padding(.vertical, faceInset)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
    }

    private var segments: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0))
            : AnyLayout(HStackLayout(spacing: 2))
        return layout {
            segment(.all, title: allTitle)
            segment(.favorites, title: favoritesTitle, icon: favoritesIcon)
        }
        .padding(.horizontal, T3TalkSegmentGeometry.inset)
        .background {
            GeometryReader { _ in
                if let bounds = segmentFrames[filter] {
                    RoundedRectangle(cornerRadius: T3TalkSegmentGeometry.selectionRadius)
                        .fill(T3LoginTheme.input.opacity(0.72))
                        .frame(width: bounds.width, height: max(0, bounds.height - 2 * selectionPadding))
                        .position(x: bounds.midX, y: bounds.midY)
                        .animation(motion, value: filter)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .background {
            RoundedRectangle(cornerRadius: MeminaMobileCorners.control).fill(T3LoginTheme.control)
                .padding(.vertical, segmentFaceInset)
        }
        .coordinateSpace(.named(segmentSpace))
    }

    private func segment(_ item: MeminaSearchUnit.Filter, title: String, icon: String? = nil) -> some View {
        let coordinateSpace = segmentSpace
        return Button { withAnimation(motion) { filter = item } } label: {
            HStack(spacing: 6) {
                if let icon {
                    T3LoginIcon(name: icon, size: 14)
                        .foregroundStyle(favoritesColor ?? (filter == item ? T3LoginTheme.text : T3LoginTheme.muted))
                        .accessibilityHidden(true)
                }
                Text(verbatim: title)
                    .meminaText(.segment(selected: filter == item))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(filter == item ? T3LoginTheme.text : T3LoginTheme.muted)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: buttonSize)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: T3TalkSegmentGeometry.selectionRadius,
                                        visualInsets: EdgeInsets(top: selectionPadding, leading: 0, bottom: selectionPadding, trailing: 0)))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(coordinateSpace)) } action: { frame in
            segmentFrames[item] = frame
        }
        .accessibilityAddTraits(filter == item ? .isSelected : [])
    }

    private func setOpen(_ open: Bool) {
        withAnimation(motion) { isOpen = open }
    }
}

/// Both library filters and the talk detail switcher seat their selected face 2 pt inside the rail.
enum T3TalkSegmentGeometry {
    static let inset: CGFloat = 2
    static let selectionRadius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.control, inset: inset)
}
