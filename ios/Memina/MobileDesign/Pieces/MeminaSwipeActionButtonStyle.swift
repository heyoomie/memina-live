import SwiftUI

/// Press feedback stays inside the segment so its edges continue to meet the rest of the card.
struct MeminaSwipeActionButtonStyle: ButtonStyle {
    let icon: String
    let fill: Color
    let ink: Color
    let minimumHeight: CGFloat
    let reveal: CGFloat
    let confirmsTap: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || confirmsTap
        let moves = pressed && !reduceMotion
        let glyphProgress = revealProgress(from: 0.28, to: 0.88)
        let labelProgress = revealProgress(from: 0.56, to: 1)
        VStack(spacing: 5) {
            MeminaSwipeActionGlyph(icon: icon, pressed: moves)
                .scaleEffect(0.78 + 0.22 * glyphProgress)
                .rotationEffect(.degrees(Double(-8 * (1 - glyphProgress))))
                .offset(y: -4 * (1 - glyphProgress))
                .opacity(Double(glyphProgress))
                .accessibilityHidden(true)
            configuration.label
                .meminaText(.badge)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .offset(y: (1 - labelProgress) * 6)
                .opacity(Double(labelProgress))
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 2)
        .scaleEffect(moves ? 0.96 : 1)
        .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: .infinity)
        .contentShape(.rect)
        .background {
            fill.overlay {
                T3LoginTheme.background.opacity(pressed ? 0.16 : 0)
            }
        }
        .animation(T3LoginTheme.transition, value: pressed)
    }

    private func revealProgress(from start: CGFloat, to end: CGFloat) -> CGFloat {
        guard !reduceMotion else { return 1 }
        let phase = min(1, max(0, (reveal - start) / (end - start)))
        return phase * phase * (3 - 2 * phase)
    }
}

private struct MeminaSwipeActionGlyph: View {
    let icon: String
    let pressed: Bool
    private let size: CGFloat = 18
    private var stroke: StrokeStyle {
        .init(lineWidth: 1.75 * size / 24, lineCap: .round, lineJoin: .round)
    }

    var body: some View {
        Group {
            switch icon {
            case "check":
                ZStack {
                    MeminaSwipeGlyphPath.check.stroke(style: stroke)
                        .opacity(pressed ? 0.2 : 1)
                        .animation(nil, value: pressed)
                    MeminaSwipeGlyphPath.check
                        .trim(from: 0, to: pressed ? 1 : 0)
                        .stroke(style: stroke)
                }
            case "calendar-days":
                let unit = size / 24
                ZStack {
                    T3LoginIcon(name: icon, size: size)
                    Circle()
                        .frame(width: 3.1, height: 3.1)
                        .position(x: (pressed ? 12 : 8) * unit, y: 14 * unit)
                }
            case "trash-2":
                ZStack {
                    MeminaSwipeGlyphPath.trashBody.stroke(style: stroke)
                    MeminaSwipeGlyphPath.trashLid.stroke(style: stroke)
                        .offset(y: pressed ? -2.5 : 0)
                }
            default:
                T3LoginIcon(name: icon, size: size)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The T3 check and trash SVG strokes, split so the check can draw and the lid can lift.
private enum MeminaSwipeGlyphPath: Shape {
    case check, trashBody, trashLid

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch self {
        case .check:
            path.addLines([CGPoint(x: 4, y: 12), CGPoint(x: 9, y: 17), CGPoint(x: 20, y: 6)])
        case .trashBody:
            path.move(to: CGPoint(x: 19, y: 6))
            path.addLine(to: CGPoint(x: 19, y: 20))
            path.addQuadCurve(to: CGPoint(x: 17, y: 22), control: CGPoint(x: 19, y: 22))
            path.addLine(to: CGPoint(x: 7, y: 22))
            path.addQuadCurve(to: CGPoint(x: 5, y: 20), control: CGPoint(x: 5, y: 22))
            path.addLine(to: CGPoint(x: 5, y: 6))
            for x in [CGFloat(10), 14] {
                path.move(to: CGPoint(x: x, y: 11))
                path.addLine(to: CGPoint(x: x, y: 17))
            }
        case .trashLid:
            path.addLines([CGPoint(x: 3, y: 6), CGPoint(x: 21, y: 6)])
            path.move(to: CGPoint(x: 8, y: 6))
            path.addLine(to: CGPoint(x: 8, y: 4))
            path.addQuadCurve(to: CGPoint(x: 10, y: 2), control: CGPoint(x: 8, y: 2))
            path.addLine(to: CGPoint(x: 14, y: 2))
            path.addQuadCurve(to: CGPoint(x: 16, y: 4), control: CGPoint(x: 16, y: 2))
            path.addLine(to: CGPoint(x: 16, y: 6))
        }
        return path.applying(CGAffineTransform(a: rect.width / 24, b: 0, c: 0, d: rect.height / 24,
                                              tx: rect.minX, ty: rect.minY))
    }
}
