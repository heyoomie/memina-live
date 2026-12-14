import SwiftUI

// A product piece shared by People, Talks and Connections (reference 25 of the selected library).

nonisolated struct MeminaSearchResult: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var detail: String
    var icon: String = "file-text"
    var isFavorite = false
}

/// Reference 25. A single surface grows from the search circle across the
/// filter capsule; the independently rotating close button remains outside it.
struct MeminaSearchUnit: View {
    nonisolated enum Filter: String, CaseIterable, Hashable, Sendable { case all, favorites }
    nonisolated enum Layout { case capsule, compactRectangular }
    var layout: Layout = .capsule
    @Binding var query: String
    @Binding var isOpen: Bool
    @Binding var filter: Filter
    let results: [MeminaSearchResult]
    var placeholder = String(memina: "Search conversations")
    // A screen can keep its own cards and paging while sharing the search control.
    var showsResults = true
    var allTitle = String(memina: "All talks")
    var favoritesTitle = String(memina: "Favorites")
    var favoriteIcon = "bookmark"
    var favoriteColor: Color? = nil
    var onFocusChanged: (Bool) -> Void = { _ in }
    var onClear: () -> Void = {}
    var onClose: () -> Void = {}
    var onSelect: (MeminaSearchResult) -> Void = { _ in }
    @State private var progress: CGFloat = 0
    @State private var width: CGFloat = 320
    @State private var measuredHeight: CGFloat = 0
    @FocusState private var focused: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let shapeMotion = Animation.spring(duration: 0.62, bounce: 0.12)

    private var compact: Bool { layout == .compactRectangular }
    private var controlWidth: CGFloat { compact ? 44 : 52 }
    private var filterInset: CGFloat { compact ? 2 : 4 }
    // Keep 44pt touch targets while drawing a lighter 40pt control surface.
    private var faceInset: CGFloat { compact ? 2 : 0 }
    private var controlGap: CGFloat { 12 }
    private var height: CGFloat { max(controlWidth, measuredHeight) }
    private var surface: RoundedRectangle {
        RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous)
    }
    private var selectionMotion: Animation? { reduced ? nil : .spring(duration: 0.3, bounce: 0) }
    private var pose: CGFloat { reduced ? (isOpen ? 1 : 0) : progress }
    private var shown: [MeminaSearchResult] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return results.filter {
            (filter == .all || $0.isFavorite) &&
            (term.isEmpty || ($0.title + " " + $0.detail).localizedCaseInsensitiveContains(term))
        }
    }
    private var inputOpacity: Double { Double(max(0, min(1, (pose - 0.22) / 0.78))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ZStack(alignment: .leading) {
                filters
                    .padding(.leading, controlWidth + controlGap)
                    .opacity(Double(1 - min(1, pose * 2.3)))
                    .offset(x: pose * 22).blur(radius: pose * 4)
                    .allowsHitTesting(!isOpen).accessibilityHidden(isOpen)
                surface.fill(MeminaPieceTheme.surface)
                    .overlay { surface.strokeBorder(isOpen && focused ? MeminaT3.primary : MeminaT3.border, lineWidth: isOpen && focused ? 2 : 1) }
                    .frame(width: controlWidth + max(0, width - controlGap - controlWidth * 2) * pose - faceInset * 2,
                           height: height - faceInset * 2)
                    .offset(x: faceInset)
                    .scaleEffect(y: 1 + sin(min(1, max(0, pose)) * .pi) * 0.028)
                if isOpen {
                    MeminaPieceIcon("search", size: 20, scales: false)
                        .foregroundStyle(MeminaPieceTheme.text).padding(.leading, (controlWidth - 20) / 2)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    TextField(placeholder, text: $query)
                        .font(compact ? BandTextRole.body.font : MeminaPieceFont.subheadline).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().tint(MeminaPieceTheme.ice).focused($focused)
                        .onSubmit { focused = false }
                        .accessibilityLabel(placeholder).accessibilityIdentifier("selected-search-input")
                    Button { query = ""; onClear(); focused = true } label: {
                        MeminaPieceIcon("x", size: 16).frame(width: 44, height: 44)
                    }.buttonStyle(MeminaSoftPressStyle())
                        .opacity(query.isEmpty ? 0 : 1).disabled(query.isEmpty)
                        .accessibilityLabel("Clear search").accessibilityHidden(query.isEmpty)
                }
                .padding(.leading, controlWidth - 6).padding(.trailing, controlWidth + controlGap + 12)
                .foregroundStyle(MeminaPieceTheme.text).opacity(inputOpacity)
                .offset(x: (1 - pose) * 14).blur(radius: max(0, 1 - pose) * 3)
                .allowsHitTesting(isOpen).accessibilityHidden(!isOpen)
                if !isOpen {
                    Button { setOpen(true) } label: {
                        MeminaPieceIcon("search", size: 20, scales: false)
                            .foregroundStyle(MeminaPieceTheme.text)
                            .frame(width: controlWidth, height: height).contentShape(.rect)
                    }
                        .buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Open search")
                        .accessibilityIdentifier("selected-search-open")
                }
                HStack {
                    Spacer(minLength: 0)
                    Button { close(clear: true) } label: {
                        // A bare accent icon: icon buttons never sit on a tile of their own.
                        MeminaPieceIcon("x", size: 20).foregroundStyle(MeminaPieceTheme.ice)
                            .frame(width: controlWidth, height: height).contentShape(.rect)
                    }.buttonStyle(MeminaSoftPressStyle())
                        .rotationEffect(.degrees(Double((1 - pose) * -75)))
                        .scaleEffect(0.68 + pose * 0.32).offset(x: (1 - pose) * -18)
                        .opacity(Double(pose)).allowsHitTesting(isOpen).accessibilityHidden(!isOpen)
                        .accessibilityLabel("Close search").accessibilityIdentifier("selected-search-close")
                }
            }
            .frame(height: height)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            if showsResults {
                if shown.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nothing found").font(MeminaPieceFont.headline)
                        Text("Try another word").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    }.padding(.vertical, 14)
                } else {
                    VStack(spacing: 0) {
                        ForEach(shown) { result in
                            Button { onSelect(result) } label: {
                                HStack(spacing: 12) {
                                    MeminaPieceIcon(result.icon, size: 18)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(result.title).font(MeminaPieceFont.subheadline)
                                        Text(result.detail).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 15)
                                    .frame(minHeight: 44).contentShape(.rect)
                            }.buttonStyle(MeminaSoftPressStyle()).foregroundStyle(MeminaPieceTheme.text)
                            Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .onAppear { progress = isOpen ? 1 : 0 }
        .onChange(of: isOpen) { _, _ in animatePose(); focused = isOpen }
        .onChange(of: focused) { _, value in onFocusChanged(value) }
        .onChange(of: reduced) { _, _ in if reduced { settle() } }
        .onChange(of: scene) { _, next in if next != .active { close(clear: false) } }
        .onDisappear { focused = false; onFocusChanged(false) }
        .transaction { if reduced { $0.animation = nil; $0.disablesAnimations = true } }
        .onKeyPress(.escape) { guard isOpen else { return .ignored }; close(clear: true); return .handled }
    }

    private var filters: some View {
        HStack(spacing: 0) {
            ForEach(Filter.allCases, id: \.self) { item in
                Button { withAnimation(selectionMotion) { filter = item } } label: {
                    filterLabel(item).padding(.vertical, compact ? 4 : 0)
                        .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 5)
                        .background {
                            if !compact {
                                RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: filterInset), style: .continuous).fill(filter == item ? MeminaT3.raised : .clear)
                            }
                        }
                }.buttonStyle(MeminaSoftPressStyle())
                    .foregroundStyle(filter == item ? MeminaT3.text : MeminaT3.muted)
                    .accessibilityAddTraits(filter == item ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            if compact {
                GeometryReader { proxy in
                    RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: filterInset), style: .continuous)
                        .fill(MeminaT3.raised)
                        .frame(width: proxy.size.width / 2, height: max(0, proxy.size.height - 8))
                        .offset(x: filter == .all ? 0 : proxy.size.width / 2, y: 4)
                        .animation(selectionMotion, value: filter)
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, filterInset).padding(.vertical, compact ? 0 : filterInset)
        .background { surface.fill(MeminaT3.surface).padding(.vertical, faceInset) }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
    }
    /// A filter title never breaks inside a word: at large text the icon moves above the title, and
    /// only when even that is too wide does the title shrink to stay whole.
    private func filterLabel(_ item: Filter) -> some View {
        let title = Text(item == .all ? allTitle : favoritesTitle)
            .font(compact ? BandTextRole.body.font : MeminaPieceFont.caption)
        let icon = item == .favorites ? MeminaPieceIcon(favoriteIcon, size: 16)
            .foregroundStyle(favoriteColor ?? (filter == item ? MeminaT3.text : MeminaT3.muted)) : nil
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { icon; title.fixedSize() }
            VStack(spacing: 2) { icon; title.fixedSize() }
            VStack(spacing: 2) { icon; title.lineLimit(1).minimumScaleFactor(0.5) }
        }
    }
    private func setOpen(_ next: Bool) { isOpen = next; animatePose(); focused = next }
    private func animatePose() { withAnimation(reduced ? nil : Self.shapeMotion) { progress = isOpen ? 1 : 0 } }
    private func settle() { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { progress = isOpen ? 1 : 0 } }
    private func close(clear: Bool) { if clear { query = ""; onClose() }; setOpen(false) }
}
