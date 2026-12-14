import SwiftUI
import Observation
import UIKit

@Observable final class MeminaHomeTalkActionState {
    struct Target { let id: UUID; let frame: CGRect }
    struct Share: Identifiable { let id = UUID(); let text: String }
    var target: Target?
    var deleting: UUID?
    var share: Share?
    var notice: String?
    var error: String?

    func show(id: UUID, frame: CGRect) {
        error = nil
        target = Target(id: id, frame: frame)
    }
}

enum MeminaHomeTalkSharing {
    static func canShare(_ talk: ProfileTalk) -> Bool {
        talk.transcript.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            || (talk.summaryStatus == "completed" && !talk.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    static func text(talk: ProfileTalk, people: [PersonProfile], owner: AccountProfile) -> String? {
        let body: String
        if talk.transcript.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            body = TalkVoicesContent(talk: talk, people: people, owner: owner, includePortraits: false).transcriptText()
        } else if talk.summaryStatus == "completed", !talk.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body = talk.summary
        } else { return nil }
        return "\(TalkCardContent(talk: talk, people: people).title)\n\(ProfileCopy.date(talk.startedAt, format: "MMM d, yyyy HH:mm"))\n\(ConversationDuration.text(talk.duration))\n\n\(body)"
    }
}

/// T3 menu/dialog styling with the existing shared bookmark and deletion operations.
struct MeminaHomeTalkActionHost: ViewModifier {
    let state: MeminaHomeTalkActionState
    let session: AppSession
    let bottomInset: CGFloat
    @Environment(\.scenePhase) private var phase
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var store: PeopleStore { session.people }
    private var deleteAllowed: Bool { session.usesOwnLibrary && !store.isDemo && !session.activeCapture.isBusy }
    private var deleteReason: String {
        !session.usesOwnLibrary || store.isDemo
            ? String(memina: LocalizedStringResource("Deletion is available in your library", table: "HomeLatest"))
            : String(memina: LocalizedStringResource("Wait for the current recording to finish", table: "HomeLatest"))
    }

    func body(content: Content) -> some View {
        @Bindable var state = state
        content
            .accessibilityHidden(state.target != nil || state.deleting != nil)
            .overlay {
                GeometryReader { geometry in
                    if let target = state.target, let talk = store.profileTalks.first(where: { $0.id == target.id }) {
                        let origin = geometry.frame(in: .global).origin
                        MeminaHomeTalkMenu(talk: talk, anchor: target.frame.offsetBy(dx: -origin.x, dy: -origin.y),
                            stage: geometry.size, deleteAllowed: deleteAllowed, deleteReason: deleteReason,
                            shareAllowed: MeminaHomeTalkSharing.canShare(talk),
                            close: { state.target = nil },
                            bookmark: {
                                state.target = nil
                                state.notice = MeminaTalkActions.bookmarkNotice(saved: store.toggleTalkBookmark(talk.id), wasBookmarked: talk.isBookmarked == true)
                            }, share: {
                                guard let text = shareText(talk) else { return }
                                state.target = nil
                                state.share = .init(text: text)
                            }, delete: {
                                state.target = nil
                                state.error = nil
                                state.deleting = talk.id
                            })
                    }
                }
            }
            .overlay {
                if let id = state.deleting, let talk = store.profileTalks.first(where: { $0.id == id }) {
                    MeminaHomeTalkDeletion(talk: talk, error: state.error,
                        cancel: { state.deleting = nil; state.error = nil }, confirm: { delete(talk) })
                }
            }
            .overlay(alignment: .bottom) {
                if let notice = state.notice {
                    Text(notice).meminaText(.navigation)
                        .foregroundStyle(T3LoginTheme.text)
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
                        .overlay { MeminaSquircle(cornerRadius: MeminaMobileCorners.container).strokeBorder(T3LoginTheme.border, lineWidth: 1) }
                        .padding(.horizontal, 16).padding(.bottom, bottomInset + 12)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("home-talk-action-notice")
                        .transition(.opacity)
                }
            }
            .sheet(item: $state.share) { share in MeminaHomeTalkShareSheet(text: share.text) }
            .animation(appReduced ? nil : MeminaMotion.panel, value: state.target?.id)
            .animation(appReduced ? nil : T3LoginTheme.transition, value: state.deleting)
            .onChange(of: state.notice) { _, notice in
                if let notice { AccessibilityNotification.Announcement(notice).post() }
            }
            .task(id: state.notice) {
                guard state.notice != nil else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                state.notice = nil
            }
            .onChange(of: phase) { _, phase in
                if phase != .active { state.target = nil; state.deleting = nil }
            }
            .onChange(of: store.revision) { _, _ in
                if let id = state.target?.id, !store.profileTalks.contains(where: { $0.id == id }) { state.target = nil }
                if let id = state.deleting, !store.profileTalks.contains(where: { $0.id == id }) { state.deleting = nil }
            }
            .onDisappear { state.target = nil; state.deleting = nil; state.notice = nil }
    }

    private func shareText(_ talk: ProfileTalk) -> String? {
        MeminaHomeTalkSharing.text(talk: talk, people: store.people, owner: session.account.profile)
    }

    private func delete(_ talk: ProfileTalk) {
        guard deleteAllowed else { state.error = deleteReason; return }
        let wasViewed = store.viewedTalkIDs.contains(talk.id)
        let hasRecording = session.pendingRecordings.contains { $0.talkID == talk.id }
        guard store.deleteProfileTalk(talk.id, keepsAudio: hasRecording) else {
            state.error = String(memina: "Could not delete this talk"); return
        }
        if hasRecording, !session.activeCapture.removeRecording(talk.id, store: store) {
            _ = store.saveProfileTalk(talk)
            if wasViewed { store.markTalkViewed(talk.id) }
            state.error = String(memina: "Could not delete this talk")
            return
        }
        state.deleting = nil
        state.notice = String(memina: "Talk deleted")
    }
}

private struct MeminaHomeTalkMenu: View {
    private let panelInset: CGFloat = 4
    let talk: ProfileTalk
    let anchor: CGRect
    let stage: CGSize
    let deleteAllowed: Bool
    let deleteReason: String
    let shareAllowed: Bool
    let close: () -> Void
    let bookmark: () -> Void
    let share: () -> Void
    let delete: () -> Void
    @State private var panelHeight: CGFloat = 148
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var width: CGFloat { min(256, max(44, stage.width - 32)) }
    private var left: CGFloat { max(16, min(stage.width - width - 16, anchor.maxX - width)) }
    private var top: CGFloat {
        let below = anchor.maxY + 4
        if below + panelHeight <= stage.height - 16 { return below }
        return max(16, min(stage.height - panelHeight - 16, anchor.minY - panelHeight - 4))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: close) { Color.clear.contentShape(.rect) }
                .buttonStyle(.plain).ignoresSafeArea()
                .accessibilityLabel("Close actions").accessibilityIdentifier("home-talk-menu-dismiss")
            VStack(spacing: 0) {
                action(talk.isBookmarked == true ? String(memina: "Remove bookmark") : String(memina: "Save talk"),
                       icon: "bookmark", id: "bookmark", perform: bookmark)
                    .accessibilityFocused($focused)
                action(String(memina: LocalizedStringResource("Share talk", table: "HomeLatest")), icon: "share-2", id: "share", perform: share)
                    .disabled(!shareAllowed)
                Rectangle().fill(T3LoginTheme.border).frame(height: 1).padding(.vertical, 4)
                action(String(memina: "Delete talk"), icon: "trash-2", id: "delete", destructive: true, perform: delete)
                    .disabled(!deleteAllowed)
                if !deleteAllowed {
                    Text(deleteReason).meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.bottom, 8)
                }
            }
            .padding(panelInset).frame(width: width)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
            .overlay { MeminaSquircle(cornerRadius: MeminaMobileCorners.container).strokeBorder(T3LoginTheme.border, lineWidth: 1) }
            .background { MeminaSquircle(cornerRadius: MeminaMobileCorners.container).fill(.black.opacity(0.8)).padding(18).blur(radius: 22).offset(y: 18) }
            .meminaHomeArrival(.row, on: .mount)
            .offset(x: left, y: top)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home-talk-menu")
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear { focused = true }
        .transition(appReduced ? .identity : .opacity)
    }

    private func action(_ title: String, icon: String, id: String, destructive: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                T3LoginIcon(name: icon, size: 18)
                Text(title).meminaText(.button)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive ? T3LoginTheme.error : T3LoginTheme.text)
            .padding(.horizontal, 8).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: panelInset)))
        .accessibilityIdentifier("home-talk-menu-\(id)")
        .meminaHomeArrival(.label, order: id == "bookmark" ? 1 : id == "share" ? 2 : 3, on: .mount)
    }
}

private struct MeminaHomeTalkDeletion: View {
    private let panelInset: CGFloat = 16
    let talk: ProfileTalk
    let error: String?
    let cancel: () -> Void
    let confirm: () -> Void
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        ZStack {
            T3LoginTheme.background.opacity(0.64).ignoresSafeArea().onTapGesture(perform: cancel).accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }.scrollBounceBehavior(.basedOnSize)
            }
            .padding(24).frame(maxWidth: 440)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, cancel)
        .onAppear { focused = true }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Delete talk").meminaText(.section)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
            Text(TalkCardContent(talk: talk, people: []).title).meminaText(.navigation)
                .fixedSize(horizontal: false, vertical: true)
            Text("This removes it from your iPhone\nThe server keeps any copy it already received")
                .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).meminaText(.secondary).foregroundStyle(T3LoginTheme.error) }
            HStack(spacing: 8) {
                control(String(memina: "Keep"), destructive: false, id: "home-talk-delete-cancel", action: cancel)
                control(String(memina: "Delete"), destructive: true, id: "home-talk-delete-confirm", action: confirm)
            }
        }
        .foregroundStyle(T3LoginTheme.text).padding(panelInset)
        .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer))
        .overlay { MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer).strokeBorder(T3LoginTheme.border, lineWidth: 1) }
        .accessibilityElement(children: .contain).accessibilityIdentifier("home-talk-delete-dialog")
    }

    private func control(_ title: String, destructive: Bool, id: String, action: @escaping () -> Void) -> some View {
        let radius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.largeContainer, inset: panelInset)
        return Button(action: action) {
            Text(title).meminaText(.button)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(destructive ? T3LoginTheme.error : T3LoginTheme.text)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44)
                .background(destructive ? T3LoginTheme.error.opacity(0.04) : T3LoginTheme.input.opacity(0.32), in: MeminaSquircle(cornerRadius: radius))
                .overlay { MeminaSquircle(cornerRadius: radius).strokeBorder(destructive ? T3LoginTheme.error.opacity(0.32) : T3LoginTheme.input, lineWidth: 1) }
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: radius))
        .accessibilityIdentifier(id)
    }
}

/// The system sharing service owns destination selection and final sending.
private struct MeminaHomeTalkShareSheet: UIViewControllerRepresentable {
    let text: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
