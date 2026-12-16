import SwiftUI
import UIKit

/// Quiet bottom feedback shared by the Talks list and the talk detail.
struct MeminaTalkNotice: View {
    let text: String
    /// The notice settles out of glyphs as it arrives, like Copied on a button.
    @State private var shown = 0
    var body: some View {
        Text(text).meminaText(.secondary)
            .foregroundStyle(MeminaT3.text)
            .fixedSize(horizontal: false, vertical: true)
            .meminaGlyphDecode(trigger: "\(shown) \(text)", duration: 0.3)
            .task { shown += 1 }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .meminaPanel()
            .allowsHitTesting(false).accessibilityIdentifier("talk-menu-notice")
    }
}

/// Brief, non-interactive confirmation for an action that completed.
struct MeminaCompactToast: View {
    let title: Text
    let icon: String
    let accent: Color

    var body: some View {
        HStack(spacing: 8) {
            T3LoginIcon(name: icon, size: 13)
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            title.meminaText(.counter)
                .foregroundStyle(T3LoginTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(T3LoginTheme.raised, in: Capsule())
        .overlay { Capsule().strokeBorder(T3LoginTheme.border) }
        .shadow(color: .black.opacity(0.5), radius: 10, y: 3)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}

/// One notice behaviour for every Talks surface: it appears above the given inset, is read
/// by VoiceOver once, and leaves after two seconds unless a newer notice replaces it.
private struct MeminaTalkNoticeHost: ViewModifier {
    @Binding var notice: String?
    let bottom: CGFloat
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var revision = 0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice {
                    MeminaTalkNotice(text: notice)
                        .padding(.horizontal, 16).padding(.bottom, bottom)
                        .transition(MeminaMotion.noticeTransition(reduced: reduceMotion))
                }
            }
            .animation(reduceMotion ? nil : MeminaMotion.notice, value: notice)
            .onChange(of: notice) { _, text in
                guard let text else { return }
                revision += 1
                AccessibilityNotification.Announcement(text).post()
            }
            .task(id: revision) {
                guard notice != nil else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                notice = nil
            }
    }
}

extension View {
    func meminaTalkNotice(_ notice: Binding<String?>, bottom: CGFloat) -> some View {
        modifier(MeminaTalkNoticeHost(notice: notice, bottom: bottom))
    }
}

/// Shared outcomes of the talk actions, so the list and the detail say the same thing.
enum MeminaTalkActions {
    static func copyTranscript(_ voices: TalkVoicesContent) -> String {
        UIPasteboard.general.string = voices.transcriptText()
        return String(memina: "Transcript copied")
    }

    static func bookmarkNotice(saved: Bool, wasBookmarked: Bool) -> String {
        saved ? (wasBookmarked ? String(memina: "Bookmark removed") : String(memina: "Talk saved")) : String(memina: "Could not save bookmark")
    }
}
