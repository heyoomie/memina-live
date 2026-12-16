import SwiftUI
import UIKit

/// Compatibility names backed by the approved MDS semantic roles.
enum MeminaPieceTheme {
    static var background: Color { MeminaDesignAppearance.color(\.page) }
    static var surface: Color { MeminaDesignAppearance.color(\.surface) }
    static var raised: Color { MeminaDesignAppearance.color(\.raised) }
    // This legacy name denotes a fill, whereas MDSTheme.control is a border.
    static var control: Color { MeminaDesignAppearance.color(\.surface2) }
    static var text: Color { MeminaDesignAppearance.color(\.text) }
    static var muted: Color { MeminaDesignAppearance.color(\.secondary) }
    // The third text level, below muted: times, durations and labels of numbers.
    static var quiet: Color { MeminaDesignAppearance.color(\.muted) }
    static var ink: Color { MeminaDesignAppearance.color(\.onAccent) }
    // Source-compatible legacy name; the selected interface accent follows MeminaAppearance.
    static var ice: Color { MeminaAppearance.accent }
    // Status colors are MDS roles; there is one danger red across the app.
    static var error: Color { MeminaDesignAppearance.color(\.danger) }
    static var success: Color { MeminaDesignAppearance.color(\.success) }
    static var warning: Color { MeminaDesignAppearance.color(\.warning) }
}

enum MeminaPieceFont {
    static var body: Font { MeminaTextRole.body.font }
    static var headline: Font { MeminaTextRole.section.font }
    static var title3: Font { MeminaTextRole.title.font }
    static var largeTitle: Font { MeminaTextRole.screenTitle.font }
    static var subheadline: Font { MeminaTextRole.secondary.font }
    static var footnote: Font { MeminaTextRole.secondary.font }
    static var caption: Font { MeminaTextRole.caption.font }
    static var caption2: Font { MeminaTextRole.caption.font }
    static func fixed(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        MDSFont.fixed(size, weight: weight)
    }

    @MainActor static func ui(_ size: CGFloat, style: UIFont.TextStyle, traits: UITraitCollection? = nil) -> UIFont {
        let font = UIFont(name: MDSFont.family, size: size) ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font, compatibleWith: traits)
    }
}

private struct MeminaPieceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

private struct MeminaUserMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var meminaUserReduceMotion: Bool {
        get { self[MeminaUserMotionKey.self] }
        set { self[MeminaUserMotionKey.self] = newValue }
    }

    var meminaPieceReduceMotion: Bool {
        get { self[MeminaPieceMotionKey.self] || accessibilityReduceMotion || meminaUserReduceMotion }
        set { self[MeminaPieceMotionKey.self] = newValue }
    }
}
