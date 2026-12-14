import SwiftUI

/// Search and filters for Connections. The 40 pt search surface has a 44 pt target.
struct MeminaConnectionsToolbar: View {
    @Binding var query: String
    @Binding var isOpen: Bool
    @Binding var connectedOnly: Bool
    @State private var progress: CGFloat = 0
    @State private var width: CGFloat = 320
    @State private var measuredHeight: CGFloat = 44
    @FocusState private var focused: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scene
    @Environment(\.verticalSizeClass) private var verticalSize

    private var still: Bool { reduced }
    private var pose: CGFloat { still ? (isOpen ? 1 : 0) : progress }
    private var height: CGFloat { max(44, measuredHeight) }
    private var inputOpacity: Double { Double(max(0, min(1, (pose - 0.22) / 0.78))) }
    private var selectionMotion: Animation? { still ? nil : .spring(duration: 0.3, bounce: 0) }
    private var surface: RoundedRectangle { RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous) }
    private var filterSurface: RoundedRectangle { RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous) }
    private var filterSelection: RoundedRectangle {
        RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: 2), style: .continuous)
    }

    private var animatedToolbar: some View {
        ZStack(alignment: .leading) {
            filters.padding(.leading, 56)
                .opacity(Double(1 - min(1, pose * 2.3)))
                .offset(x: pose * 22).blur(radius: pose * 4)
                .allowsHitTesting(!isOpen).accessibilityHidden(isOpen)
            surface.fill(MeminaPieceTheme.raised)
                .frame(width: 40 + max(0, width - 100) * pose, height: height - 4)
                .offset(x: 2)
                .scaleEffect(y: 1 + sin(min(1, max(0, pose)) * .pi) * 0.028)
            if isOpen {
                MeminaPieceIcon("search", size: 20, scales: false)
                    .foregroundStyle(MeminaPieceTheme.text).padding(.leading, 12).accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                TextField(typeSize.isAccessibilitySize ? "Search" : "Search connections", text: $query)
                    .font(BandTextRole.body.font).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().tint(MeminaPieceTheme.ice).focused($focused)
                    .submitLabel(.search).onSubmit { focused = false }
                    .accessibilityLabel("Search connections").accessibilityIdentifier("connections-search")
                Button { query = ""; focused = true } label: {
                    MeminaPieceIcon("x", size: 16).frame(width: 44, height: 44)
                }.buttonStyle(MeminaSoftPressStyle())
                    .opacity(query.isEmpty ? 0 : 1).disabled(query.isEmpty)
                    .accessibilityLabel("Clear search").accessibilityIdentifier("connections-search-clear")
                    .accessibilityHidden(query.isEmpty)
            }
            .padding(.leading, 38).padding(.trailing, 68)
            .foregroundStyle(MeminaPieceTheme.text).opacity(inputOpacity)
            .offset(x: (1 - pose) * 14).blur(radius: max(0, 1 - pose) * 3)
            .allowsHitTesting(isOpen).accessibilityHidden(!isOpen)
            if !isOpen {
                Button { setOpen(true) } label: {
                    MeminaPieceIcon("search", size: 20, scales: false)
                        .frame(width: 44, height: height).contentShape(.rect)
                }.buttonStyle(MeminaButtonGestureFeedbackStyle()).accessibilityLabel("Open search")
                    .accessibilityIdentifier("connections-search-open")
            }
            HStack {
                Spacer(minLength: 0)
                Button { query = ""; setOpen(false) } label: {
                    MeminaPieceIcon("x", size: 20).frame(width: 44, height: height)
                        .background { surface.fill(MeminaPieceTheme.raised).padding(2) }
                }.buttonStyle(MeminaSoftPressStyle())
                    .rotationEffect(.degrees(Double((1 - pose) * -75)))
                    .scaleEffect(0.68 + pose * 0.32).offset(x: (1 - pose) * -18)
                    .opacity(Double(pose)).allowsHitTesting(isOpen).accessibilityHidden(!isOpen)
                    .accessibilityLabel("Close search").accessibilityIdentifier("connections-search-close")
            }
        }
        .frame(height: height)
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize && verticalSize != .compact { accessibleToolbar }
            else { animatedToolbar }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { progress = isOpen ? 1 : 0 }
        .onChange(of: isOpen) { _, _ in animatePose(); focused = isOpen }
        .onChange(of: still) { _, _ in if still { settle() } }
        .onChange(of: scene) { _, next in if next != .active { setOpen(false) } }
        .onDisappear { focused = false }
        .transaction { if still { $0.animation = nil; $0.disablesAnimations = true } }
        .onKeyPress(.escape) {
            guard isOpen else { return .ignored }
            query = ""; setOpen(false); return .handled
        }
    }

    // Full-width controls keep the complete labels readable at accessibility sizes.
    private var accessibleToolbar: some View {
        VStack(spacing: 8) {
            if isOpen {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        MeminaPieceIcon("search", size: 20, scales: false).accessibilityHidden(true)
                        TextField("Search", text: $query)
                            .font(BandTextRole.body.font).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().tint(MeminaPieceTheme.ice).focused($focused)
                            .submitLabel(.search).onSubmit { focused = false }
                            .accessibilityLabel("Search connections").accessibilityIdentifier("connections-search")
                        if !query.isEmpty {
                            Button { query = ""; focused = true } label: {
                                MeminaPieceIcon("x", size: 16, scales: false).frame(width: 44, height: 44)
                            }.buttonStyle(MeminaSoftPressStyle())
                                .accessibilityLabel("Clear search").accessibilityIdentifier("connections-search-clear")
                        }
                    }.padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 8)
                        .frame(minHeight: 44).background(MeminaPieceTheme.raised, in: surface)
                    Button { query = ""; setOpen(false) } label: {
                        MeminaPieceIcon("x", size: 20, scales: false).frame(width: 44, height: 44)
                            .background(MeminaPieceTheme.raised, in: surface)
                    }.buttonStyle(MeminaSoftPressStyle())
                        .accessibilityLabel("Close search").accessibilityIdentifier("connections-search-close")
                }
            } else {
                Button { setOpen(true) } label: {
                    HStack(spacing: 12) {
                        MeminaPieceIcon("search", size: 20, scales: false).accessibilityHidden(true)
                        Text("Search").font(BandTextRole.body.font)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 44)
                        .background(MeminaPieceTheme.raised, in: surface).contentShape(.rect)
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Open search")
                    .accessibilityIdentifier("connections-search-open")
                VStack(spacing: 0) {
                    segment("All", connected: false)
                        .background { if !connectedOnly { filterSelection.fill(T3LoginTheme.input) } }
                    segment("Connected", connected: true)
                        .background { if connectedOnly { filterSelection.fill(T3LoginTheme.input) } }
                }.padding(2).background(MeminaT3.surface, in: filterSurface)
            }
        }.foregroundStyle(MeminaPieceTheme.text)
    }

    private var filters: some View {
        HStack(spacing: 0) {
            segment("All", connected: false)
            segment("Connected", connected: true)
        }
        .background(alignment: .leading) {
            GeometryReader { proxy in
                filterSelection.fill(T3LoginTheme.input)
                    .frame(width: proxy.size.width / 2, height: max(0, proxy.size.height - 8))
                    .offset(x: connectedOnly ? proxy.size.width / 2 : 0, y: 4)
                    .animation(selectionMotion, value: connectedOnly)
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .padding(.horizontal, 2)
        .background { filterSurface.fill(MeminaT3.surface).padding(.vertical, 2) }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
    }
    private func segment(_ title: LocalizedStringResource, connected: Bool) -> some View {
        Button { withAnimation(selectionMotion) { connectedOnly = connected } } label: {
            Text(memina: title).font(BandTextRole.body.font).fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4).frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 5)
                .contentShape(.rect)
        }.buttonStyle(MeminaSoftPressStyle())
            .foregroundStyle(connectedOnly == connected ? T3LoginTheme.text : T3LoginTheme.muted)
            .accessibilityAddTraits(connectedOnly == connected ? .isSelected : [])
            .accessibilityIdentifier(connected ? "connections-filter-connected" : "connections-filter-all")
    }
    private func setOpen(_ next: Bool) { isOpen = next; animatePose(); focused = next }
    private func animatePose() { withAnimation(still ? nil : .spring(duration: 0.62, bounce: 0.12)) { progress = isOpen ? 1 : 0 } }
    private func settle() {
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { progress = isOpen ? 1 : 0 }
    }
}
