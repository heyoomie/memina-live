import SwiftUI

/// Rolls a localized label in place after an app language choice commits.
struct MeminaOnboardingLanguageLabel: View {
    let resource: LocalizedStringResource
    let language: MeminaAppLanguage
    var alignment: Alignment = .leading
    var delay: Double = 0
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ resource: LocalizedStringResource, language: MeminaAppLanguage,
         alignment: Alignment = .leading, delay: Double = 0) {
        self.resource = resource
        self.language = language
        self.alignment = alignment
        self.delay = delay
    }

    var body: some View {
        let current = String(memina: resource, in: language)
        if reduced || typeSize.isAccessibilitySize {
            Text(verbatim: current)
        } else {
            ViewThatFits(in: .horizontal) {
                rollingLabel(current).fixedSize()
                Text(verbatim: current)
            }
            .accessibilityRepresentation { Text(verbatim: current) }
        }
    }

    private func rollingLabel(_ current: String) -> some View {
        let translations = MeminaAppLanguage.allCases.map { String(memina: resource, in: $0) }
        return ZStack(alignment: alignment) {
            // Hold the widest localized size so the header and progress line keep their positions.
            ForEach(Array(Set(translations)).sorted(), id: \.self) { translation in
                Text(verbatim: translation).hidden().accessibilityHidden(true)
            }
        }
        .overlay(alignment: alignment) {
            ZStack(alignment: alignment) {
                Text(verbatim: current)
                    .id(current)
                    .transition(LanguageGlyphTransition())
            }
            .animation(.linear(duration: 0.46).delay(delay), value: current)
            .accessibilityHidden(true)
        }
        .clipped()
    }
}

private struct LanguageGlyphTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.textRenderer(LanguageGlyphRenderer(phase: phase.value))
    }
}

private struct LanguageGlyphRenderer: TextRenderer {
    var phase: Double

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard phase != 0 else {
            for line in layout { context.draw(line) }
            return
        }
        let entering = phase < 0
        let progress = entering ? 1 + phase : phase

        for line in layout {
            let glyphs = line.flatMap { $0 }
            let stagger = 0.25
            let travel = line.typographicBounds.rect.height * 0.85
            for (index, glyph) in glyphs.enumerated() {
                let offset = stagger * Double(index) / Double(max(1, glyphs.count - 1))
                let local = min(1, max(0, (progress - offset) / (1 - stagger)))
                let eased = local * local * (3 - 2 * local)
                let hidden = entering ? 1 - eased : eased
                guard hidden < 1 else { continue }
                var layer = context
                layer.opacity = 1 - hidden
                layer.translateBy(x: 0, y: (entering ? travel : -travel) * hidden)
                layer.draw(glyph)
            }
        }
    }
}
