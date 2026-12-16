import SwiftUI

enum MDSOverlayStyle {
    case menu, select, popover, sheet
    func animation(_ motion: MDSMotion, opening: Bool) -> Animation? {
        switch self {
        case .menu: motion.animation(opening ? 0.24 : 0.18)
        case .select: motion.animation(opening ? 0.2 : 0.14)
        case .popover: motion.animation(opening ? 0.2 : 0.14)
        case .sheet: opening ? motion.panel : motion.exit
        }
    }
}

@Observable @MainActor final class MDSOverlayCoordinator {
    struct Presentation: Identifiable {
        var id = UUID()
        var owner: UUID
        var anchor: CGRect
        var width: CGFloat
        var sheet = false
        var content: AnyView
    }
    var presentation: Presentation?
    private(set) var style: MDSOverlayStyle = .menu
    func show<Content: View>(owner: UUID, anchor: CGRect, width: CGFloat, sheet: Bool = false, style: MDSOverlayStyle = .menu, @ViewBuilder content: () -> Content) {
        self.style = sheet ? .sheet : style
        presentation = Presentation(owner: owner, anchor: anchor, width: width, sheet: sheet, content: AnyView(content()))
    }
    func dismiss() { presentation = nil }
}
extension EnvironmentValues {
    @Entry var mdsOverlays: MDSOverlayCoordinator? = nil
    @Entry var mdsOverlayHeight: CGFloat = 420
}

private struct MDSOverlayTriggerFocus: ViewModifier {
    var owner: UUID
    @Environment(\.mdsOverlays) private var overlays
    @FocusState private var keyboardFocus: Bool
    @AccessibilityFocusState private var accessibilityFocus: Bool
    func body(content: Content) -> some View {
        content.focused($keyboardFocus).accessibilityFocused($accessibilityFocus)
            .onChange(of: overlays?.presentation?.owner == owner) { old, now in
                if old && !now { keyboardFocus = true; accessibilityFocus = true }
            }
            .onDisappear { if overlays?.presentation?.owner == owner { overlays?.dismiss() } }
    }
}
extension View {
    func mdsOverlayTrigger(owner: UUID) -> some View { modifier(MDSOverlayTriggerFocus(owner: owner)) }
}

/// Install once around a component surface. Popups escape the local scroll/clipping container.
struct MDSPresentationHost<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var overlays = MDSOverlayCoordinator()
    var body: some View {
        content.accessibilityHidden(overlays.presentation != nil)
            .overlay { MDSOverlayLayer(coordinator: overlays) }
            .environment(\.mdsOverlays, overlays)
    }
}

private struct MDSOverlayLayer: View {
    @Bindable var coordinator: MDSOverlayCoordinator
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @State private var contentHeight: CGFloat = 240
    var body: some View {
        GeometryReader { geometry in
            if let item = coordinator.presentation {
                let bounds = geometry.frame(in: .global)
                let width = min(item.width, geometry.size.width - 16)
                let x = min(max(item.anchor.minX - bounds.minX, 8), geometry.size.width - width - 8)
                let below = item.anchor.maxY - bounds.minY + 6
                let y = below + contentHeight < geometry.size.height - 8 ? below : max(8, item.anchor.minY - bounds.minY - contentHeight - 6)
                ZStack(alignment: item.sheet ? .bottom : .topLeading) {
                    (item.sheet ? Color.black.opacity(0.3) : Color.black.opacity(0.001))
                        .contentShape(.rect).onTapGesture { coordinator.dismiss() }.accessibilityHidden(true)
                    if item.sheet {
                        item.content.environment(\.mdsOverlayHeight, max(120, min(420, geometry.size.height - 16)))
                            .frame(maxWidth: 540).frame(maxWidth: .infinity)
                            .transition(motion.reduced ? .identity : .move(edge: .bottom).combined(with: .opacity))
                    } else {
                        item.content.frame(width: width)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                            .background(theme.raised, in: .rect(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
                            .shadow(color: .black.opacity(theme.dark ? 0.24 : 0.12), radius: 18, y: 8)
                            .offset(x: x, y: y)
                            .transition(motion.reduced ? .identity : .scale(scale: 0.98, anchor: .top).combined(with: .opacity).combined(with: .offset(y: -4)))
                    }
                }.accessibilityAddTraits(.isModal)
                    .onKeyPress(.escape) { coordinator.dismiss(); return .handled }
            }
        }.animation(coordinator.style.animation(motion, opening: coordinator.presentation != nil), value: coordinator.presentation?.id)
    }
}

struct MDSSelect: View {
    var label: String
    var options: [String]
    @Binding var selected: Set<String>
    var multiple = false
    var searchable = false
    @State private var owner = UUID()
    @State private var anchor = CGRect.zero
    @Environment(\.mdsOverlays) private var overlays
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    private var expanded: Bool { overlays?.presentation?.owner == owner }
    var body: some View {
        MDSField(label: label) {
            Button {
                if expanded { overlays?.dismiss() }
                else {
                    overlays?.show(owner: owner, anchor: anchor, width: anchor.width, style: .select) {
                        MDSSelectOptions(options: options, selected: $selected, multiple: multiple, searchable: searchable)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Text(selected.isEmpty ? String(memina: "Choose") : options.filter { selected.contains($0) }.joined(separator: ", "))
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    MDSIcon("chevron-down", size: 20).rotationEffect(.degrees(expanded ? 180 : 0)).animation(motion.animation(), value: expanded)
                }.padding(.horizontal, 12).frame(minHeight: 40)
                    .background(theme.surface, in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(expanded ? theme.accentText : theme.control))
                    .frame(minHeight: 44).contentShape(.rect)
            }.buttonStyle(.plain).mdsOverlayTrigger(owner: owner).accessibilityValue(selected.sorted().joined(separator: ", "))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor = $0 }
        }
    }
}

private struct MDSSelectOptions: View {
    var options: [String]
    @Binding var selected: Set<String>
    var multiple: Bool
    var searchable: Bool
    @State private var query = ""
    @State private var keyboardIndex = 0
    @FocusState private var keyboardValue: String?
    @Namespace private var highlight
    @Environment(\.mdsOverlays) private var overlays
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var filtered: [String] { options.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(spacing: 4) {
            if searchable { MDSSearch(query: $query, placeholder: "Search people").padding(.bottom, 4) }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(filtered, id: \.self) { value in
                        Button { choose(value) } label: {
                            HStack(spacing: 12) {
                                Text(value).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                                MDSIcon("check", size: 18).opacity(selected.contains(value) ? 1 : 0)
                            }.padding(.horizontal, 10).frame(minHeight: 40)
                                .background {
                                    if selected.contains(value) {
                                        if multiple { RoundedRectangle(cornerRadius: 8).fill(theme.wash) }
                                        else { RoundedRectangle(cornerRadius: 8).fill(theme.wash).matchedGeometryEffect(id: "selected", in: highlight) }
                                    }
                                }.frame(minHeight: 44).contentShape(.rect)
                        }.buttonStyle(.plain).focused($keyboardValue, equals: value)
                            .accessibilityAddTraits(selected.contains(value) ? .isSelected : [])
                    }
                    if filtered.isEmpty { Text("No matches").foregroundStyle(theme.secondary).padding(12) }
                }
            }.frame(maxHeight: min(280, CGFloat(max(1, filtered.count)) * 48))
            if multiple { MDSTextAction(title: "Done") { overlays?.dismiss() } }
        }.padding(6).animation(motion.animation(), value: selected)
            .onChange(of: query) { keyboardIndex = 0 }
            .onKeyPress(.downArrow) { moveFocus(1); return .handled }
            .onKeyPress(.upArrow) { moveFocus(-1); return .handled }
            .onKeyPress(.return) { guard filtered.indices.contains(keyboardIndex) else { return .ignored }; choose(filtered[keyboardIndex]); return .handled }
    }
    private func moveFocus(_ delta: Int) {
        guard !filtered.isEmpty else { return }
        keyboardIndex = min(filtered.count - 1, max(0, keyboardIndex + delta))
        keyboardValue = filtered[keyboardIndex]
    }
    private func choose(_ value: String) {
        if multiple { if selected.contains(value) { selected.remove(value) } else { selected.insert(value) } }
        else { selected = [value]; overlays?.dismiss() }
    }
}

struct MDSMenuItem: Identifiable {
    var id: String
    var title: String
    var icon: String
    var destructive = false
    var action: () -> Void
}

struct MDSMenu: View {
    var title = String(memina: "Options")
    var items: [MDSMenuItem]
    @State private var owner = UUID()
    @State private var anchor = CGRect.zero
    @Environment(\.mdsOverlays) private var overlays
    var body: some View {
        MDSButton(title: title, icon: "chevron-down", role: .secondary) {
            overlays?.show(owner: owner, anchor: anchor, width: max(280, anchor.width)) {
                MDSMenuContent(items: items)
            }
        }.mdsOverlayTrigger(owner: owner)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor = $0 }
    }
}
private struct MDSMenuContent: View {
    var items: [MDSMenuItem]
    @Environment(\.mdsOverlays) private var overlays
    @Environment(\.mdsTheme) private var theme
    var body: some View {
        VStack(spacing: 4) {
            ForEach(items) { item in
                if item.destructive { Rectangle().fill(theme.line).frame(height: 1).padding(.vertical, 4) }
                Button { overlays?.dismiss(); item.action() } label: {
                    HStack(spacing: 12) { MDSIcon(item.icon, size: 20); Text(item.title); Spacer(minLength: 0) }
                        .padding(.horizontal, 10).frame(minHeight: 44).foregroundStyle(item.destructive ? theme.danger : theme.text)
                }.buttonStyle(MDSActionStyle(role: .quiet))
            }
        }.padding(6)
    }
}

struct MDSPopover: View {
    var title: String
    var detail: String
    var hint = false
    @State private var owner = UUID()
    @State private var anchor = CGRect.zero
    @Environment(\.mdsOverlays) private var overlays
    var body: some View {
        Group {
            if hint { MDSIconButton(icon: "help-circle", label: .verbatim(title), action: present) }
            else { MDSButton(title: title, role: .secondary, action: present) }
        }.mdsOverlayTrigger(owner: owner)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor = $0 }
    }
    private func present() {
        overlays?.show(owner: owner, anchor: anchor, width: 280, style: .popover) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(MDSFont.body(weight: .medium)); Text(detail).fixedSize(horizontal: false, vertical: true)
                MDSTextAction(title: "Got it") { overlays?.dismiss() }
            }.padding(16)
        }
    }
}

struct MDSSheet<Content: View, Actions: View>: View {
    var title: String
    var dismiss: () -> Void
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    @State private var drag: CGFloat = 0
    @State private var lastMovement = Date.distantPast
    @Environment(\.mdsMotion) private var motion
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsOverlayHeight) private var availableHeight
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Capsule().fill(theme.control).frame(width: 32, height: 4).frame(height: 28).frame(maxWidth: .infinity).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                        if abs(value.translation.height - drag) > 0.5 { lastMovement = .now }
                        drag = max(0, value.translation.height)
                    }.onEnded { value in
                        let velocity = Date.now.timeIntervalSince(lastMovement) < 0.08 ? value.velocity.height : 0
                        if drag > geometry.size.height * 0.32 || (drag > 20 && velocity > 650) { dismiss() }
                        withAnimation(motion.panel) { drag = 0 }
                    }).accessibilityHidden(true)
                HStack { Text(title).font(MDSFont.title); Spacer(); MDSIconButton(icon: "x", label: "Close \(title)", action: dismiss) }.padding(.horizontal, 20)
                ScrollView { content.frame(maxWidth: .infinity, alignment: .leading).padding(20) }.scrollDismissesKeyboard(.interactively)
                actions.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }.background(theme.raised, in: .rect(topLeadingRadius: 24, topTrailingRadius: 24))
                .offset(y: motion.reduced ? 0 : drag)
        }.frame(height: availableHeight).accessibilityAction(.escape, dismiss)
    }
}
