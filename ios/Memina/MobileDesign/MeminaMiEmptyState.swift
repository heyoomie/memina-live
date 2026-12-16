import SwiftUI

/// Used inside an existing section. The section keeps its heading and controls.
struct MeminaEmptyCard: View {
    let title: Text

    var body: some View {
        title
            .meminaText(.caption)
            .foregroundStyle(T3LoginTheme.muted)
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, minHeight: 136)
            .overlay {
                MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer)
                    .strokeBorder(T3LoginTheme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

struct MeminaEmptyLookup: View {
    let title: Text
    @Binding var query: String

    var body: some View {
        VStack(spacing: 4) {
            MeminaEmptyCard(title: title)
            if !query.isEmpty {
                Button("Clear search") { query = "" }
                    .meminaText(.button)
                    .foregroundStyle(MeminaAppearance.accent)
                    .frame(minHeight: 44)
                    .buttonStyle(T3HomeControlStyle())
            }
        }
    }
}

/// Loading and failure are transient, so neither uses an empty card.
struct MeminaProgressMessage: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            T3OnboardingLoader(size: 16).accessibilityHidden(true)
            Text(verbatim: title).meminaText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(T3LoginTheme.muted)
    }
}

struct MeminaErrorMessage: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            T3LoginIcon(name: "triangle-alert", size: 16).foregroundStyle(T3LoginTheme.error)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).meminaText(.navigation)
                    .foregroundStyle(T3LoginTheme.text)
                if let detail {
                    Text(verbatim: detail).meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MeminaSummaryPlaceholder: View {
    let status: String?
    let message: String

    var body: some View {
        switch status {
        case "queued", "pending", "processing": MeminaProgressMessage(title: message)
        case "failed": MeminaErrorMessage(title: message)
        default: MeminaEmptyCard(title: Text(verbatim: message))
        }
    }
}

/// A shared, quiet empty page. Its caller owns the data state and any next action.
struct MeminaMiEmptyState: View {
    struct PageLayout {
        var viewportHeight: CGFloat
        var bottomInset: CGFloat
        /// Height occupied by controls before the empty state in the scroll content.
        var sectionTop: CGFloat = 0
    }

    let title: String
    let message: String
    var titleIdentifier = "mi-empty-title"
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var t3 = true
    enum Artwork {
        case people, talks, saved, search, chat
    }
    let artwork: Artwork
    var artworkWidth: CGFloat = 172
    var pageLayout: PageLayout? = nil
    private let illustrationHeight: CGFloat = 144

    private var topSpacing: CGFloat {
        guard let pageLayout else { return 28 }
        // Anchor the artwork to the page centre regardless of controls above or copy below it.
        let visibleCenter = (pageLayout.viewportHeight - pageLayout.bottomInset) / 2
        return max(28, visibleCenter - pageLayout.sectionTop - illustrationHeight / 2)
    }

    var body: some View {
        VStack(spacing: 0) {
            illustration.frame(height: illustrationHeight).padding(.bottom, 12)
            copy.frame(maxWidth: 320).padding(.horizontal, 12)
        }
        .multilineTextAlignment(.center)
        .padding(.top, topSpacing)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }

    private var illustration: some View {
        Group {
            switch artwork {
            case .chat: MeminaMiLiveMark(clip: .idle)
            case .people: MeminaMiLiveMark(clip: .people)
            case .talks: MeminaMiLiveMark(clip: .talks)
            case .search: MeminaMiLiveMark(clip: .search)
            case .saved: Image(decorative: "MiTalksTelescope").resizable().scaledToFit()
            }
        }
        .frame(width: artworkWidth, height: 126)
    }

    private var copy: some View {
        VStack(spacing: 0) {
            Text(title)
                .meminaText(.title)
                .foregroundStyle(t3 ? T3LoginTheme.text : MeminaPieceTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(titleIdentifier)
            if !message.isEmpty {
                Text(message)
                    .meminaText(.secondary)
                    .foregroundStyle(t3 ? T3LoginTheme.muted : MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            if let actionTitle, let action {
                Group {
                    if t3 {
                        Button(actionTitle, action: action)
                            .buttonStyle(T3LoginButtonStyle(variant: .outline, expands: false))
                    } else {
                        Button(actionTitle, action: action)
                            .buttonStyle(MDSActionStyle(role: .secondary))
                    }
                }
                .padding(.top, 24)
                .accessibilityIdentifier(titleIdentifier + "-action")
            }
        }
    }
}

#Preview("People") {
    MeminaMiEmptyState(title: "People you talk to",
                      message: "People you save from a talk will appear here.",
                      artwork: .people)
        .frame(maxHeight: .infinity).background(MeminaPieceTheme.background)
}
