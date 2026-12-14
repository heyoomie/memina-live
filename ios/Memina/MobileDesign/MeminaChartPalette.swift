import SwiftUI

/// Secondary data colors for comparison against the selected Ice identity
/// Order is stable across both charts and every palette
enum MeminaChartPalette: String, CaseIterable, Identifiable {
    case frost = "Frost", mineral = "Mineral", sorbet = "Sorbet", meadow = "Meadow"
    case lagoon = "Lagoon", iris = "Iris", clay = "Clay", linen = "Linen"
    case aurora = "Aurora", studio = "Studio"

    var id: String { rawValue }
    var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }
    var hexes: [UInt] {
        switch self {
        case .frost: [0x9CCEFF, 0xC6B5EE, 0x95D7C6, 0xE8D39A, 0xE9AFC2, 0xA5B7CA]
        case .mineral: [0x91B9CF, 0xB1B99A, 0xD4B386, 0xBBA3BE, 0x90C4BE, 0xC9C9C1]
        case .sorbet: [0x89CBE6, 0xE9B39D, 0xC6B2E6, 0xEFD78C, 0xEBA6BF, 0xA6D7BC]
        case .meadow: [0x92C9BA, 0xC1D68B, 0xE6C982, 0xAEBDE0, 0xCDA9BA, 0xD2C5A7]
        case .lagoon: [0x78C5E0, 0x85D9CE, 0xB0BFEB, 0xE2D398, 0xE3AABB, 0xADCAB5]
        case .iris: [0xA99DEB, 0xC8B0E3, 0x90BFDD, 0xE7B8D0, 0xB4CCAD, 0xE0C88F]
        case .clay: MeminaClayColors.series.map(UInt.init)
        case .linen: [0xCBC2A8, 0xAABCA7, 0xA7BACA, 0xC3ACC5, 0xCBAAA4, 0xB9BCC4]
        case .aurora: [0x83CEEF, 0xA7A2EE, 0x77D8B9, 0xE6D180, 0xECA6BD, 0xDBB18D]
        case .studio: [0xE7D06B, 0xB99AEC, 0x78D2D1, 0xEAA8C2, 0xEAA575, 0xAEB8AD]
        }
    }
    func color(_ index: Int) -> Color { Color(hex: hexes[index]) }
}

enum MeminaChartKind: String, CaseIterable {
    case ring = "Ring", columns = "Columns"
}

/// Synthetic minutes, adapted from the proportions of our Yuri reference study
/// Both visualizations and their accessible values use this single table
enum MeminaChartSample {
    static let names = ["Work", "Plans", "People", "Ideas", "Decisions", "Other"]
    static let days = [
        [60, 12, 16, 7, 8, 5], [73, 8, 15, 6, 10, 9],
        [61, 8, 17, 6, 9, 7], [71, 12, 15, 5, 7, 9],
        [55, 13, 17, 8, 8, 7], [45, 11, 14, 4, 8, 5],
        [36, 10, 13, 4, 8, 8], [62, 8, 16, 5, 38, 5],
        [66, 8, 16, 5, 8, 6], [67, 9, 13, 5, 12, 7]
    ]
    static let totals = names.indices.map { column in days.reduce(0) { $0 + $1[column] } }
    static let total = totals.reduce(0, +)
    static func percent(_ index: Int) -> Int {
        Int((Double(totals[index]) / Double(total) * 100).rounded())
    }
}

struct MeminaChartPalettePicker: View {
    @Binding var selection: MeminaChartPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Secondary colors").bandFont(.label)
                Spacer()
                Text("\(selection.number) / 10").monospacedDigit().bandFont(.label)
            }
            .foregroundStyle(MeminaMobileColor.muted)
            .padding(.horizontal, 20)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(MeminaChartPalette.allCases) { palette in
                            Button { selection = palette } label: {
                                VStack(spacing: 7) {
                                    HStack(spacing: 0) {
                                        ForEach(palette.hexes.indices, id: \.self) { i in
                                            Rectangle().fill(palette.color(i))
                                        }
                                    }
                                    .frame(width: 60, height: 12)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .accessibilityHidden(true)
                                    Text(palette.rawValue).bandFont(.label)
                                        .foregroundStyle(MeminaMobileColor.ink)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(selection == palette ? Color(hex: 0x303030) : .clear,
                                            in: RoundedRectangle(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(selection == palette ? MeminaOrbPalette.ice.accent : .clear, lineWidth: 1)
                                }
                                .contentShape(Rectangle())
                            }
                            .id(palette)
                            .buttonStyle(MeminaButtonGestureFeedbackStyle())
                            .accessibilityLabel("\(palette.rawValue) chart palette")
                            .accessibilityValue("\(palette.number) of 10")
                            .accessibilityAddTraits(selection == palette ? .isSelected : [])
                            .accessibilityIdentifier("chart-palette-\(palette.rawValue.lowercased())")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
                .onChange(of: selection) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
        .padding(.vertical, 10)
        .background(MeminaMobileColor.background)
    }
}
