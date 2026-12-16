import SwiftUI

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
        return MDSIcon.asset(for: glyph)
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
