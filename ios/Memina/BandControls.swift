import SwiftUI

/// An action key shared by headers, recording controls and compact editors.
struct BandIconButton: View {
    let icon: String
    let label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            BandIcon(icon, size: 22)
                .foregroundStyle(Palette.accent)
                .frame(width: 48, height: 48)
                .background(Palette.control, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous).strokeBorder(Palette.line, lineWidth: 1) }
                .contentShape(RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
        }
        .buttonStyle(MeminaSoftPressStyle())
        .accessibilityLabel(label)
    }
}

private struct BandBareButton<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MeminaSoftPressStyle())
    }
}

/// The larger back arrow and the compact inline link share the chat arrow outline.
enum MeminaNavigationArrow: View {
    case back, forward

    var body: some View {
        T3ChatArrow()
            .rotationEffect(.degrees(self == .back ? -90 : 90))
            .scaleEffect(self == .back ? 1.6 : 1)
            .foregroundStyle(self == .back ? MeminaT3.text : MeminaT3.primary)
            .flipsForRightToLeftLayoutDirection(true)
    }
}

/// Center the 44 pt back target on the leading icon column and align the title at 56 pt.
extension View {
    func meminaPageHeaderInsets() -> some View {
        padding(.leading, 12).padding(.trailing, 16).padding(.bottom, 4)
    }
}

struct BandBackButton: View {
    var label: LocalizedStringResource = "Back"
    var action: () -> Void
    @State private var activation = 0

    var body: some View {
        Button {
            activation &+= 1
            action()
        } label: {
            MeminaNavigationArrow.back
        }
        .buttonStyle(MDSIconPressStyle(activation: activation))
        .accessibilityLabel(Text(memina: label))
    }
}

struct BandCloseButton: View {
    var label = String(memina: "Close")
    var size: CGFloat = 26
    var action: () -> Void
    var body: some View {
        BandBareButton(action: action) { BandIcon("MultiplicationSign", size: size) }
            .accessibilityLabel(label)
    }
}

/// Page chrome on the date header's 16 pt margins: a 44 pt MDS back button and actions in one row,
/// the large title below it. `collapse` (0 to 1) moves the large title away as the page scrolls and
/// brings a compact title into the row; the header's height never changes, so scrolling stays stable.
struct BandPageHeader<Actions: View>: View {
    let title: String
    var back: (() -> Void)? = nil
    var backIdentifier = "page-back"
    var collapse: CGFloat = 0
    var titleTravel: CGFloat = 0
    var onTitleHeight: ((CGFloat) -> Void)? = nil
    @ViewBuilder var actions: Actions

    private var progress: CGFloat { min(1, max(0, collapse)) }
    /// VoiceOver keeps exactly one title header: the large one until it has mostly left.
    private var compactTitleSpeaks: Bool { progress >= 0.65 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if let back {
                    BandBackButton(action: back).accessibilityIdentifier(backIdentifier)
                }
                // Always laid out, so the row keeps one height while the title fades in.
                Text(title).font(MeminaPieceFont.headline).foregroundStyle(MeminaPieceTheme.text)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .padding(.leading, back == nil ? 4 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(Double(min(1, max(0, (progress - 0.6) / 0.4))))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHidden(!compactTitleSpeaks).accessibilityIdentifier("page-title-compact")
                actions
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 16).padding(.top, 2)
            .background {
                // The row covers content scrolling beneath it only once the large title has left.
                VStack(spacing: 0) {
                    MeminaPieceTheme.background
                    LinearGradient(colors: [MeminaPieceTheme.background, MeminaPieceTheme.background.opacity(0)],
                                   startPoint: .top, endPoint: .bottom).frame(height: 16)
                }
                .padding(.bottom, -16)
                .ignoresSafeArea(.container, edges: .top)
                .opacity(Double(progress))
                .allowsHitTesting(false)
            }
            .zIndex(1)
            Text(title).font(MeminaPieceFont.largeTitle).foregroundStyle(MeminaPieceTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onTitleHeight?($0) }
                .offset(y: -titleTravel)
                .opacity(Double(max(0, 1 - progress * 1.4)))
                .allowsHitTesting(false)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHidden(compactTitleSpeaks).accessibilityIdentifier("page-title")
        }
        .background(BandNavigationGestures().frame(width: 0, height: 0))
    }
}

private struct BandPageModifier<Actions: View>: ViewModifier {
    let title: String
    let isRoot: Bool
    @ViewBuilder var actions: Actions
    @Environment(\.dismiss) private var dismiss
    @State private var scrolled: CGFloat = 0
    @State private var titleHeight: CGFloat = 52

    func body(content: Content) -> some View {
        let travel = min(max(0, scrolled), titleHeight)
        content
            .toolbar(.hidden, for: .navigationBar)
            // Only the page's vertical scroll drives the title; carousels inside it report nil.
            .onScrollGeometryChange(for: CGFloat?.self) { geometry in
                geometry.contentSize.width > geometry.containerSize.width + 1
                    ? nil : geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                if let offset { scrolled = offset }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if isRoot { MeminaAppHeader() }
                    BandPageHeader(title: title, back: isRoot ? nil : { dismiss() },
                                   collapse: travel / max(1, titleHeight), titleTravel: travel,
                                   onTitleHeight: { titleHeight = $0 }) { actions }
                }
            }
    }
}

/// The system owns presentation and dismissal, the app owns the inset surface.
struct BandModalSurface<Content: View>: View {
    var compactHeight: CGFloat? = nil
    /// A compact panel that stands on the bottom edge of the screen instead of floating inside it.
    var attached = false
    var ignoresKeyboard = false
    @ViewBuilder var content: Content
    @Binding var visible: Bool
    var close: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    private var surface: Color { MeminaT3.background }
    @State private var dismissalDisabled = false
    @GestureState private var dragOffset: CGFloat = 0
    var body: some View {
        GeometryReader { geometry in
            // An attached panel that fits follows a downward drag from anywhere, a taller one keeps its page scrolling.
            let reach: CGFloat = attached && (compactHeight ?? .infinity) < geometry.size.height - 20 ? .infinity : 76
            ZStack(alignment: compactHeight == nil ? .center : .bottom) {
                Color.black.opacity(visible ? 0.6 * max(0, 1 - dragOffset / max(1, geometry.size.height)) : 0).ignoresSafeArea()
                    .onTapGesture { if compactHeight != nil && !dismissalDisabled { close() } }
                    .accessibilityHidden(true)
                Group {
                    if let compactHeight, attached {
                        let shape = UnevenRoundedRectangle(topLeadingRadius: MeminaMobileCorners.largeContainer,
                                                           topTrailingRadius: MeminaMobileCorners.largeContainer)
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .frame(height: min(compactHeight, geometry.size.height - 20))
                            .clipShape(shape)
                            .background { shape.fill(surface).ignoresSafeArea(edges: .bottom) }
                            .overlay { shape.strokeBorder(T3LoginTheme.border).ignoresSafeArea(edges: .bottom).allowsHitTesting(false) }
                    } else if let compactHeight {
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .frame(height: min(compactHeight, geometry.size.height - 20))
                            .background(surface)
                            .clipShape(.rect(cornerRadius: MeminaMobileCorners.largeContainer))
                            .padding(.horizontal, 12).padding(.vertical, 10)
                    } else {
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background { surface.ignoresSafeArea(.container) }
                    }
                }
                    .offset(y: reduceMotion ? 0 : visible ? dragOffset : 32)
                    .opacity(visible ? 1 : 0)
                    .allowsHitTesting(visible)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12, coordinateSpace: .local)
                            .updating($dragOffset) { value, offset, _ in
                                guard !dismissalDisabled, value.startLocation.y < reach,
                                      value.translation.height > abs(value.translation.width) else { return }
                                offset = max(0, value.translation.height)
                            }
                            .onEnded { value in
                                guard !dismissalDisabled, value.startLocation.y < reach,
                                      value.translation.height > abs(value.translation.width),
                                      value.translation.height > 100 || value.predictedEndTranslation.height > 220 else { return }
                                close()
                            }
                    )
                    .animation(reduceMotion ? nil : T3HomeMotion.transition, value: dragOffset == 0)
            }
        }
            .onPreferenceChange(BandDismissDisabledPreference.self) { dismissalDisabled = $0 }
            .accessibilityAction(.escape) { if !dismissalDisabled { close() } }
            .ignoresSafeArea(.keyboard, edges: ignoresKeyboard ? .bottom : [])
            .presentationBackground(.clear)
            .preferredColorScheme(.dark)
            .tint(MeminaT3.primary)
            .bandFont(.body)
            .buttonStyle(MeminaSoftPressStyle())
            .toggleStyle(MDSToggleStyle())
    }
}

private struct BandNoticeModifier: ViewModifier {
    let title: String
    @Binding var message: String?
    func body(content: Content) -> some View {
        content
            .allowsHitTesting(message == nil)
            .accessibilityHidden(message != nil)
            .overlay {
                if let message {
                    BandMessageOverlay(title: title, message: Copy.clean(message)) { self.message = nil }
                }
            }
    }
}

struct BandMessageOverlay: View {
    let title: String
    var message = ""
    var close: () -> Void
    @AccessibilityFocusState private var focused: Bool
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 18) {
                BandIcon("InformationCircle", size: 28).foregroundStyle(Palette.accent)
                Text(title).bandFont(.title).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                if !message.isEmpty { Text(message).bandFont(.detail).foregroundStyle(Palette.muted) }
                Button(action: close) {
                    HStack { Text("Got it"); Spacer(); BandIcon("checkmark") }
                        .bandFont(.action).foregroundStyle(Palette.primaryInk).padding(16)
                        .background(Palette.primary, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityIdentifier("notice-dismiss")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(12).meminaPanel(radius: MeminaMobileCorners.largeContainer)
            .padding(24).frame(maxWidth: 440)
            .accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
        }
        .onAppear { focused = true }
    }
}

extension View {
    func bandInteractiveDismissDisabled(_ disabled: Bool = true) -> some View {
        interactiveDismissDisabled(disabled).preference(key: BandDismissDisabledPreference.self, value: disabled)
    }
    /// Owned page chrome with a large title that collapses into the back row as the page scrolls.
    func bandPage<Actions: View>(_ title: String, isRoot: Bool = false, @ViewBuilder actions: () -> Actions) -> some View {
        modifier(BandPageModifier(title: title, isRoot: isRoot, actions: actions))
    }
    func bandNotice(_ title: String, message: Binding<String?>) -> some View {
        modifier(BandNoticeModifier(title: title, message: message))
    }
    func bandSheet<Sheet: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, compactHeight: CGFloat? = nil, ignoresKeyboard: Bool = false, @ViewBuilder content: @escaping () -> Sheet) -> some View {
        modifier(BandSheetModifier(item: Binding(
            get: { isPresented.wrappedValue ? BandSheetMarker() : nil },
            set: { isPresented.wrappedValue = $0 != nil }
        ), onDismiss: onDismiss, compactHeight: compactHeight, ignoresKeyboard: ignoresKeyboard) { _ in content() })
    }
    func bandSheet<Item: Identifiable, Sheet: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil, compactHeight: CGFloat? = nil, attached: Bool = false, @ViewBuilder content: @escaping (Item) -> Sheet) -> some View {
        modifier(BandSheetModifier(item: item, onDismiss: onDismiss, compactHeight: compactHeight, attached: attached, content: content))
    }
}

private struct BandDismissDisabledPreference: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
