import SwiftUI
import UIKit

/// One original passage with timestamp, identity correction, and copy actions.
struct MeminaTranscriptMessage: View {
    let line: ProfileTranscriptLine
    let voice: TalkVoicesContent.Voice?
    let showsIdentity: Bool
    let playing: Bool
    let referenced: Bool
    let onSeek: () -> Void
    var onCorrectSpeaker: ((CGRect) -> Void)?
    let onCopied: () -> Void
    var grouped = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var timeWidth = 48.0
    @ScaledMetric(relativeTo: .caption2) private var avatarSize: CGFloat = 20
    @State private var identityFrame = MeminaTalkFrameBox()
    @State private var copyRevision = 0

    private var overlap: Bool { TalkVoicesContent.isUnresolvedOverlap(line) }
    private var name: String { overlap ? String(memina: "Overlapping voices") : voice?.name ?? String(memina: "Unknown speaker") }
    private var qualification: String? {
        if overlap { return String(memina: "Voices not separated") }
        let parts = [line.identityStatus == "candidate" ? String(memina: "Possible match") : nil,
                     line.overlapResolved == true ? String(memina: "Simultaneous speech") : nil,
                     line.needsReview == true ? String(memina: "Unclear speech, check the audio") : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        let highlighted = playing || referenced
        layout {
            if !grouped { timeButton }
            VStack(alignment: .leading, spacing: 4) {
                if grouped {
                    let identityLayout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
                    identityLayout {
                        if showsIdentity { speaker }
                        timeButton
                    }
                } else if showsIdentity { speaker }
                VStack(alignment: .leading, spacing: 0) {
                    Text(line.text).meminaText(.body).meminaBalancedLines()
                        .foregroundStyle(grouped && playing ? T3LoginTheme.link : T3LoginTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("talk-message-text-\(line.id)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .onLongPressGesture(minimumDuration: 0.38, maximumDistance: 12, perform: copyMessage)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("talk-message-bubble-\(line.id)")
                if let qualification {
                    Text(qualification).meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, grouped ? 0 : 10)
        }
        .padding(.leading, grouped ? 10 : 4)
        .padding(.trailing, grouped ? 0 : 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted && !grouped ? T3LoginTheme.input.opacity(0.72) : .clear,
                    in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control))
        .overlay(alignment: .leading) {
            if grouped {
                Capsule().fill(highlighted ? T3LoginTheme.primary : T3LoginTheme.border)
                    .frame(width: 2).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(highlighted ? .isSelected : [])
        .accessibilityIdentifier("talk-line-\(line.id)")
        .accessibilityAction(named: "Copy message", copyMessage)
        .accessibilityAction(named: Text("Open at \(TalkVoicesContent.spokenTime(line.offset))"), onSeek)
        .modifier(MeminaChangeSpeakerAction(available: onCorrectSpeaker != nil) { onCorrectSpeaker?(identityFrame.rect) })
        .sensoryFeedback(.success, trigger: copyRevision)
    }

    private var timeButton: some View {
        Button(action: onSeek) {
            Text(TalkVoicesContent.timestamp(line.offset))
                .meminaText(.counter).monospacedDigit()
                .foregroundStyle(T3LoginTheme.muted)
                .fixedSize()
                .padding(.top, grouped ? 0 : 10)
                .frame(minWidth: grouped ? 44 : timeWidth, minHeight: 44, alignment: grouped ? .leading : .topLeading)
                .padding(.leading, grouped ? 0 : 4)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(visualHeight: grouped ? 24 : 36, hoverFeedback: !grouped))
        .accessibilityLabel(String(memina: "Open at \(TalkVoicesContent.spokenTime(line.offset))"))
        .accessibilityIdentifier("talk-message-time-\(line.id)")
    }

    @ViewBuilder private var speaker: some View {
        let size = min(avatarSize, 32)
        let label = HStack(spacing: 6) {
            if let voice, !overlap {
                PersonAvatar(recipe: voice.avatar, photoData: voice.photoData, size: size)
            } else {
                T3LoginIcon(name: "users", size: size * 0.6)
                    .foregroundStyle(T3LoginTheme.muted)
                    .frame(width: size, height: size)
                    .background(T3LoginTheme.input, in: RoundedRectangle(cornerRadius: size * 0.31))
                    .accessibilityHidden(true)
            }
            Text(name).meminaText(.counter).meminaBalancedLines()
                .foregroundStyle(T3LoginTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let onCorrectSpeaker {
            Button { onCorrectSpeaker(identityFrame.rect) } label: {
                label.frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(visualHeight: 24))
            .meminaTrackFrame(identityFrame)
            .padding(.vertical, typeSize.isAccessibilitySize ? 0 : (size - 44) / 2)
            .accessibilityHint("Change speaker")
            .accessibilityIdentifier("talk-message-speaker-\(line.id)")
        } else {
            label.accessibilityIdentifier("talk-message-speaker-\(line.id)")
        }
    }

    private func copyMessage() {
        UIPasteboard.general.string = line.text
        onCopied()
        copyRevision += 1
    }
}

private struct MeminaChangeSpeakerAction: ViewModifier {
    let available: Bool
    let change: () -> Void
    func body(content: Content) -> some View {
        if available { content.accessibilityAction(named: "Change speaker", change) }
        else { content }
    }
}
