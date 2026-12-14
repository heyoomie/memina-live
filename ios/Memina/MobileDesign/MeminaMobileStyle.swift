import SwiftUI

/// Legacy names kept by the dark orb, chart and mobile study canvases. Every neutral is an MDS dark
/// role, so there is one token source; the two chart hues have no MDS role and stay as data colors.
enum MeminaMobileColor {
    static var background: Color { MDSTheme.dark.page }
    static var shell: Color { MDSTheme.dark.surface2 }
    static var surface: Color { MDSTheme.dark.surface }
    static var control: Color { MDSTheme.dark.surface2 }
    static var ink: Color { MDSTheme.dark.text }
    static var muted: Color { MDSTheme.dark.secondary }
    static var line: Color { MDSTheme.dark.line }
    static var accent: Color { MeminaAppearance.accent }
    static let sage = Color(hex: 0xA9DCB7)
    static let butter = Color(hex: 0xFFD976)
}
