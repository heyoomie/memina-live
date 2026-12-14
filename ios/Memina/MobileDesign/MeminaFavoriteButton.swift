import SwiftUI

enum MeminaLikeStyle { static let color = Color(hex: 0xFF453A) }

struct MeminaFavoriteGlyph: View {
    var isOn: Bool
    var size: CGFloat = 20
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            MeminaPieceIcon("heart", size: size).opacity(isOn ? 0 : 1)
            MeminaPieceIcon("heart.fill", size: size)
                .opacity(isOn ? 1 : 0)
                .scaleEffect(reduceMotion ? 1 : isOn ? 1 : 0.86)
        }
        // The like arrives with a small bounce and leaves without one.
        .animation(reduceMotion ? .easeOut(duration: 0.16) : isOn ? .spring(duration: 0.28, bounce: 0.12) : .easeInOut(duration: 0.3), value: isOn)
    }
}

struct MeminaFavoriteButton: View {
    let isOn: Bool
    var identifier = ""
    let action: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            MeminaFavoriteGlyph(isOn: isOn)
                .foregroundStyle(MeminaLikeStyle.color)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(MeminaSoftPressStyle())
        .animation(reduceMotion ? .easeOut(duration: 0.16) : .easeOut(duration: 0.2), value: isOn)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(isOn ? "Remove like" : "Like person")
        .accessibilityValue(isOn ? "Liked" : "Not liked")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
