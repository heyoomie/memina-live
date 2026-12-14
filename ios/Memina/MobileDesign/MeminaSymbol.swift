import SwiftUI

/// Memina's original content symbols. Navigation and utility controls remain Tabler.
enum MeminaSymbolKind: String, CaseIterable, Identifiable {
    case task, meeting, decision, message, reminder, summary
    var id: String { rawValue }

    var title: String {
        switch self {
        case .task: String(memina: "Tasks")
        case .meeting: String(memina: "Meetings")
        case .decision: String(memina: "Decisions")
        case .message: String(memina: "Messages")
        case .reminder: String(memina: "Reminders")
        case .summary: String(memina: "Summary")
        }
    }

    var meaning: String {
        switch self {
        case .task: String(memina: "Something to do")
        case .meeting: String(memina: "A time to come together")
        case .decision: String(memina: "A direction you agreed on")
        case .message: String(memina: "Words ready to share")
        case .reminder: String(memina: "Something to return to")
        case .summary: String(memina: "The essentials of a talk")
        }
    }

    var clayHex: UInt32 {
        switch self {
        case .task: MeminaClayColors.terracotta
        case .meeting, .summary: MeminaClayColors.blue
        case .decision: MeminaClayColors.sage
        case .message: MeminaClayColors.mauve
        case .reminder: MeminaClayColors.stone
        }
    }

    var color: Color { Color(hex: UInt(clayHex)) }
}

enum MeminaSymbolStyle: String, CaseIterable {
    case flat, relief
    var title: String { self == .flat ? "Flat" : "3D" }
}

/// Two optical masters, one silhouette. The relief is drawn from vectors in code.
/// Intrinsic footprint never changes with style; no looping motion or bitmap dependency.
struct MeminaSymbol: View {
    let kind: MeminaSymbolKind
    var size: CGFloat = 20
    var style: MeminaSymbolStyle = .relief
    var monochrome = false
    @Environment(\.displayScale) private var displayScale

    private var glyph: some View {
        Image("MeminaSymbol-\(kind.rawValue)-\(size <= 18 ? 16 : 24)")
            .renderingMode(.template).resizable().scaledToFit()
    }

    var body: some View {
        let ink = monochrome ? MeminaPieceTheme.text : kind.color
        let relief = style == .relief
        let depth = max(0.7, size * 0.045)
        let steps = max(3, Int(ceil(depth * displayScale)))
        ZStack {
            if relief {
                // At most one physical pixel between layers keeps diagonals continuous.
                ForEach(1...steps, id: \.self) { layer in
                    glyph.foregroundStyle(ink.mix(with: .black, by: 0.53))
                        .offset(x: depth * CGFloat(steps + 1 - layer) / CGFloat(steps),
                                y: depth * CGFloat(steps + 1 - layer) / CGFloat(steps))
                }
            }
            glyph.foregroundStyle(relief
                ? LinearGradient(colors: [ink.mix(with: .white, by: 0.24), ink, ink.mix(with: .black, by: 0.17)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
                : LinearGradient(colors: [ink, ink], startPoint: .top, endPoint: .bottom))
            if relief {
                // Subtract a shifted mask to light only the upper edge of the face.
                glyph.foregroundStyle(ink.mix(with: .white, by: 0.55))
                    .mask {
                        ZStack {
                            glyph
                            glyph.offset(x: size * 0.012, y: max(0.45, size * 0.016))
                                .blendMode(.destinationOut)
                        }.compositingGroup()
                    }
            }
        }
        .padding(relief ? max(0.5, size * 0.035) : 0)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
