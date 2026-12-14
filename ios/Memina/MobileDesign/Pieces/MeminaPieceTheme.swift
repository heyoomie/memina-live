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

/// Preserve stored names and resolve interface glyphs through the shared T3 catalogue.
struct MeminaPieceIcon: View {
    let name: String
    private let scales: Bool
    private let baseSize: CGFloat
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 20

    init(_ name: String, size: CGFloat = 20, scales: Bool = true) {
        self.name = name
        self.scales = scales
        self.baseSize = size
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    static func asset(_ name: String) -> String {
        let mapping = [
            "heart": "heart", "heart.fill": "heart-filled", "bookmark": "bookmark", "bookmark.fill": "bookmark-filled",
            "checkmark": "check", "xmark": "x", "xmark.circle.fill": "circle-x", "exclamationmark": "exclamation-mark",
            "chevron.backward": "chevron-left", "chevron.forward": "chevron-right",
            "chevron.left": "chevron-left", "chevron.right": "chevron-right", "chevron.down": "chevron-down",
            "arrow.clockwise": "refresh", "doc.on.doc": "copy", "sparkle": "sparkles", "info": "info-circle",
            "house": "home", "house.fill": "home", "person.2": "users",
            "tray": "inbox", "envelope": "mail", "envelope.open": "mail-opened", "trash": "trash",
            "archivebox": "archive", "pin": "pin", "plus": "plus", "arrow.right": "arrow-right",
            "moon.zzz": "moon", "gearshape": "settings", "magnifyingglass": "search",
            "shield-lock": "privacy-lock"
        ]
        let glyph = mapping[name] ?? name
        if let asset = MDSIcon.t3Asset(for: glyph) { return asset }
        return MDSIcon.isBundled(glyph) ? "MDS-" + glyph : "PieceTabler-" + glyph
    }

    var body: some View {
        Image(Self.asset(name)).renderingMode(.template).resizable().scaledToFit()
            .frame(width: scales ? size : baseSize, height: scales ? size : baseSize).accessibilityHidden(true)
    }
}

struct MeminaPieceLabel: View {
    let title: String
    let icon: String
    init(_ title: String, icon: String) { self.title = title; self.icon = icon }
    var body: some View {
        Label { Text(title) } icon: { MeminaPieceIcon(icon, size: 18) }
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
