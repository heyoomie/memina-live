import SwiftUI

struct MeminaChatIconButton: View {
    let icon: String
    let label: LocalizedStringResource
    let identifier: String
    var action: () -> Void
    init(_ icon: String, label: LocalizedStringResource, identifier: String, action: @escaping () -> Void) {
        self.icon = icon; self.label = label; self.identifier = identifier; self.action = action
    }
    var body: some View {
        Button(action: action) {
            T3ChatIcon(icon, size: 20, scales: false)
                .foregroundStyle(T3LoginTheme.muted)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityLabel(Text(memina: label))
        .accessibilityIdentifier(identifier)
    }

}

struct MeminaMiVoiceMeter: View {
    var level: Double
    var active: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<16, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(active && Double(index) / 16 < level ? T3LoginTheme.primary : T3LoginTheme.control)
                    .frame(width: 3, height: 4 + CGFloat(index % 4) * 2)
            }
        }
        .frame(height: 12).accessibilityHidden(true)
    }
}

struct MeminaChatHistoryView: View {
    var chat: MeminaChatModel
    var onBack: () -> Void
    var onSelect: (UUID) -> Void
    var onNew: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let panelInset: CGFloat = 6
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                MeminaChatIconButton("chevron.left", label: "Back to chat", identifier: "chat-history-back", action: onBack)
                Text("Chats").meminaText(.section).foregroundStyle(T3LoginTheme.text)
                Spacer(minLength: 0)
                MeminaChatIconButton("plus", label: "New chat", identifier: "chat-history-new", action: onNew)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            if chat.conversations.isEmpty {
                GeometryReader { viewport in
                    ScrollView {
                        MeminaMiEmptyState(title: String(memina: "No chats yet"),
                            message: String(memina: "Start a chat with Mi. You can return to it here."),
                            titleIdentifier: "chat-history-empty", actionTitle: String(memina: "Start a chat"),
                            action: onNew, artwork: .chat, artworkWidth: 132)
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height)
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        MeminaPagedRows(chat.orderedConversations, identifier: "chat-history-load-more") { conversation in
                            row(conversation)
                        }
                    }
                    .padding(panelInset)
                    .background(T3LoginTheme.surface, in: .rect(cornerRadius: MeminaMobileCorners.largeContainer))
                    .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.largeContainer).strokeBorder(T3LoginTheme.border) }
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
                    .frame(maxWidth: 620).frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("chat-history-list")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T3LoginTheme.background.ignoresSafeArea())
    }
    private func row(_ conversation: MeminaChatModel.Conversation) -> some View {
        let closed = conversation.isReadOnly(at: .now)
        let selected = conversation.id == chat.selectedID
        let timestamp = conversation.isLegacy ? "" : ProfileCopy.date(conversation.updatedAt, format: "dd/MM HH:mm")
        let replying = chat.isReplying(in: conversation.id)
        let radius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.largeContainer, inset: panelInset)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                 : AnyLayout(HStackLayout(spacing: 12))
        return Button { onSelect(conversation.id) } label: {
            layout {
                MeminaChatTitle(title: conversation.title, replying: replying).meminaText(.secondary)
                    .foregroundStyle(T3LoginTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if replying {
                    // The reply keeps loading here after you switch chats.
                    HStack(spacing: 6) {
                        Circle().fill(T3LoginTheme.primary).frame(width: 6, height: 6)
                        Text("Replying").meminaText(.counter)
                    }
                    .foregroundStyle(MeminaT3.link).fixedSize()
                    .accessibilityIdentifier("chat-history-replying")
                }
                Text(timestamp).meminaText(.caption).monospacedDigit()
                    .foregroundStyle(T3LoginTheme.muted).fixedSize()
                if !typeSize.isAccessibilitySize {
                    T3ChatIcon("chevron.right", size: 16, scales: false)
                        .foregroundStyle(T3LoginTheme.muted).accessibilityHidden(true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(selected: selected, radius: radius))
        .accessibilityLabel(conversation.title)
        .accessibilityValue(replying ? "Mi is replying" : closed ? "Read-only" : "Open for messages")
        .accessibilityHint(timestamp)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("chat-history-row-\(conversation.id)")
    }
}
