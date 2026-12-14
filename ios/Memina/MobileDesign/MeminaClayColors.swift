import Foundation

/// Shared Clay inks for data graphics and identity meshes, in chart-series order.
nonisolated enum MeminaClayColors {
    static let terracotta: UInt32 = 0xDCA785
    static let sand: UInt32 = 0xE5C294
    static let mauve: UInt32 = 0xB99BA4
    static let sage: UInt32 = 0x9CBFB8
    static let blue: UInt32 = 0xA9B6D1
    static let stone: UInt32 = 0xC8C0B1

    static let series = [terracotta, sand, mauve, sage, blue, stone]
    static let waveform = [blue, mauve, terracotta, sage, stone, sand, blue, sage, mauve]
}
