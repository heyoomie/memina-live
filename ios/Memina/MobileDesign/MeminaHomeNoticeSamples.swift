import SwiftUI

struct MeminaHomeNoticeCard: View, Equatable {
    let notice: MeminaHomeNotice
    var showsContent = true
    var open: (() -> Void)?
    var dismiss: (() -> Void)?
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var showsActions = false

    private var actionsAnimation: Animation? { appReduced ? nil : .easeOut(duration: 0.17) }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.notice == rhs.notice && lhs.showsContent == rhs.showsContent
            && (lhs.open != nil) == (rhs.open != nil) && (lhs.dismiss != nil) == (rhs.dismiss != nil)
    }

    var body: some View {
        let shape = MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer)
        Group {
            if let open {
                Button(action: open) { surface(shape) }
                    .buttonStyle(MeminaSoftPressStyle())
                    .accessibilityLabel(Text(verbatim: notice.actionLabel))
                    .accessibilityHint(Text(verbatim: [notice.title, notice.detail].joined(separator: ", ")))
                    .accessibilityIdentifier("home-notice-open")
            } else {
                surface(shape).accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let dismiss {
                Button(action: dismiss) {
                    T3LoginIcon(name: "x", size: 16)
                        .foregroundStyle(MeminaT3.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(MeminaSoftPressStyle())
                .padding(4)
                .opacity(showsActions ? 1 : 0)
                .animation(actionsAnimation, value: showsActions)
                .accessibilityLabel(Text(memina: "Dismiss"))
                .accessibilityIdentifier("home-notice-dismiss")
            }
        }
        .onChange(of: open != nil || dismiss != nil, initial: true) { _, isFront in showsActions = isFront }
    }

    private func surface(_ shape: MeminaSquircle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                T3LoginIcon(name: notice.icon, size: 18)
                    .foregroundStyle(notice.rim.tint)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: notice.title)
                        .meminaText(.label)
                        .foregroundStyle(MeminaT3.text)
                        .modifier(MeminaHomePreviewLines(1, label: notice.title))
                    Text(verbatim: notice.detail)
                        .meminaText(.caption)
                        .foregroundStyle(MeminaT3.muted)
                        .modifier(MeminaHomePreviewLines(1, label: notice.detail))
                }
                .padding(.trailing, 30)
            }
            Spacer(minLength: 6)
            HStack(spacing: 3) {
                Text(verbatim: notice.actionLabel)
                    .meminaText(.badge)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                T3LoginIcon(name: "chevron-right", size: 11)
            }
            .foregroundStyle(notice.rim.tint)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .opacity(open != nil && showsActions ? 1 : 0)
            .animation(actionsAnimation, value: showsActions)
            .accessibilityHidden(true)
        }
        .opacity(showsContent ? 1 : 0)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(MeminaT3.surface, in: shape)
        .contentShape(shape)
        .overlay {
            MeminaHomeNoticeRim(shape: shape, finish: notice.rim)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MeminaHomeNoticeRim: View {
    enum Finish {
        case blue, amber, green, coral

        var tint: Color {
            switch self {
            case .blue: MeminaT3.link
            case .amber: MeminaT3.warning
            case .green: MeminaT3.success
            case .coral: MeminaT3.error
            }
        }

        var reflectedColor: Color {
            switch self {
            case .blue: tint.mix(with: MeminaT3.text, by: 0.33)
            case .amber: tint.mix(with: MeminaT3.text, by: 0.28)
            case .green: tint.mix(with: MeminaT3.warning, by: 0.25)
            case .coral: tint.mix(with: MeminaT3.warning, by: 0.25)
            }
        }

        var highlights: [Highlight] {
            switch self {
            case .blue:
                [Highlight(x: 0.10, y: 0, radius: 68, strength: 0.90),
                 Highlight(x: 0.61, y: 0, radius: 48, strength: 0.62),
                 Highlight(x: 0.99, y: 0.70, radius: 66, strength: 0.92),
                 Highlight(x: 0.62, y: 1, radius: 58, strength: 0.72),
                 Highlight(x: 0.28, y: 1, radius: 50, strength: 0.81),
                 Highlight(x: 0, y: 0.62, radius: 38, strength: 0.65)]
            case .amber, .coral:
                [Highlight(x: 0.03, y: 0.13, radius: 27, strength: 0.95),
                 Highlight(x: 0.36, y: 0, radius: 36, strength: 0.94),
                 Highlight(x: 0.79, y: 0, radius: 22, strength: 0.70),
                 Highlight(x: 1, y: 0.49, radius: 29, strength: 0.94),
                 Highlight(x: 0.65, y: 1, radius: 45, strength: 0.91),
                 Highlight(x: 0.14, y: 1, radius: 29, strength: 0.78)]
            case .green:
                [Highlight(x: 0.02, y: 0.57, radius: 72, strength: 0.90),
                 Highlight(x: 0.40, y: 0, radius: 69, strength: 0.69),
                 Highlight(x: 0.85, y: 0, radius: 79, strength: 0.87),
                 Highlight(x: 1, y: 0.68, radius: 46, strength: 0.72),
                 Highlight(x: 0.69, y: 1, radius: 61, strength: 0.73),
                 Highlight(x: 0.28, y: 1, radius: 84, strength: 0.85)]
            }
        }
    }

    struct Highlight {
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let strength: Double
    }

    let shape: any InsettableShape
    let finish: Finish

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            let tint = finish.tint
            let outerEdge = shape.inset(by: 0.625).path(in: bounds)
            let bevel = shape.inset(by: 2.5).path(in: bounds)
            let innerEdge = shape.inset(by: 4).path(in: bounds)

            context.stroke(bevel, with: .color(tint.opacity(0.11)), lineWidth: 5)
            context.stroke(innerEdge, with: .color(tint.opacity(0.20)), lineWidth: 1)
            context.stroke(outerEdge, with: .color(tint.opacity(0.48)), lineWidth: 1.25)

            for highlight in finish.highlights {
                let center = CGPoint(x: highlight.x * size.width, y: highlight.y * size.height)
                let gloss = Gradient(stops: [
                    .init(color: finish.reflectedColor.opacity(highlight.strength), location: 0),
                    .init(color: tint.opacity(highlight.strength * 0.54), location: 0.36),
                    .init(color: tint.opacity(0), location: 1)
                ])
                let shading = GraphicsContext.Shading.radialGradient(gloss, center: center,
                                                                     startRadius: 0, endRadius: highlight.radius)

                var reflected = context
                reflected.opacity = 0.23
                reflected.stroke(bevel, with: shading, lineWidth: 5)
                reflected.stroke(innerEdge, with: shading, lineWidth: 1)
                context.stroke(outerEdge, with: shading, lineWidth: 1.25)
            }
        }
    }
}
