import SwiftUI

/// The one text field look shared by sign-in, the onboarding name step and account settings:
/// a caption label above the MDS input surface, and an optional message line below that
/// reserves the height of its longest message so validation never moves the form.
/// The caller owns focus, validation and submission.
struct MeminaAccountField<Content: View>: View {
    let label: LocalizedStringResource
    var focused = false
    var error: String? = nil
    /// Every message this field can show; their height is reserved even before validation.
    var messages: [String] = []
    var messageIdentifier: String? = nil
    /// Focuses the input when the padding around it is tapped.
    var focus: (() -> Void)? = nil
    @ViewBuilder var content: Content
    @Environment(\.mdsTheme) private var theme
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The input carries the same name for VoiceOver, so the visible label is not read twice.
            Text(memina: label).font(MeminaPieceFont.caption)
                .foregroundStyle(error != nil ? theme.danger : focused ? theme.accentText : theme.secondary)
                .accessibilityHidden(true)
            content
                .font(MeminaPieceFont.body)
                .tint(MeminaPieceTheme.ice)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(MDSInputSurface(focused: focused, invalid: error != nil))
                .contentShape(.rect)
                .onTapGesture { focus?() }
            if !messages.isEmpty || error != nil {
                // The warning sign tells an error from a focused field, whose accent is close in hue.
                // Its width is always held, so a message wraps the same before and after it shows.
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    MDSIcon("alert-triangle", size: 13)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1.5 }
                        .opacity(error == nil ? 0 : 1)
                    ZStack(alignment: .topLeading) {
                        ForEach(messages, id: \.self) { Text($0).hidden().accessibilityHidden(true) }
                        if let error {
                            Text(error).accessibilityIdentifier(messageIdentifier ?? "")
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(MeminaPieceFont.caption)
                .foregroundStyle(theme.danger)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: focused)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: error)
    }
}

/// The same surface for a lone input that has its label elsewhere, such as an authenticator code.
struct MeminaAccountTextField: ViewModifier {
    var focused = false
    var invalid = false
    func body(content: Content) -> some View {
        content.font(MeminaPieceFont.body).tint(MeminaPieceTheme.ice)
            .modifier(MDSInputSurface(focused: focused, invalid: invalid))
    }
}
