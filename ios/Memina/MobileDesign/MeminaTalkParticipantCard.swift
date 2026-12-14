import SwiftUI

/// A participant in the expanded list, with a separate action to correct their identity.
struct MeminaTalkParticipantCard: View {
    let voice: TalkVoicesContent.Voice
    let stats: MeminaTalkParticipantStats
    var openProfile: (() -> Void)? = nil
    var openSettings: ((CGRect) -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 24
    /// Read only when the correction action is tapped.
    @State private var settingsFrame = MeminaTalkFrameBox()

    var body: some View {
        HStack(spacing: 2) {
            if let openProfile {
                Button(action: openProfile) { identity }
                    .buttonStyle(T3HomeControlStyle(visualHeight: 36))
                    .accessibilityHint("Open person")
                    .accessibilityIdentifier("talk-overview-person-\(voice.id)")
            } else {
                identity.accessibilityIdentifier("talk-overview-voice-\(voice.id)")
            }
            Button { openSettings?(settingsFrame.rect) } label: {
                Text(memina: LocalizedStringResource("Change", table: "Talks"))
                    .meminaText(.button)
                    .foregroundStyle(T3LoginTheme.text)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(visualHeight: 36))
            .disabled(openSettings == nil)
            .meminaTrackFrame(settingsFrame)
            .accessibilityLabel("Actions for \(voice.name)")
            .accessibilityIdentifier("talk-participant-settings-\(voice.id)")
        }
        .padding(.leading, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle().fill(T3LoginTheme.border).frame(height: 1).allowsHitTesting(false).accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-overview-participant-\(voice.id)")
    }

    private var identity: some View {
        let textLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return HStack(spacing: 10) {
            PersonAvatar(recipe: voice.avatar, photoData: voice.photoData, size: avatarSize)
            textLayout {
                Text(voice.name)
                    .meminaText(.label).meminaBalancedLines()
                    .foregroundStyle(T3LoginTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                    if voice.suggested {
                        // A quiet qualification instead of a bare question mark after the name.
                        Text("possible match")
                            .meminaText(.caption)
                            .foregroundStyle(T3LoginTheme.muted)
                            .fixedSize()
                    }
                    if let share = stats.recordingShare {
                        Text("\(share)% of talk")
                            .meminaText(.counter)
                            .monospacedDigit()
                            .foregroundStyle(T3LoginTheme.muted)
                            .fixedSize()
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        let identity = voice.name + ", " + voice.status
        guard let share = stats.recordingShare else { return identity + ", " + String(memina: "speaking percentage unavailable") }
        return identity + ", " + String(memina: "\(share) percent of talk")
    }
}
