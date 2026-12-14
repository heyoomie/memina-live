import SwiftUI

/// Shared mobile T3 colors and the approved Sora typeface.
enum MeminaDesignAppearance {
    static func color(_ role: KeyPath<MDSTheme, Color>) -> Color { MDSTheme.adaptive(role) }
    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        MDSFont.text(size, relativeTo: style, weight: weight)
    }
}
