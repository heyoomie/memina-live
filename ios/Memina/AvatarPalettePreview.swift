import SwiftUI

/// Explicitly authorized sample cards, kept in previews and the isolated demo store
private struct AvatarPalettePreview: View {
    @State private var tab = AppTab.people

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Avatar colors").bandFont(.profileName).foregroundStyle(Palette.ink)
                    Text("Same voice, six color directions")
                        .bandFont(.detail).foregroundStyle(Palette.muted)
                    ForEach(AvatarPalette.allCases) { palette in
                        let voice = UUID(uuidString: "A0000000-0000-0000-0000-000000000004")!
                        HStack(spacing: 18) {
                            PersonAvatar(recipe: AvatarRecipe(voiceID: voice, palette: palette), size: 82)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(palette.title).bandFont(.heading).foregroundStyle(Palette.ink)
                                Text(memina: "Speaker \(1)").bandFont(.detail).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                        }
                        .padding(18)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: SurfaceMetrics.cardRadius))
                    }
                }
                .padding(20)
            }
            MeminaBottomBar(selection: $tab, openAssistant: {})
        }
        .background(Palette.background.ignoresSafeArea())
        .environment(\.locale, Locale(identifier: "en_US"))
    }
}

#Preview("Avatar colors") { AvatarPalettePreview().preferredColorScheme(.dark) }
