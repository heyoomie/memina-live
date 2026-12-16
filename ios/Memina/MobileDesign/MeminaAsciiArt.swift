import SwiftUI

/// The feeling of a Results card, from what it is and how it stood in the talk. Its picture takes
/// these colours, so a kind of result can be told at a glance while scrolling.
nonisolated enum MeminaAsciiMood: Equatable {
    case warm, gathering, settled, kept, open, unsettled

    init(kind: MeminaSymbolKind, unsettled: Bool) {
        if unsettled { self = .unsettled; return }
        switch kind {
        case .task: self = .warm
        case .meeting: self = .gathering
        case .decision: self = .settled
        default: self = .kept
        }
    }

    /// Dark to bright; a glyph climbs this ramp with its light.
    var ramp: [UInt32] {
        switch self {
        case .warm: [0x7A3A24, 0xB05A36, 0xDC8A5C, 0xF4B98F, 0xFFE9D2]
        case .gathering: [0x33457C, 0x4F69B0, 0x7F9AE0, 0xB4C7F4, 0xEAF0FF]
        case .settled: [0x24564A, 0x3A8270, 0x66B59F, 0xA4DCC8, 0xE6F8EF]
        case .kept: [0x6A5430, 0x9A7F48, 0xC9AA68, 0xE8D09A, 0xFCF2DA]
        case .open: [0x4A3A72, 0x765AA0, 0xB086BC, 0xE2B4C4, 0xFFEAD6]
        case .unsettled: [0x3C434E, 0x5A6472, 0x828D9C, 0xB1BAC6, 0xE2E7EC]
        }
    }

    /// The colour under the glyphs, deepest in the picture's corner.
    var wash: [UInt32] {
        switch self {
        case .warm: [0x4A2115, 0x28160F]
        case .gathering: [0x1F2C57, 0x141A30]
        case .settled: [0x153A32, 0x10211D]
        case .kept: [0x423319, 0x241D10]
        case .open: [0x2F2450, 0x1A1529]
        case .unsettled: [0x262B33, 0x191C21]
        }
    }

    /// Hue turns in degrees, one per card in turn, so cards of a kind each take a colour of their
    /// own. A doubtful card stays grey.
    var tints: [Double] {
        switch self {
        case .warm: [0, 18, -24, -46, 32]
        case .gathering: [0, -34, 28, -60, 52]
        case .settled: [0, -44, 28, -76, -22]
        case .kept: [0, 22, -18, 52, -34]
        case .open: [0, 44, -36, 74, 22]
        case .unsettled: [0]
        }
    }
}

/// What fills the space around a card's symbol, so cards of one kind differ while the symbol stays
/// put.
nonisolated private enum MeminaAsciiField: CaseIterable {
    case rings, drift, swell, clouds

    /// How strongly a point at this offset from the symbol's middle shows, from 0 to 1.
    func crest(dx: Double, dy: Double, phase: Double) -> Double {
        switch self {
        case .rings: pow(max(0, sin(hypot(dx, dy) / 6.5 - phase)), 4)
        case .drift: pow(max(0, sin((dx + dy * 1.6) / 7 + phase)), 5)
        case .swell: pow(max(0, sin(dy / 5.5 + sin(dx / 26 + phase) * 1.8)), 4)
        case .clouds: pow(max(0, sin(dx / 17 + phase) * sin(dy / 11 - phase * 1.7)), 1.5)
        }
    }
}

/// A Results card's content symbol as a large ASCII picture in the colours of its mood, standing at
/// the card's right and melting into the card to its left and below. The shape
/// is read from the same artwork as the small symbol, so the two never drift apart.
struct MeminaAsciiArt: View {
    let kind: MeminaSymbolKind
    let mood: MeminaAsciiMood
    /// Varies the grain around the symbol; the same seed gives the same picture.
    let seed: UInt64
    /// Its place among the cards of its kind, so neighbours never share a colour, a filling or a hand of glyphs.
    let turn: Int
    /// Half the height of the card's face, so the symbol stands in its middle on any card.
    let middle: CGFloat

    nonisolated private static let cell = CGSize(width: 3.3, height: 5.8)
    nonisolated private static let glyphScale = 0.66
    /// Three hands of glyphs, each thin to dense. Blank cells are not drawn.
    nonisolated private static let faces = Array(".,:;-~=+*xoX#%@" + ".,':;-=+*nuzO8&" + ".`'^~-+=*cvYZ0$")
    nonisolated private static let handSize = 15
    /// The longer side of every symbol's shape, so all of them read the same size.
    nonisolated private static let symbolSide = 62.0
    /// From the picture's right edge to the middle of the symbol.
    nonisolated private static let symbolInset = 62.0
    static let size = CGSize(width: 250, height: 210)

    var body: some View {
        let artwork = "MeminaSymbol-\(kind.rawValue)-24"
        let middle = Double(middle)
        let tint = mood.tints[turn % mood.tints.count]
        let ramp = mood.ramp.map { Self.color($0, turned: tint) }
        Canvas(rendersAsynchronously: true) { context, size in
            let colors = ramp.map { $0.resolve(in: context.environment) }
            let scale = context.environment.displayScale
            let ramps = colors.map { color in
                MeminaGlyphFaces.shared.images(Self.faces, color: color, scale: scale).map { context.resolve($0) }
            }
            let shape = MeminaAsciiShape.read(artwork, side: Self.symbolSide, cell: Self.cell)
            let centre = CGPoint(x: size.width - Self.symbolInset, y: middle)
            // The grid is laid from the symbol's own corner, so it stands exactly on the centre.
            let left = centre.x - Double(shape.columns) * Self.cell.width / 2
            let top = centre.y - Double(shape.rows) * Self.cell.height / 2
            let skipColumns = Int(floor(left / Self.cell.width)), skipRows = Int(floor(top / Self.cell.height))
            let originX = left - Double(skipColumns) * Self.cell.width
            let originY = top - Double(skipRows) * Self.cell.height
            let columns = Int(size.width / Self.cell.width), rows = Int(size.height / Self.cell.height)
            let fields = MeminaAsciiField.allCases
            let field = fields[turn % fields.count]
            let hand = (turn % (Self.faces.count / Self.handSize)) * Self.handSize
            let phase = Double(seed % 628) / 100
            for row in 0..<rows {
                let y = originY + (Double(row) + 0.5) * Self.cell.height
                for column in 0..<columns {
                    let x = originX + (Double(column) + 0.5) * Self.cell.width
                    let grain = MeminaAsciiShape.random(column, row, seed)
                    let distance = hypot(x - centre.x, y - centre.y)
                    // A soft glow of thin glyphs, so the symbol stands in something and not on nothing.
                    let crest = field.crest(dx: x - centre.x, dy: y - centre.y, phase: phase)
                    var light = 0.05 + (0.12 * grain + 0.24 * crest * (0.5 + 0.5 * grain)) * exp(-pow(distance / 74, 2))
                    if let lit = shape.light(column: column - skipColumns, row: row - skipRows) {
                        light = lit + (grain - 0.5) * 0.07
                    }
                    guard light > 0.075 else { continue }
                    let level = min(0.999, light)
                    let shade = ramps[min(ramps.count - 1, Int(level * Double(ramps.count)))]
                    let face = shade[hand + min(Self.handSize - 1, Int(level * Double(Self.handSize)))]
                    let box = face.size
                    let width = box.width * Self.glyphScale, height = box.height * Self.glyphScale
                    context.draw(face, in: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height))
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            RadialGradient(colors: mood.wash.map { Self.color($0, turned: tint) } + [MeminaPieceTheme.surface],
                           center: UnitPoint(x: 1 - Self.symbolInset / Self.size.width, y: middle / Self.size.height),
                           startRadius: 16, endRadius: 190)
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.14), location: 0.44),
                                   .init(color: .black.opacity(0.56), location: 0.58), .init(color: .black, location: 0.74)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .mask {
            // Stays whole beside a closed card and thins out slowly along an opened one.
            LinearGradient(stops: [.init(color: .black, location: 0.48), .init(color: .black.opacity(0.55), location: 0.68),
                                   .init(color: .black.opacity(0.16), location: 0.85), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A colour of the mood with its hue turned. The turns come from a short list, so the glyph
    /// pictures cached per colour stay few.
    private static func color(_ hex: UInt32, turned degrees: Double) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return Color(hue: (hue + degrees / 360 + 1).truncatingRemainder(dividingBy: 1), saturation: saturation, brightness: brightness)
    }
}

/// A symbol's artwork cropped to its own shape and read down to one coverage value per cell. The
/// crop is what centres it: artworks sit differently inside their 24 point boxes, and the middle of
/// this grid is the middle of the shape. Lit like the clay symbol: bright along its upper left
/// edges, darker to the lower right, with a dim side showing its depth.
nonisolated struct MeminaAsciiShape: Sendable {
    private let coverage: [Double]
    let columns: Int
    let rows: Int

    func covered(_ column: Int, _ row: Int) -> Double {
        guard column >= 0, row >= 0, column < columns, row < rows else { return 0 }
        return coverage[row * columns + column]
    }

    /// nil outside the symbol and its side.
    fileprivate func light(column: Int, row: Int) -> Double? {
        let here = covered(column, row), behind = covered(column - 1, row - 1)
        if here > 0.5 {
            if behind < 0.4 || covered(column, row - 1) < 0.4 || covered(column - 1, row) < 0.4 { return 0.98 }
            let across = Double(column) / Double(columns), down = Double(row) / Double(rows)
            return 0.95 - (across + down) * 0.13
        }
        if behind > 0.5 { return 0.2 }
        return here > 0.25 ? 0.5 : nil
    }

    /// Stable across launches, unlike `Hashable`.
    fileprivate static func random(_ x: Int, _ y: Int, _ seed: UInt64) -> Double {
        var mixed = UInt64(truncatingIfNeeded: x) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(truncatingIfNeeded: y) &* 0xC2B2_AE3D_27D4_EB4F ^ seed
        mixed ^= mixed >> 29
        mixed = mixed &* 0xBF58_476D_1CE4_E5B9
        mixed ^= mixed >> 32
        return Double(mixed & 0xFFFFF) / Double(0xFFFFF)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var shapes: [String: MeminaAsciiShape] = [:]

    /// `side` is the longer side of the shape, so every symbol reads the same size. Each artwork is
    /// read once, and every card of a kind shares it.
    static func read(_ artwork: String, side: Double, cell: CGSize) -> MeminaAsciiShape {
        let key = "\(artwork)-\(side)-\(cell.width)-\(cell.height)"
        lock.lock(); defer { lock.unlock() }
        if let shape = shapes[key] { return shape }
        let shape = measured(artwork, side: side, cell: cell)
        shapes[key] = shape
        return shape
    }

    private static func measured(_ artwork: String, side: Double, cell: CGSize) -> MeminaAsciiShape {
        let empty = MeminaAsciiShape(coverage: [0], columns: 1, rows: 1)
        let pixels = 480
        guard let image = UIImage(named: artwork),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return empty }
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        image.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        UIGraphicsPopContext()
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return empty }
        var minX = pixels, maxX = -1, minY = pixels, maxY = -1
        for y in 0..<pixels {
            for x in 0..<pixels where bytes[(y * pixels + x) * 4 + 3] > 127 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return empty }
        let width = maxX - minX + 1, height = maxY - minY + 1
        let scale = side / Double(max(width, height))
        let columns = max(1, Int((Double(width) * scale / cell.width).rounded()))
        let rows = max(1, Int((Double(height) * scale / cell.height).rounded()))
        var sum = [Double](repeating: 0, count: columns * rows), count = sum
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * rows / height) * columns + x * columns / width
                sum[index] += Double(bytes[((y + minY) * pixels + x + minX) * 4 + 3]) / 255
                count[index] += 1
            }
        }
        return MeminaAsciiShape(coverage: zip(sum, count).map { $1 > 0 ? $0 / $1 : 0 }, columns: columns, rows: rows)
    }
}
