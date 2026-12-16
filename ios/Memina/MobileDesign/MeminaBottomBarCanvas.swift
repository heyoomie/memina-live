import SwiftUI

#if DEBUG
/// Component canvas only: destination names make selection visible without new screens
struct MeminaBottomBarCanvas: View {
    @State private var selection: AppTab = .home
    @State private var assistantTapped = false
    @State private var palette: MeminaOrbPalette = .ice
    @State private var orbStyle: MeminaOrbStyle = .particles
    @State private var backgroundMode: MeminaOrbBackground = .black
    var largeText = false
    var compact = false
    var reducedMotion = false
    var orbDetail = false
    var initialPalette: MeminaOrbPalette = .ice
    var initialOrbStyle: MeminaOrbStyle = .particles
    private var theme: MeminaOrbTheme { backgroundMode == .black ? .neutral : palette.theme }

    var body: some View {
        stage
            .frame(maxWidth: compact ? 320 : .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.background.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .environment(\.locale, Locale(identifier: "en_US"))
            .dynamicTypeSize(largeText ? .accessibility3 : .large)
            .onAppear {
                palette = initialPalette
                orbStyle = initialOrbStyle
            }
    }

    private var stage: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 20) {
                    MeminaAssistantOrb(size: orbDetail ? 240 : 160,
                                       palette: palette, style: orbStyle, reduceMotionOverride: reducedMotion)
                    MeminaOrbChoicePicker(selection: $orbStyle, theme: theme, identifier: "style")
                        .frame(maxWidth: 360)
                    MeminaOrbChoicePicker(selection: $backgroundMode, theme: theme, identifier: "background")
                        .frame(maxWidth: 360)
                    MeminaOrbPalettePicker(selection: $palette, theme: theme)
                    Text(assistantTapped ? "Memina" : selection.title)
                        .bandFont(.label)
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("navigation-preview-selection")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .frame(minHeight: geometry.size.height)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MeminaBottomBar(selection: $selection, openAssistant: { assistantTapped.toggle() },
                            reduceMotionOverride: reducedMotion)
        }
        .onChange(of: selection) { assistantTapped = false }
    }
}

#Preview("Bottom bar") { MeminaBottomBarCanvas() }
#Preview("Large text") { MeminaBottomBarCanvas(largeText: true, initialPalette: .mint) }
#Preview("Compact width") { MeminaBottomBarCanvas(compact: true, initialPalette: .sage) }
#Preview("Reduce Motion") { MeminaBottomBarCanvas(reducedMotion: true, initialPalette: .jade) }
#Preview("Particle orb detail") { MeminaBottomBarCanvas(orbDetail: true) }
#Preview("Thought orb") { MeminaBottomBarCanvas(initialPalette: .mint, initialOrbStyle: .thought) }
#Preview("Glass orb") { MeminaBottomBarCanvas(initialPalette: .jade, initialOrbStyle: .glass) }
#endif
