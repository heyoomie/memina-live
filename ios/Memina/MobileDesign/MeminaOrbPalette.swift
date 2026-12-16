import SwiftUI

enum MeminaOrbStyle: String, CaseIterable, Identifiable {
    case thinking = "Thinking"
    case particles = "Particles"
    case thought = "Thought"
    case glass = "Glass"
    var id: String { rawValue }
}

enum MeminaOrbBackground: String, CaseIterable {
    case black = "Black"
    case palette = "Palette"
}

/// Exploratory palettes for the component canvas, not a new approved app theme
enum MeminaOrbPalette: String, CaseIterable, Identifiable {
    case ice = "Ice"
    case opal = "Opal"
    case aurora = "Aurora"
    case ocean = "Ocean"
    case lilac = "Lilac"
    case amber = "Amber"
    case rose = "Rose"
    case red = "Red"
    case harbor = "Harbor"
    case mint = "Mint"
    case sage = "Sage"
    case jade = "Jade"

    var id: String { rawValue }
    var accentHex: UInt {
        switch self {
        case .harbor: 0x7BC8C8
        case .jade: 0x73E6CB
        default: swatches[0]
        }
    }
    var accent: Color { Color(hex: accentHex) }

    var swatches: [UInt] {
        switch self {
        case .ice: [0xADDFFF, 0xDCEEFF, 0xF3F7FF]
        case .opal: [0xC7BCFF, 0xB6F3D1, 0xFFF0E5]
        case .aurora: [0x66E6BE, 0x92C5FF, 0xE2FFF4]
        case .ocean: [0x73B8FF, 0x74E6ED, 0xDFF8FF]
        case .lilac: [0xBCA7FF, 0xE0B4EE, 0xF3E9FF]
        case .amber: [0xF6BF67, 0xFFC7A0, 0xFFF2D7]
        case .rose: [0xF5A6C8, 0xFFD0AD, 0xFFECEF]
        case .red: [0xFF0000, 0xFF7063, 0xFFE2D9]
        case .harbor: [0xBF092F, 0x132440, 0x16476A, 0x3B9797]
        case .mint: [0xADEBB3, 0x9EB8A0, 0x58855C, 0x0D3311]
        case .sage: [0x98A869, 0xC2D685, 0xE7FF9E, 0x535C39]
        case .jade: [0x00674F, 0x73E6CB, 0x3EBB9E, 0x0A3C30]
        }
    }

    var description: String {
        switch self {
        case .ice: "Ice blue and silver"
        case .opal: "Lavender and mint"
        case .aurora: "Mint and periwinkle"
        case .ocean: "Blue and cyan"
        case .lilac: "Violet and soft pink"
        case .amber: "Honey and warm white"
        case .rose: "Rose and peach"
        case .red: "Original red comparison"
        case .harbor: "Burgundy and deep teal"
        case .mint: "Soft mint and forest"
        case .sage: "Sage and pale lime"
        case .jade: "Emerald and seafoam"
        }
    }

    var theme: MeminaOrbTheme {
        switch self {
        case .ice: .init(0x101820, 0x192530, 0x2B3D4A, 0x4D6475, 0xB1C4D1)
        case .opal: .init(0x191620, 0x252230, 0x393348, 0x655F75, 0xC7BED2)
        case .aurora: .init(0x0D211D, 0x18332D, 0x254B41, 0x4E796A, 0xB7D5C9)
        case .ocean: .init(0x0E1D2A, 0x192E40, 0x294459, 0x4F6D84, 0xB8CCD9)
        case .lilac: .init(0x1B1528, 0x2A213A, 0x423353, 0x706083, 0xD0C1DC)
        case .amber: .init(0x251D11, 0x352A1A, 0x51402A, 0x806C48, 0xD9C9AE)
        case .rose: .init(0x28191E, 0x3A252C, 0x553840, 0x805E66, 0xDCC1C7)
        case .red: .init(0x211315, 0x311C1F, 0x4A2B30, 0x785157, 0xDBBFC2)
        case .harbor: .init(0x132440, 0x16476A, 0x235C78, 0x3B9797, 0xC1D5DC)
        case .mint: .init(0x102218, 0x1D3526, 0x304D39, 0x587961, 0xC0D6C3)
        case .sage: .init(0x222616, 0x323B26, 0x465138, 0x707D55, 0xD3D9BE)
        case .jade: .init(0x00221A, 0x0A3C30, 0x155543, 0x397D65, 0xB4DACD)
        }
    }

    // Emission is calibrated for the existing bloom and tone mapping
    // UI swatches above describe the color family rather than literal shader output
    var emission: MeminaOrbEmission {
        switch self {
        case .ice:
            .init(particle: [0.79, 0.90, 1], secondary: [0.79, 0.90, 1],
                  halo: [0.70, 0.80, 0.94], core: [0.79, 0.90, 1], exposure: [1.80, 1.94, 2.18])
        case .opal:
            .init(particle: [0.65, 0.42, 1], secondary: [0.40, 1, 0.73],
                  halo: [0.32, 0.28, 0.58], core: [1, 0.88, 0.76], exposure: [1.9, 1.9, 2.0])
        case .aurora:
            .init(particle: [0.12, 1, 0.57], secondary: [0.20, 0.43, 1],
                  halo: [0.05, 0.52, 0.40], core: [0.70, 1, 0.88], exposure: [1.95, 1.95, 2.05])
        case .ocean:
            .init(particle: [0.14, 0.38, 1], secondary: [0.08, 0.88, 1],
                  halo: [0.04, 0.23, 0.62], core: [0.65, 0.88, 1], exposure: [1.95, 1.95, 2.05])
        case .lilac:
            .init(particle: [0.47, 0.22, 1], secondary: [0.85, 0.36, 0.75],
                  halo: [0.28, 0.10, 0.55], core: [0.88, 0.72, 1], exposure: [2.0, 1.95, 2.05])
        case .amber:
            .init(particle: [1, 0.47, 0.12], secondary: [1, 0.66, 0.34],
                  halo: [0.60, 0.22, 0.035], core: [1, 0.88, 0.57], exposure: [2.0, 1.95, 1.95])
        case .rose:
            .init(particle: [1, 0.24, 0.50], secondary: [1, 0.52, 0.22],
                  halo: [0.60, 0.08, 0.22], core: [1, 0.75, 0.65], exposure: [2.0, 1.95, 1.95])
        case .red:
            .init(particle: [1, 0.105, 0.09], secondary: [1, 0.105, 0.09],
                  halo: [1, 0.008, 0.016], core: [1, 0.17, 0.14], exposure: [2.05, 1.94, 1.95])
        case .harbor:
            .init(particle: [0.05, 0.42, 0.45], secondary: [0.65, 0.012, 0.06],
                  halo: [0.045, 0.10, 0.22], core: [0.65, 0.86, 0.86], exposure: [1.95, 2.0, 2.1])
        case .mint:
            .init(particle: [0.40, 1, 0.48], secondary: [0.55, 0.86, 0.62],
                  halo: [0.13, 0.43, 0.21], core: [0.82, 1, 0.86], exposure: [1.95, 1.9, 1.95])
        case .sage:
            .init(particle: [0.48, 0.64, 0.25], secondary: [0.73, 0.89, 0.39],
                  halo: [0.24, 0.31, 0.12], core: [0.94, 1, 0.76], exposure: [1.9, 1.9, 1.85])
        case .jade:
            .init(particle: [0.02, 0.80, 0.34], secondary: [0.18, 1, 0.70],
                  halo: [0.025, 0.32, 0.15], core: [0.60, 1, 0.78], exposure: [1.95, 1.95, 1.95])
        }
    }
}

struct MeminaOrbTheme {
    let backgroundHex: UInt
    let surfaceHex: UInt
    let controlHex: UInt
    let borderHex: UInt
    let mutedHex: UInt
    var background: Color { Color(hex: backgroundHex) }
    var surface: Color { Color(hex: surfaceHex) }
    var control: Color { Color(hex: controlHex) }
    var border: Color { Color(hex: borderHex) }
    var muted: Color { Color(hex: mutedHex) }
    static let neutral = Self(0x101010, 0x1A1A1A, 0x303030, 0x393939, 0xB6B4AF)

    init(_ background: UInt, _ surface: UInt, _ control: UInt, _ border: UInt, _ muted: UInt) {
        backgroundHex = background
        surfaceHex = surface
        controlHex = control
        borderHex = border
        mutedHex = muted
    }
}

/// Five 16-byte vectors matching meminaParticle::Palette in Metal
struct MeminaOrbEmission {
    var particle: SIMD4<Float>
    var secondary: SIMD4<Float>
    var halo: SIMD4<Float>
    var core: SIMD4<Float>
    var exposure: SIMD4<Float>

    init(particle: SIMD3<Float>, secondary: SIMD3<Float>, halo: SIMD3<Float>,
         core: SIMD3<Float>, exposure: SIMD3<Float>) {
        self.particle = SIMD4(particle, 0)
        self.secondary = SIMD4(secondary, 0)
        self.halo = SIMD4(halo, 0)
        self.core = SIMD4(core, 0)
        self.exposure = SIMD4(exposure, 0)
    }
}

struct MeminaOrbPalettePicker: View {
    @Binding var selection: MeminaOrbPalette
    var theme: MeminaOrbTheme = .neutral
    var onSelect: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                     count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 8) {
                ForEach(MeminaOrbPalette.allCases) { palette in
                    Button {
                        selection = palette
                        onSelect()
                    } label: {
                        VStack(spacing: 8) {
                            HStack(spacing: 0) {
                                ForEach(palette.swatches.indices, id: \.self) { index in
                                    Rectangle().fill(Color(hex: palette.swatches[index]))
                                }
                            }
                            .frame(width: 42, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .accessibilityHidden(true)
                            Text(palette.rawValue)
                                .bandFont(.label)
                                .foregroundStyle(MeminaMobileColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(selection == palette ? theme.control : .clear,
                                    in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(selection == palette ? theme.muted : .clear, lineWidth: 1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MeminaButtonGestureFeedbackStyle())
                    .accessibilityLabel("\(palette.rawValue) palette")
                    .accessibilityValue(palette.description)
                    .accessibilityAddTraits(selection == palette ? .isSelected : [])
                    .accessibilityIdentifier("orb-palette-\(palette.rawValue.lowercased())")
                }
            }
            Text(selection.description)
                .bandFont(.label)
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("orb-palette-description")
        }
        .frame(maxWidth: 360)
    }
}

struct MeminaOrbChoicePicker<Choice: CaseIterable & Hashable & RawRepresentable>: View where Choice.RawValue == String {
    @Binding var selection: Choice
    var theme: MeminaOrbTheme
    var identifier: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(Array(Choice.allCases), id: \.self) { option in
                Button { selection = option } label: {
                    Text(option.rawValue)
                        .bandFont(.label)
                        .foregroundStyle(selection == option ? MeminaMobileColor.ink : theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.horizontal, 4)
                        .background(selection == option ? theme.control : .clear,
                                    in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(MeminaButtonGestureFeedbackStyle())
                .accessibilityLabel("\(option.rawValue) \(identifier)")
                .accessibilityAddTraits(selection == option ? .isSelected : [])
                .accessibilityIdentifier("orb-\(identifier)-\(option.rawValue.lowercased())")
            }
        }
        .padding(4)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}
