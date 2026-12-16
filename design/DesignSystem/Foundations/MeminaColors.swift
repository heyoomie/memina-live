import SwiftUI

extension UIColor {
    nonisolated convenience init(hex: UInt) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Fixed inks for charts and textured illustrations.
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
    static var accent: Color { MeminaDesignAppearance.color(\.accent) }
    static var secondary: Color { MDSTheme.chartOrange }
    static var dataColors: [Color] {
        [MDSTheme.chartBlue, MDSTheme.chartOrange, Color(hex: MeminaReferenceColors.dataSilver), Color(hex: MeminaReferenceColors.dataQuiet)]
    }
}

/// The dark orb canvas uses these roles independently of the current appearance.
enum MeminaMobileColor {
    static var background: Color { MDSTheme.dark.page }
    static var ink: Color { MDSTheme.dark.text }
}

/// Pastels shared by avatars and the identity mesh.
nonisolated enum MeminaClayColors {
    static let terracotta: UInt32 = 0xDCA785
    static let sand: UInt32 = 0xE5C294
    static let mauve: UInt32 = 0xB99BA4
    static let sage: UInt32 = 0x9CBFB8
    static let blue: UInt32 = 0xA9B6D1
    static let stone: UInt32 = 0xC8C0B1
}
