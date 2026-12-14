import SwiftUI
import CoreText

/// Semantic T3 roles for product components and their existing compatibility adapters.
struct MDSTheme: Equatable {
    var dark: Bool
    static let dark = Self(dark: true)
    static let light = Self(dark: false)
    static let chartBlue = Color(mdsHex: 0x759EF2)
    static let chartOrange = Color(mdsHex: 0xECA587)
    var page: Color { dark ? MeminaT3.background : Color(mdsHex: 0xFCFCFC) }
    var surface: Color { dark ? MeminaT3.surface : .white }
    var surface2: Color { dark ? MeminaT3.raised : Color(mdsHex: 0xF4F4F5) }
    var raised: Color { dark ? MeminaT3.raised : Color(mdsHex: 0xFAFAFA) }
    var text: Color { dark ? MeminaT3.text : Color(mdsHex: 0x27272A) }
    var secondary: Color { dark ? MeminaT3.muted : Color(mdsHex: 0x71717B) }
    var muted: Color { dark ? Color(mdsHex: 0x818181) : Color(mdsHex: 0x71717B) }
    var line: Color { dark ? MeminaT3.border : Color(mdsHex: 0xE4E4E7) }
    var control: Color { dark ? MeminaT3.input : Color(mdsHex: 0xD4D4D8) }
    var accent: Color { dark ? MeminaT3.primary : Color(mdsHex: 0x1B4ED8) }
    var accentText: Color { dark ? MeminaT3.link : accent }
    var wash: Color { Color(mdsHex: dark ? 0x121B34 : 0xE0E6F7) }
    var onAccent: Color { .white }
    var danger: Color { dark ? MeminaT3.error : Color(mdsHex: 0xC10007) }
    var success: Color { dark ? MeminaT3.success : Color(mdsHex: 0x007A55) }
    var warning: Color { dark ? MeminaT3.warning : Color(mdsHex: 0xBB4D00) }

    /// The single source for static color APIs: the same semantic role in either theme.
    static func adaptive(_ role: KeyPath<MDSTheme, Color>) -> Color {
        let light = UIColor(Self.light[keyPath: role])
        let dark = UIColor(Self.dark[keyPath: role])
        // UIKit resolves dynamic colors off the main thread, so the provider must not inherit main-actor isolation
        return Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light })
    }
}

extension Color {
    init(mdsHex: UInt32) {
        self.init(.sRGB, red: Double((mdsHex >> 16) & 255) / 255,
                  green: Double((mdsHex >> 8) & 255) / 255, blue: Double(mdsHex & 255) / 255, opacity: 1)
    }
}

nonisolated enum MDSFont {
    static let family = "Sora-Regular"
    static func name(_ weight: Font.Weight) -> String {
        if weight == .semibold || weight == .bold || weight == .heavy || weight == .black { return "Sora-SemiBold" }
        return weight == .medium ? "Sora-Medium" : "Sora-Regular"
    }
    static func text(_ size: CGFloat, relativeTo style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .custom(name(weight), size: size, relativeTo: style)
    }
    static func fixed(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(name(weight), fixedSize: size)
    }
    static func body(_ size: CGFloat = 16, weight: Font.Weight = .regular) -> Font {
        text(size, relativeTo: .body, weight: weight)
    }
    static func caption(_ size: CGFloat = 14) -> Font {
        text(size, relativeTo: .caption)
    }
    static let title = MeminaTextRole.screenTitle.font
}

struct MDSMotion: Equatable {
    static let pressDuration = 0.14
    var reduced = false
    var slow = false
    func animation(_ seconds: Double = 0.2) -> Animation? {
        reduced ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: seconds * (slow ? 4 : 1))
    }
    var press: Animation? { animation(Self.pressDuration) }
    var settle: Animation? { animation(0.28) }
    var exit: Animation? { animation(0.16) }
    var panel: Animation? { reduced ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: slow ? 1.12 : 0.28) }
    var arrival: AnyTransition { reduced ? .identity : .opacity.combined(with: .offset(y: 6)) }
}

extension EnvironmentValues {
    @Entry var mdsTheme = MDSTheme.dark
    @Entry var mdsMotion = MDSMotion()
}

/// Supplies new components without replacing the behavior of controls awaiting migration.
struct MDSAppFoundation: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    func body(content: Content) -> some View {
        let theme = scheme == .dark ? MDSTheme.dark : .light
        content.environment(\.mdsTheme, theme)
            .environment(\.mdsMotion, MDSMotion(reduced: reduced || voiceOver))
            .font(MDSFont.text(16, relativeTo: .body))
            .tint(theme.accentText)
    }
}

struct MDSScope: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.meminaPieceReduceMotion) private var systemReduced
    var reduced = false
    var slow = false
    func body(content: Content) -> some View {
        let theme = scheme == .dark ? MDSTheme.dark : .light
        content.environment(\.mdsTheme, theme)
            .environment(\.mdsMotion, MDSMotion(reduced: reduced || systemReduced || UIAccessibility.isVoiceOverRunning, slow: slow))
            .font(MDSFont.body()).foregroundStyle(theme.text).tint(theme.accentText)
            .buttonStyle(.plain)
    }
}

/// Accent surface for existing MDS controls, including the pressed state.
struct MDSGlow: View {
    @Environment(\.mdsTheme) private var theme
    var radius: CGFloat = MeminaMobileCorners.control
    var pressed = false
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(theme.accent.opacity(pressed ? 0.9 : 1))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct MDSIcon: View {
    let name: String
    var size: CGFloat = 24
    init(_ name: String, size: CGFloat = 24) { self.name = name; self.size = size }
    private static var bundled: [String: Bool] = [:]
    static func isBundled(_ name: String) -> Bool {
        if let known = bundled[name] { return known }
        let found = UIImage(named: "MDS-" + name) != nil
        bundled[name] = found
        return found
    }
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
    static func t3Asset(for name: String) -> String? {
        if let cached = t3Names[name] { return cached.isEmpty ? nil : cached }
        let candidate = "T3Login-" + (t3Aliases[name] ?? name)
        let found = UIImage(named: candidate) != nil
        t3Names[name] = found ? candidate : ""
        return found ? candidate : nil
    }
    var body: some View {
        Image(Self.t3Asset(for: name) ?? "MDS-" + name).renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct MDSPanel<Content: View>: View {
    @Environment(\.mdsTheme) private var theme
    @ViewBuilder var content: Content
    var body: some View {
        content.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .meminaPanel(fill: theme.surface)
    }
}
