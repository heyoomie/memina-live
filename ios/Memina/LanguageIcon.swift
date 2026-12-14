import SwiftUI

/// Bundled vector artwork, not a platform emoji or a network image
struct LanguageIcon: View {
    let language: ConversationLanguage
    var size: CGFloat = 18
    var showsFullFlag = false

    var body: some View {
        let displaySize = size * 0.86
        let radius = showsFullFlag ? 0 : displaySize * 0.16
        Image(language.flagAsset)
            .resizable()
            .aspectRatio(contentMode: showsFullFlag ? .fit : .fill)
            .frame(width: displaySize * 1.5, height: displaySize)
            .clipShape(.rect(cornerRadius: radius))
            .overlay {
                if !showsFullFlag {
                    RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.line, lineWidth: 0.5)
                }
            }
            .accessibilityLabel("\(language.title) conversations")
    }
}
