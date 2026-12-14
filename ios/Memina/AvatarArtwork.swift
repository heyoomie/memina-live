import SwiftUI

extension AvatarPalette {
    // Preserve stored family keys and seeded geometry while using the selected Clay inks.
    nonisolated var portraitColors: [UInt32] {
        typealias Clay = MeminaClayColors
        return switch self {
        case .ocean: [Clay.blue, Clay.sage, Clay.blue, Clay.stone]
        case .iris: [Clay.mauve, Clay.blue, Clay.mauve, Clay.stone]
        case .rose: [Clay.mauve, Clay.terracotta, Clay.mauve, Clay.sand]
        case .ember: [Clay.terracotta, Clay.mauve, Clay.terracotta, Clay.sand]
        case .moss: [Clay.sage, Clay.stone, Clay.sage, Clay.sand]
        case .jade: [Clay.sage, Clay.blue, Clay.sage, Clay.stone]
        }
    }

    var portraitTint: Color { Color(hex: UInt(portraitColors[2])) }
}

nonisolated enum AvatarMark: Int, CaseIterable, Sendable {
    case smallRosette = 6
    case largeRosette = 10
    case sixBladeFan = 15
    case fourBladeFan = 17
    case spark = 22
    case rays = 43
    case heart = 53
    case crescent = 51
    case softStar = 75
    case doubleArch = 93

    var reliefAsset: String { "AvatarRelief-\(rawValue)" }
}

extension AvatarRecipe {
    nonisolated var emblem: AvatarMark {
        var random = GrainientRandom(seed: "\(seed)|emblem")
        return AvatarMark.allCases[Int(random.next() * Double(AvatarMark.allCases.count))]
    }
}

/// Each glyph carries its own highlights and shadows as a transparent bitmap.
/// The saved palette keys select a diagonal gradient underneath the shared relief.
struct AvatarArtwork: View {
    let mark: AvatarMark
    let palette: AvatarPalette

    private var colors: (light: UInt, dark: UInt) {
        switch palette {
        case .ocean: (0x708CF8, 0x344BC6)
        case .iris: (0xAEA0FB, 0x725DDC)
        case .rose: (0xF79FC9, 0xCA5499)
        case .ember: (0xF99C70, 0xCD534A)
        case .moss: (0xB0D461, 0x6CAC38)
        case .jade: (0x78DFC1, 0x269681)
        }
    }

    var body: some View {
        let (light, dark) = colors
        LinearGradient(colors: [Color(hex: light), Color(hex: dark)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Image(decorative: mark.reliefAsset)
                    .resizable()
            }
    }
}

/// Exact unsigned wrapping arithmetic from Reps xmur3 and mulberry32
nonisolated struct GrainientRandom {
    private var state: UInt32

    init(seed: String) {
        var hash = UInt32(1779033703) ^ UInt32(seed.utf16.count)
        for character in seed.utf16 {
            hash = (hash ^ UInt32(character)) &* 3432918353
            hash = (hash << 13) | (hash >> 19)
        }
        hash = (hash ^ (hash >> 16)) &* 2246822507
        hash = (hash ^ (hash >> 13)) &* 3266489909
        state = hash ^ (hash >> 16)
    }

    mutating func next() -> Double {
        state &+= 0x6d2b79f5
        var value = (state ^ (state >> 15)) &* (1 | state)
        value = (value &+ ((value ^ (value >> 7)) &* (61 | value))) ^ value
        return Double(value ^ (value >> 14)) / 4294967296
    }
}
