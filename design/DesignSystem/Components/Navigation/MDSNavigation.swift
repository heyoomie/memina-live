import SwiftUI

/// The same dock in the catalogue and the product. The caller owns Mi's lifetime.
struct MDSDock<Assistant: View>: View {
    @Binding var selection: Int
    var identifierPrefix = "mds-tab"
    @ViewBuilder var assistant: () -> Assistant
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @ScaledMetric(relativeTo: .body) private var fontSize = 14.0
    @Namespace private var indicator
    @State private var preview: Int?
    @State private var frames: [Int: CGRect] = [:]
    @State private var frozen: [Int: CGRect] = [:]
    @State private var viewport: CGFloat = 0
    private let tabs = AppTab.allCases
    private let icons = ["home", "waveform", "users", "menu-2"]
    private var active: Int { min(max(0, preview ?? selection), tabs.count - 1) }
    private var visibleHeight: CGFloat { max(40, fontSize * 1.7 + 12) }
    private var activeWidth: CGFloat {
        let font = UIFont(name: MDSFont.name(.medium), size: fontSize) ?? .systemFont(ofSize: fontSize, weight: .medium)
        return max(78, ceil((tabs[active].title as NSString).size(withAttributes: [.font: font]).width) + 42)
    }
    private var inactiveTabCount: CGFloat { CGFloat(tabs.count - 1) }
    private var tabsWidth: CGFloat { activeWidth + 44 * inactiveTabCount + 8 }
    private var contentWidth: CGFloat { tabsWidth + 2 * inactiveTabCount }
    private var spacing: CGFloat { max(2, (viewport - tabsWidth) / inactiveTabCount) }
    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: spacing) {
                        ForEach(tabs.indices, id: \.self) { index in
                            Button { selection = index } label: {
                                HStack(spacing: active == index ? 6 : 0) {
                                    MDSIcon(icons[index], size: 22)
                                    Text(tabs[index].title).font(MDSFont.body(14, weight: .medium))
                                        .fixedSize().frame(width: active == index ? activeWidth - 42 : 0, alignment: .leading)
                                        .clipped().opacity(active == index ? 1 : 0)
                                }.frame(width: active == index ? activeWidth : 44, height: visibleHeight)
                                    .foregroundStyle(active == index ? theme.onAccent : theme.secondary)
                                    .background { if active == index { MDSGlow(radius: 12).matchedGeometryEffect(id: "dock", in: indicator) } }
                                    .frame(minHeight: 44).contentShape(.rect)
                            }.buttonStyle(.plain).accessibilityLabel(tabs[index].title)
                                .accessibilityAddTraits(selection == index ? .isSelected : [])
                                .accessibilityIdentifier("\(identifierPrefix)-\(tabs[index].rawValue)")
                                .id(index)
                                .onGeometryChange(for: CGRect.self) { [space = indicator] in $0.frame(in: .named(space)) } action: { frames[index] = $0 }
                        }
                    }.padding(4).background(theme.surface, in: .rect(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line))
                        .coordinateSpace(name: indicator)
                        .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named(indicator)).onChanged { value in
                            // At larger text sizes horizontal scrolling keeps all destinations reachable.
                            guard contentWidth <= viewport else { return }
                            if frozen.isEmpty { frozen = frames }
                            if let target = frozen.first(where: { $0.value.contains(value.location) })?.key { preview = target }
                        }.onEnded { value in
                            if let target = frozen.first(where: { $0.value.contains(value.location) })?.key { selection = target }
                            preview = nil; frozen = [:]
                        })
                }.scrollIndicators(.hidden).scrollDisabled(contentWidth <= viewport)
                    .frame(height: max(44, visibleHeight) + 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
                    .onChange(of: selection) { _, index in
                        if contentWidth > viewport { withAnimation(motion.settle) { scroll.scrollTo(index, anchor: .center) } }
                    }
            }
            assistant().frame(width: 44, height: 44)
        }.animation(motion.settle, value: active)
            .onKeyPress(.rightArrow) { move(1); return .handled }.onKeyPress(.leftArrow) { move(-1); return .handled }
    }
    private func move(_ step: Int) {
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { selection = (selection + step + tabs.count) % tabs.count }
    }
}

extension MDSDock where Assistant == MDSMi {
    init(selection: Binding<Int>, onAssistant: @escaping () -> Void) {
        _selection = selection
        assistant = { MDSMi(action: onAssistant) }
    }
}

struct MDSMi: View {
    var action: () -> Void = {}
    @State private var playback = MeminaMiDockPlayback()
    @State private var visible = false
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        Button(action: action) { MeminaMiDockView(playback: playback, visible: visible, thinking: false) }
            .buttonStyle(MeminaMiDockPressStyle()).frame(width: 44, height: 44).contentShape(.rect)
            .environment(\.meminaPieceReduceMotion, motion.reduced).accessibilityLabel("Say hello to Mi")
            .onAppear { visible = true }.onDisappear { visible = false }
            .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
    }
}

struct MDSStepIndicator: View {
    var labels: [String]
    var current: Int
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ForEach(labels.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    ZStack {
                        Circle().fill(index <= current ? theme.accent : theme.surface2)
                        if index < current { MDSIcon("check", size: 14).foregroundStyle(theme.onAccent) }
                        else { Text("\(index + 1)").font(MDSFont.caption(12)).foregroundStyle(index == current ? theme.onAccent : theme.secondary) }
                    }.frame(width: 24, height: 24)
                    Text(labels[index]).font(MDSFont.caption()).foregroundStyle(index == current ? theme.text : theme.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(labels[index]), \(index < current ? String(memina: "completed") : index == current ? String(memina: "current step") : String(memina: "not started"))")
            }
        }.animation(motion.animation(), value: current)
    }
}

/// A contained transition study, suitable for a detail surface, not a product screen.
struct MDSDetailTransition<Master: View, Detail: View>: View {
    @Binding var showing: Bool
    @ViewBuilder var master: Master
    @ViewBuilder var detail: Detail
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        ZStack(alignment: .topLeading) {
            master.opacity(showing ? 0 : 1).offset(x: showing && !motion.reduced ? -8 : 0)
                .allowsHitTesting(!showing).accessibilityHidden(showing)
            if showing {
                detail.transition(motion.reduced ? .identity : .asymmetric(insertion: .offset(x: 24).combined(with: .opacity), removal: .offset(x: 24).combined(with: .opacity)))
            }
        }.animation(motion.animation(0.24), value: showing)
            .gesture(DragGesture(minimumDistance: 16).onEnded { value in
                if showing && value.startLocation.x < 24 && value.translation.width > 70 { showing = false }
            })
            .accessibilityAction(.escape) { showing = false }
    }
}
