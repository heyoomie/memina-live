import SwiftUI
import UniformTypeIdentifiers
import QuickLook

struct MDSRichText: View {
    var markdown: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(markdown.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                Text((try? AttributedString(markdown: paragraph, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(paragraph))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }.meminaText(.body).transaction { $0.animation = nil }
    }
}

struct MDSAttachment: View {
    @Binding var url: URL?
    @State private var importing = false
    @State private var preview: URL?
    @State private var error: String?
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let url {
                HStack(spacing: 12) {
                    MDSIcon("file-text").foregroundStyle(theme.accentText)
                    Button { preview = url } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(url.lastPathComponent).font(MDSFont.body(weight: .medium))
                            Text("Open preview").font(MDSFont.caption()).foregroundStyle(theme.secondary)
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.buttonStyle(.plain)
                    MDSIconButton(icon: "x", label: "Remove attachment") { self.url = nil }
                }.transition(motion.reduced ? .identity : .opacity)
            } else { MDSButton(title: String(memina: "Choose a file"), icon: "paperclip", role: .secondary) { importing = true } }
            if let error { Text(error).font(MDSFont.caption()).foregroundStyle(theme.danger) }
        }.frame(minHeight: 76, alignment: .leading).animation(motion.animation(), value: url)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                do {
                    let selected = try result.get()
                    let scoped = selected.startAccessingSecurityScopedResource()
                    defer { if scoped { selected.stopAccessingSecurityScopedResource() } }
                    let folder = FileManager.default.temporaryDirectory.appending(path: "memina-component-attachments", directoryHint: .isDirectory)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let target = folder.appending(path: UUID().uuidString + "-" + selected.lastPathComponent)
                    try FileManager.default.copyItem(at: selected, to: target)
                    url = target; error = nil
                } catch { self.error = String(memina: "Could not open the file. Choose it again.") }
            }
            .quickLookPreview($preview)
    }
}

struct MDSArrival: ViewModifier {
    var delay: Double = 0
    var enabled = true
    @Environment(\.mdsMotion) private var motion
    @State private var appeared = false
    func body(content: Content) -> some View {
        content.opacity(appeared || motion.reduced || !enabled ? 1 : 0.15).offset(y: appeared || motion.reduced || !enabled ? 0 : 6)
            .onAppear { withAnimation(enabled ? motion.animation(0.28)?.delay(motion.reduced ? 0 : delay) : nil) { appeared = true } }
    }
}

/// Fetch is supplied by the caller. Only new stable identities receive an arrival.
struct MDSPagedContent<Item: Identifiable, Row: View>: View {
    var initial: [Item]
    var fetch: ([Item]) async throws -> [Item]
    @ViewBuilder var row: (Item) -> Row
    @State private var items: [Item] = []
    @State private var appended = Set<Item.ID>()
    @State private var pending = false
    @State private var generation = UUID()
    @State private var task: Task<Void, Never>?
    @State private var error = false
    @State private var exhausted = false
    @Environment(\.mdsTheme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(MDSArrival(delay: min(0.08, Double(max(0, index - (items.count - appended.count))) * 0.04), enabled: appended.contains(item.id)))
                Rectangle().fill(theme.line).frame(height: 1)
            }
            HStack(spacing: 12) {
                MDSButton(title: error ? String(memina: "Retry") : String(memina: "Load more"), role: .secondary, busy: pending, action: load).disabled(exhausted)
                MDSTextAction(title: "Reset", action: reset)
            }.padding(.top, 20)
            if error { Text("Could not load more. Your existing content is still here.").font(MDSFont.caption()).foregroundStyle(theme.danger).padding(.top, 8) }
        }.onAppear { if items.isEmpty { items = initial } }.onDisappear { task?.cancel(); generation = UUID(); pending = false }
    }
    private func load() {
        guard !pending && !exhausted else { return }
        pending = true; error = false
        let token = generation, current = items
        task = Task {
            do {
                let result = try await fetch(current)
                guard !Task.isCancelled, token == generation else { return }
                let existing = Set(items.map(\.id)); let new = result.filter { !existing.contains($0.id) }
                appended = Set(new.map(\.id)); items.append(contentsOf: new); exhausted = new.isEmpty; pending = false
            } catch {
                guard !Task.isCancelled, token == generation else { return }; pending = false; self.error = true
            }
        }
    }
    private func reset() { task?.cancel(); generation = UUID(); items = initial; appended = []; pending = false; error = false; exhausted = false }
}

struct MDSDisclosure<Content: View>: View {
    var title: String
    @Binding var expanded: Bool
    @ViewBuilder var content: Content
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack { Text(title).meminaText(.button); Spacer(); MDSIcon("chevron-down", size: 20).rotationEffect(.degrees(expanded ? 180 : 0)) }.frame(minHeight: 44)
            }.buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded { content.padding(.vertical, 12).transition(.opacity.combined(with: .scale(scale: 1, anchor: .top))) }
        }.animation(motion.settle, value: expanded)
    }
}

struct MDSSwipeAction<Content: View>: View {
    var title: String
    var action: () -> Void
    @ViewBuilder var content: Content
    @State private var offset: CGFloat = 0
    @State private var start: CGFloat = 0
    @State private var tracking = false
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        ZStack(alignment: .trailing) {
            Button { offset = 0; action() } label: {
                VStack(spacing: 4) { MDSIcon("archive", size: 20); Text(title).meminaText(.button) }.frame(width: 72, height: 64)
            }.buttonStyle(.plain).foregroundStyle(theme.accentText).opacity(offset < -1 ? 1 : 0).allowsHitTesting(offset < -1)
                .accessibilityHidden(offset >= -1)
            content.frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).background(theme.page).offset(x: motion.reduced && tracking ? 0 : offset)
        }.clipped().contentShape(.rect)
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if !tracking { start = offset; tracking = true }
                offset = max(-72, min(0, start + value.translation.width))
            }.onEnded { _ in tracking = false; withAnimation(motion.settle) { offset = offset < -36 ? -72 : 0 } })
            .accessibilityAction(named: title, action)
    }
}
