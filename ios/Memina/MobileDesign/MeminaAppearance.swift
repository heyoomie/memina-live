import SwiftUI

/// Exact blue/coral base labels and sampled Slate200/300 from the supplied fourth image.
/// The slate base belongs to material depth, not small data marks on charcoal.
nonisolated enum MeminaReferenceColors {
    static let blue: UInt = 0x759EF2
    static let coral: UInt = 0xECA587
    static let slate: UInt = 0x4A5769
    static let mist: UInt = 0xF2F2F0
    static let dataSilver: UInt = 0xB6B7C0
    static let dataQuiet: UInt = 0x6B6F82
}

/// Interface accent follows the theme; data-series identity is theme independent.
enum MeminaAppearance {
    static var accentHex: UInt { MeminaT3.primaryHex }
    static var brandHex: UInt { accentHex }
    static var accent: Color { MeminaDesignAppearance.color(\.accent) }
    static var brand: Color { accent }
    static var secondary: Color { MDSTheme.chartOrange }
    static var dataColors: [Color] {
        [MDSTheme.chartBlue, MDSTheme.chartOrange, Color(hex: MeminaReferenceColors.dataSilver), Color(hex: MeminaReferenceColors.dataQuiet)]
    }
    // The current Thinking/composing orb retains the author's grayscale appearance.
    // This preference only belongs to historical exploratory particle variants.
    static let orbPalette: MeminaOrbPalette = .sage
}
