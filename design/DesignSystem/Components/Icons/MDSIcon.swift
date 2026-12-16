import SwiftUI

struct MDSIcon: View {
    let name: String
    var size: CGFloat = 24
    init(_ name: String, size: CGFloat = 24) { self.name = name; self.size = size }
    /// Select the bundled T3 glyph when the product has a matching drawing.
    private static let t3Aliases = [
        "adjustments-horizontal": "sliders-horizontal", "alert-triangle": "triangle-alert", "align-left": "text-align-start",
        "arrow-back-up": "undo-2", "arrow-forward-up": "redo-2", "bookmarks": "book-marked",
        "bulb": "lightbulb", "calendar-event": "calendar-days", "chart-bar": "chart-no-axes-column-increasing",
        "columns": "columns-2", "dashboard": "layout-dashboard", "device-laptop": "laptop",
        "device-mobile": "smartphone", "device-watch": "watch", "dots": "ellipsis",
        "dots-vertical": "ellipsis-vertical", "exclamation-mark": "circle-alert", "help-circle": "circle-question-mark",
        "home": "house", "info-circle": "info", "lifebuoy": "life-buoy",
        "list-check": "list-checks", "mail-opened": "mail-open", "menu-2": "menu",
        "microphone": "mic", "note": "sticky-note", "photo": "image",
        "player-pause": "pause", "player-play": "play", "player-stop": "square",
        "privacy-lock": "shield-lock", "refresh": "rotate-cw", "school": "graduation-cap",
        "square-check": "square-check-big", "tools": "wrench", "typography": "type",
        "user-circle": "circle-user-round", "wave-sine": "activity", "waveform": "audio-lines",
        "world": "globe",
    ]
    private static var t3Names: [String: String] = [:]
    private static func t3Asset(for name: String) -> String? {
        if let cached = t3Names[name] { return cached.isEmpty ? nil : cached }
        let candidate = "T3Login-" + (t3Aliases[name] ?? name)
        let found = UIImage(named: candidate) != nil
        t3Names[name] = found ? candidate : ""
        return found ? candidate : nil
    }
    static func asset(for name: String) -> String { t3Asset(for: name) ?? "MDS-" + name }
    var body: some View {
        Image(Self.asset(for: name)).renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}
