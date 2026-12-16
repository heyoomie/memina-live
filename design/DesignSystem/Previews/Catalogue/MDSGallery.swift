#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

/// Local component review only. This entry does not construct Store, connect to a server,
/// read conversations, request microphone access or change the product's preferences.
struct MDSGallery: View {
    @State private var light: Bool
    @State private var reduced = false
    @State private var slow = false
    @State private var mode = 0
    @State private var index = 0
    init() {
        let options = MeminaLaunchOptions.current
        _light = State(initialValue: options.contains(.mdsLight))
        if let id = options.value(after: .mdsPage), let page = MDSCatalogue.components.firstIndex(where: { $0.id == id }) { _index = State(initialValue: page) }
        if let id = options.value(after: .mdsMotion), let page = MDSCatalogue.motion.firstIndex(where: { $0.id == id }) { _mode = State(initialValue: 1); _index = State(initialValue: page) }
        _reduced = State(initialValue: options.contains(.mdsReduced))
    }
    var body: some View {
        MDSPresentationHost {
            MDSGalleryBody(light: $light, reduced: $reduced, slow: $slow, mode: $mode, index: $index)
        }.modifier(MDSScope(reduced: reduced, slow: slow))
            .environment(\.colorScheme, light ? .light : .dark)
            .preferredColorScheme(light ? .light : .dark)
    }
}

private struct MDSGalleryBody: View {
    @Binding var light: Bool
    @Binding var reduced: Bool
    @Binding var slow: Bool
    @Binding var mode: Int
    @Binding var index: Int
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsOverlays) private var overlays
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var menuOwner = UUID()
    @State private var menuAnchor = CGRect.zero
    private var entries: [MDSCatalogue.Entry] { mode == 1 ? MDSCatalogue.motion : MDSCatalogue.components }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Memina").font(typeSize.isAccessibilitySize ? MDSFont.caption() : MDSFont.title).fixedSize()
                Spacer()
                MDSIconButton(icon: slow ? "player-play" : "clock", label: slow ? "Normal motion speed" : "Slow motion") { slow.toggle() }
                MDSIconButton(icon: reduced ? "eye-off" : "eye", label: reduced ? "Use full motion" : "Reduce motion") { reduced.toggle() }
                MDSIconButton(icon: light ? "moon" : "sun", label: light ? "Dark theme" : "Light theme") { light.toggle() }
            }.padding(.horizontal, 20).padding(.top, 4)
            MDSSegmented(options: ["Components", "Motion", "Icons"], selection: Binding(get: { mode }, set: { mode = $0; index = 0 }))
                .padding(.horizontal, 20).padding(.vertical, 8)
            if mode != 2 {
                Button {
                    overlays?.show(owner: menuOwner, anchor: menuAnchor, width: menuAnchor.width) {
                        MDSGalleryPageMenu(entries: entries, index: $index)
                    }
                } label: {
                    HStack { Text(entries[min(index, entries.count - 1)].title).font(MDSFont.body(18, weight: .medium)); Spacer(); MDSIcon("chevron-down", size: 20) }
                        .frame(minHeight: 44).contentShape(.rect)
                }.buttonStyle(.plain).padding(.horizontal, 20)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { menuAnchor = $0 }
            }
            Rectangle().fill(theme.line).frame(height: 1)
            ScrollView {
                if mode == 2 { MDSIconGallery().padding(20) }
                else if mode == 1 { MDSMotionExamples(id: entries[index].id).id("motion-" + entries[index].id).padding(20) }
                else { MDSGalleryExamples(slug: entries[index].id).id(entries[index].id).padding(20) }
            }.scrollDismissesKeyboard(.interactively).defaultScrollAnchor(.top)
                .id("\(mode)-\(index)")
            if mode != 2 {
                HStack {
                    MDSIconButton(icon: "arrow-left", label: "Previous component") { index = max(0, index - 1) }.disabled(index == 0)
                    Spacer(); Text("\(index + 1) / \(entries.count)").font(MDSFont.caption()).monospacedDigit().foregroundStyle(theme.secondary); Spacer()
                    MDSIconButton(icon: "arrow-right", label: "Next component") { index = min(entries.count - 1, index + 1) }.disabled(index == entries.count - 1)
                }.padding(.horizontal, 20).background(theme.page)
            }
        }.background(theme.page.ignoresSafeArea())
    }
}

private struct MDSGalleryPageMenu: View {
    var entries: [MDSCatalogue.Entry]
    @Binding var index: Int
    @Environment(\.mdsOverlays) private var overlays
    @Environment(\.mdsTheme) private var theme
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(entries.indices, id: \.self) { i in
                        Button { index = i; overlays?.dismiss() } label: {
                            HStack { Text(entries[i].title); Spacer(); if index == i { MDSIcon("check", size: 18) } }.padding(.horizontal, 12).frame(minHeight: 44)
                                .background(index == i ? theme.wash : .clear, in: .rect(cornerRadius: 8))
                        }.buttonStyle(.plain).id(i)
                    }
                }.padding(6)
            }.frame(height: 360).onAppear { proxy.scrollTo(index, anchor: .center) }
        }
    }
}

struct MDSExample<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    @Environment(\.mdsTheme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(MDSFont.caption()).foregroundStyle(theme.secondary)
            MDSPanel { content }
        }
    }
}

private struct MDSIconGallery: View {
    @State private var query = ""
    var body: some View {
        VStack(spacing: 20) {
            MDSSearch(query: $query, placeholder: "Find an icon")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 24) {
                ForEach(MDSCatalogue.icons.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query) }) { icon in
                    VStack(spacing: 8) { MDSIconButton(icon: icon.id, label: .verbatim(icon.title)) {}; Text(icon.title).font(MDSFont.caption(12)).multilineTextAlignment(.center) }
                }
            }
        }
    }
}

#Preview("Memina components") { MDSGallery() }
#endif
