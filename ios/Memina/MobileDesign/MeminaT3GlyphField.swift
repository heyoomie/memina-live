import SwiftUI

@Observable final class MeminaHomeGlyphTaps {
    struct Tap: Equatable {
        let id = UUID()
        let location: CGPoint
    }

    private(set) var latest: Tap?

    func send(at location: CGPoint) {
        latest = Tap(location: location)
    }
}

/// Native port of the approved standalone glyph prototype, with fixed cells and moving ink.
struct MeminaT3GlyphField: View {
    enum Placement: Equatable {
        case home
        case chat
    }

    let placement: Placement
    var isVisible = true
    var taps: MeminaHomeGlyphTaps?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var frame = CGRect.zero
    @State private var grid = Grid(size: .zero)
    @State private var beginning = Date.now
    @State private var pulses: [Pulse] = []

    private var reduced: Bool { appReduced }
    private var isActive: Bool { isVisible && scenePhase == .active }
    private var lifetime: Double { reduced ? 0.235 : 2.6 }

    var body: some View {
        TimelineView(.animation(minimumInterval: pulses.isEmpty ? 0.04 : 1 / 60,
                                paused: reduced || !isActive)) { timeline in
            let now = reduced ? Date.now : timeline.date
            let time = reduced ? 0 : max(0, now.timeIntervalSince(beginning))
            let waves = pulses.compactMap { pulse -> Wave? in
                let age = max(0, now.timeIntervalSince(pulse.started))
                guard age < lifetime else { return nil }
                let gain = reduced ? 1 - Self.smooth(0.12, lifetime, age)
                    : (1 - Self.smooth(1.32, lifetime, age)) * (0.8 + 0.2 * Self.smooth(0, 0.075, age))
                return Wave(age: age, gain: gain, arrivals: pulse.arrivals)
            }
            let renderGrid = grid
            Canvas(rendersAsynchronously: true) { context, _ in
                Self.draw(in: context, grid: renderGrid, time: time, waves: waves, still: reduced,
                          placement: placement)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { newFrame in
            if frame.size != newFrame.size {
                grid = Grid(size: newFrame.size)
                pulses.removeAll()
            }
            frame = newFrame
        }
        .onChange(of: taps?.latest) { _, tap in
            guard let tap, isActive, frame.contains(tap.location) else { return }
            let point = CGPoint(x: tap.location.x - frame.minX, y: tap.location.y - frame.minY)
            let pulse = Pulse(started: .now, arrivals: grid.arrivals(at: point))
            pulses = Array(pulses.suffix(5)) + [pulse]
        }
        .onChange(of: isActive) { _, active in
            if !active { pulses.removeAll() }
        }
        .onChange(of: reduced) { _, _ in pulses.removeAll() }
        .task(id: pulses.last?.id) {
            guard let latest = pulses.last else { return }
            do { try await Task.sleep(for: .seconds(lifetime + 0.01)) } catch { return }
            if pulses.last?.id == latest.id { pulses.removeAll() }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Pulse {
        let id = UUID()
        let started: Date
        let arrivals: [Double]
    }

    private struct Wave {
        let age, gain: Double
        let arrivals: [Double]
    }

    private struct Grid {
        static let pitch = CGSize(width: 6.5, height: 13)
        let size: CGSize
        let columns: Int
        let rows: Int
        let cells: [Cell]

        init(size: CGSize) {
            self.size = size
            let columns = max(0, Int(ceil(size.width / Self.pitch.width)))
            let rows = max(0, Int(ceil(size.height / Self.pitch.height)))
            self.columns = columns
            self.rows = rows
            cells = (0..<(columns * rows)).map { index in
                let column = index % columns, row = index / columns
                return Cell(point: CGPoint(x: (Double(column) + 0.5) * Self.pitch.width,
                                           y: (Double(row) + 0.5) * Self.pitch.height),
                            seed: MeminaT3GlyphField.hash(column, row))
            }
        }

        func arrivals(at point: CGPoint) -> [Double] {
            let source = MeminaT3GlyphField.flow(at: point)
            return cells.map { cell in
                let distance = hypot(cell.flow.x - source.x, cell.flow.y - source.y)
                let travel = pow(distance / 347, 1.2)
                let lead = 0.033 * MeminaT3GlyphField.smooth(0.04, 0.14, travel)
                    * (1 - MeminaT3GlyphField.smooth(0.25, 0.46, travel))
                return travel - lead
            }
        }
    }

    private struct Cell {
        let point: CGPoint
        let flow: CGPoint
        let seed: UInt32
        let grain, period, texture: Double

        init(point: CGPoint, seed: UInt32) {
            self.point = point
            self.seed = seed
            flow = MeminaT3GlyphField.flow(at: point)
            grain = 0.42 + Double(seed % 1009) / 1740
            period = 0.79 + Double(seed % 997) / 1560
            texture = MeminaT3GlyphField.noise(point.x / 63 + 8, point.y / 37 + 13)
        }
    }

    private static let weightedFaces = MeminaGlyphField.glyphs.map { glyph in
        MeminaGlyphField.faces.firstIndex(of: glyph) ?? 0
    }

    private static func draw(in context: GraphicsContext, grid: Grid, time: Double, waves: [Wave],
                             still: Bool, placement: Placement) {
        guard grid.columns > 0, grid.rows > 0 else { return }
        var context = context
        let isChat = placement == .chat
        let faces = MeminaGlyphField.faces
        let scale = context.environment.displayScale
        let neutral = isChat ? [] : MeminaGlyphFaces.shared.images(faces,
            color: T3LoginTheme.muted.resolve(in: context.environment), scale: scale).map { context.resolve($0) }
        let accent = isChat || !waves.isEmpty ? MeminaGlyphFaces.shared.images(faces,
            color: T3LoginTheme.primary.resolve(in: context.environment), scale: scale).map { context.resolve($0) } : []
        let brightnessStart = isChat ? 0.44 : 0.51

        let stride = 4
        var samples = [Double](repeating: 0, count: (grid.columns + stride - 1) / stride + 1)
        for row in 0..<grid.rows {
            let y = grid.cells[row * grid.columns].point.y
            let vertical = y / grid.size.height
            let fade = isChat
                ? Self.smooth(0, 0.09, vertical) * (1 - Self.smooth(0.84, 1, vertical))
                : 1 - Self.smooth(0.68, 1, vertical)
            for index in samples.indices {
                let x = (Double(index * stride) + 0.5) * Grid.pitch.width
                samples[index] = Self.noise((x - time * 26) / 176 + 18, y / 44 + 8) * 0.72
                    + Self.noise((x - time * 9) / 51 + 6, y / 17 + 21) * 0.28
            }
            for column in 0..<grid.columns {
                let sample = column / stride
                let mix = Double(column % stride) / Double(stride)
                let cloud = samples[sample] * (1 - mix) + samples[sample + 1] * mix
                if cloud < brightnessStart && waves.isEmpty { continue }
                let index = row * grid.columns + column
                let cell = grid.cells[index]
                let turn = UInt32(truncatingIfNeeded: Int(time / cell.period + Double(cell.seed % 989) / 989))
                let face = Self.weightedFaces[Int((cell.seed &+ turn &* 2_654_435_761) % UInt32(Self.weightedFaces.count))]
                let light = Self.smooth(brightnessStart, 0.80, cloud) * cell.grain
                if isChat {
                    let edge = min(cell.point.x, grid.size.width - cell.point.x)
                    let sideLight = 1 - Self.smooth(0, grid.size.width * 0.42, edge)
                    context.opacity = light * (0.22 + 0.20 * sideLight) * fade
                    if context.opacity >= 0.012 { context.draw(accent[face], at: cell.point) }
                    continue
                }

                var gray = light * 0.19
                var blue = 0.0
                for wave in waves {
                    let arrival = wave.arrivals[index]
                    if still {
                        blue = max(blue, (1 - Self.smooth(0.017, 0.095, arrival)) * wave.gain * cell.grain * 0.53)
                        continue
                    }
                    let phase = wave.age - arrival - (cell.texture - 0.5) * 0.092
                    if phase < -0.094 || phase > 0.174 { continue }
                    let spread = 0.059 + 0.035 * Self.smooth(0.10, 0.86, arrival)
                    let crest = Self.smooth(-spread, 0.012, phase)
                        * (1 - Self.smooth(0.025, spread + 0.08, phase))
                    let energy = crest * wave.gain * cell.grain
                    let pockets = cloud * 0.45 + cell.texture * 0.55
                    let light = max(Self.smooth(0.28, 0.72, pockets), 0.53 * (1 - Self.smooth(0.015, 0.12, arrival)))
                    blue = max(blue, energy * (0.04 + 0.93 * light))
                    gray = max(gray, energy * 0.12 * light)
                }
                context.opacity = gray * (1 - blue * 0.8) * fade
                if context.opacity >= 0.012 { context.draw(neutral[face], at: cell.point) }
                context.opacity = blue * fade
                if context.opacity >= 0.012 { context.draw(accent[face], at: cell.point) }
            }
        }
    }

    private static func flow(at point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + 61 * (noise(point.x / 92 + 4, point.y / 68 + 12) - 0.5),
                y: point.y + 46 * (noise(point.x / 73 + 22, point.y / 87 + 5) - 0.5))
    }

    private static func hash(_ x: Int, _ y: Int) -> UInt32 {
        var seed = UInt32(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663)
        seed = (seed ^ (seed >> 13)) &* 0x5bd1e995
        return seed ^ (seed >> 15)
    }

    private static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        let ix = Int(floor(x)), iy = Int(floor(y))
        let fx = smooth(0, 1, x - Double(ix)), fy = smooth(0, 1, y - Double(iy))
        func corner(_ dx: Int, _ dy: Int) -> Double { Double(hash(ix + dx, iy + dy) % 10_000) / 10_000 }
        let top = corner(0, 0) * (1 - fx) + corner(1, 0) * fx
        let bottom = corner(0, 1) * (1 - fx) + corner(1, 1) * fx
        return top * (1 - fy) + bottom * fy
    }
}
