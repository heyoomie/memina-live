import SwiftUI

/// Native adaptation of the T3 default-dark chat, using the shared T3 tokens.
struct T3ChatIcon: View {
    let name: String
    var size: CGFloat = 20
    var scales = true
    @ScaledMetric private var scaledSize: CGFloat

    init(_ name: String, size: CGFloat = 20, scales: Bool = true) {
        self.name = name
        self.size = size
        self.scales = scales
        _scaledSize = ScaledMetric(wrappedValue: size)
    }

    private var asset: String {
        switch name {
        case "menu-2": "menu"
        case "adjustments-horizontal": "sliders-horizontal"
        case "xmark": "x"
        case "chevron.left": "chevron-left"
        case "chevron.right": "chevron-right"
        case "chevron.down": "chevron-down"
        case "arrow.right": "arrow-right"
        case "arrow.clockwise": "rotate-cw"
        case "doc.on.doc": "copy"
        case "checkmark": "check"
        case "microphone": "mic"
        case "player-play": "play"
        case "player-pause": "pause"
        case "calendar-event": "calendar-days"
        case "list-check": "list-checks"
        case "calendar": "calendar-days"
        case "checklist": "list-checks"
        case "note.text": "file-text"
        default: name
        }
    }

    var body: some View {
        T3LoginIcon(name: asset, size: scales ? scaledSize : size)
            .accessibilityHidden(true)
    }
}

/// T3's 14 × 14 send glyph. New reply uses the same stroke facing down.
struct T3ChatArrow: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 7, y: 11.5))
            path.addLine(to: CGPoint(x: 7, y: 2.5))
            path.move(to: CGPoint(x: 3, y: 6.5))
            path.addLine(to: CGPoint(x: 7, y: 2.5))
            path.addLine(to: CGPoint(x: 11, y: 6.5))
        }
        .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

struct MeminaCloseGlyph: View {
    let size: CGFloat

    var body: some View {
        let start = size / 4
        let end = size - start
        Path { path in
            path.move(to: CGPoint(x: start, y: start))
            path.addLine(to: CGPoint(x: end, y: end))
            path.move(to: CGPoint(x: end, y: start))
            path.addLine(to: CGPoint(x: start, y: end))
        }
        .stroke(style: StrokeStyle(lineWidth: size * 2.25 / 24, lineCap: .round))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct T3ChatLabel: View {
    let title: String
    let icon: String
    init(_ title: String, icon: String) { self.title = title; self.icon = icon }
    var body: some View {
        HStack(spacing: 6) {
            T3ChatIcon(icon, size: 16)
            Text(title)
        }
        .frame(minHeight: 44)
    }
}

/// Existing chart series retain their order using the audited default CSS palette.
enum T3ChatChartColors {
    static let warning = Color(hex: 0xFE9A00)
    static let series = [T3LoginTheme.primary, warning, T3LoginTheme.success, T3LoginTheme.muted]
}

/// Scoped to Assistant so shared pagination keeps each caller's design system.
private struct T3ChatControlsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var t3ChatControls: Bool {
        get { self[T3ChatControlsKey.self] }
        set { self[T3ChatControlsKey.self] = newValue }
    }
}
