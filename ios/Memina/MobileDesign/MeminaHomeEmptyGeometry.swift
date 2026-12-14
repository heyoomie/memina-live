import CoreGraphics
import Foundation

typealias MeminaIsoPoint = SIMD3<Double>
typealias MeminaIsoPlanar = SIMD2<Double>

nonisolated struct MeminaIsoFrame {
    enum Tone: Sendable { case outline, guide, face, side, recess, blue, blueFace, blueSide }

    struct Mark {
        let points: [MeminaIsoPlanar]
        let fill: Tone?
        let ink: Tone?
        let width: Double
        let opacity: Double
        let closed: Bool
        let dashed: Bool
    }

    private(set) var marks: [Mark] = []

    static func project(_ point: MeminaIsoPoint) -> MeminaIsoPlanar {
        let diagonal = sqrt(3.0) / 2
        return .init(diagonal * (point.x - point.y), (point.x + point.y) / 2 - point.z)
    }

    mutating func polygon(_ points: [MeminaIsoPoint], fill: Tone? = nil, ink: Tone? = .outline,
                          width: Double = 0.90, opacity: Double = 1) {
        marks.append(.init(points: points.map(Self.project), fill: fill, ink: ink,
                           width: width, opacity: opacity, closed: true, dashed: false))
    }

    mutating func line(_ points: [MeminaIsoPoint], ink: Tone = .guide, width: Double = 0.8,
                       dashed: Bool = false, opacity: Double = 1) {
        guard points.count > 1 else { return }
        marks.append(.init(points: points.map(Self.project), fill: nil, ink: ink,
                           width: width, opacity: opacity, closed: false, dashed: dashed))
    }

    mutating func panel(x: Double, y: Double, z: Double, width: Double, depth: Double, radius: Double,
                        fill: Tone? = nil, ink: Tone? = .outline, stroke: Double = 0.85, opacity: Double = 1) {
        let face = Self.roundedFootprint(x: x, y: y, width: width, depth: depth, radius: radius)
        polygon(face.map { .init($0.x, $0.y, z) }, fill: fill, ink: ink, width: stroke, opacity: opacity)
    }

    mutating func slab(x: Double, y: Double, z: Double, width: Double, depth: Double, thickness: Double,
                       radius: Double, fill: Tone = .face, side: Tone = .side, ink: Tone = .outline, stroke: Double = 0.90) {
        let face = Self.roundedFootprint(x: x, y: y, width: width, depth: depth, radius: radius)
        extrude(face, z: z, thickness: thickness, fill: fill, side: side, ink: ink, width: stroke)
    }

    mutating func ring(at center: MeminaIsoPlanar, z: Double, radius: Double, fill: Tone? = nil,
                       ink: Tone? = .outline, width: Double = 0.85, opacity: Double = 1) {
        polygon(Self.circle(at: center, radius: radius).map { .init($0.x, $0.y, z) },
                fill: fill, ink: ink, width: width, opacity: opacity)
    }

    mutating func disk(at center: MeminaIsoPlanar, z: Double, radius: Double, thickness: Double,
                       fill: Tone = .face, side: Tone = .side, ink: Tone = .outline, stroke: Double = 0.85) {
        extrude(Self.circle(at: center, radius: radius), z: z, thickness: thickness,
                fill: fill, side: side, ink: ink, width: stroke)
    }

    mutating func pin(x: Double, y: Double, from z: Double, to end: Double) {
        line([.init(x, y, z), .init(x, y, end)], width: 0.7, dashed: true)
    }

    /// Builds one side polygon between the horizontal extrema, so face edges share vertices.
    private mutating func extrude(_ footprint: [MeminaIsoPlanar], z: Double, thickness: Double,
                                  fill: Tone, side: Tone, ink: Tone, width: Double) {
        let top = footprint.map { MeminaIsoPoint($0.x, $0.y, z) }
        let projected = top.map(Self.project)
        guard let right = projected.indices.max(by: { projected[$0].x < projected[$1].x }),
              let left = projected.indices.min(by: { projected[$0].x < projected[$1].x }) else { return }
        let edgeIndices = right <= left ? Array(right...left) : Array(right..<top.count) + Array(0...left)
        let near = edgeIndices.map { top[$0] }
        let foot = near.map { $0 - MeminaIsoPoint(0, 0, thickness) }
        polygon(near + foot.reversed(), fill: side, ink: nil)
        line([near[0]] + foot + [near[near.count - 1]], ink: ink, width: width * 0.85)
        polygon(top, fill: fill, ink: ink, width: width)
    }

    private static func roundedFootprint(x: Double, y: Double, width: Double, depth: Double,
                                         radius: Double) -> [MeminaIsoPlanar] {
        let r = min(radius, width / 2, depth / 2)
        let corners: [MeminaIsoPlanar] = [
            .init(x + width - r, y + r), .init(x + width - r, y + depth - r),
            .init(x + r, y + depth - r), .init(x + r, y + r)
        ]
        return corners.enumerated().flatMap { index, center in
            (0...4).map { sample in
                let angle = (Double(index - 1) + Double(sample) / 4) * .pi / 2
                return center + r * .init(cos(angle), sin(angle))
            }
        }
    }

    private static func circle(at center: MeminaIsoPlanar, radius: Double) -> [MeminaIsoPlanar] {
        (0..<32).map { sample in
            let angle = Double(sample) * .pi / 16
            return center + radius * .init(cos(angle), sin(angle))
        }
    }
}

nonisolated enum MeminaIsoMotion {
    static func ramp(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (time - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    static func mix(_ from: Double, _ to: Double, _ progress: Double) -> Double { from + (to - from) * progress }

    /// Advances along the same path used for the underlying trace, measured by segment length.
    static func prefix(of path: [MeminaIsoPoint], progress: Double) -> [MeminaIsoPoint] {
        guard let first = path.first, progress > 0 else { return path.prefix(1).map { $0 } }
        guard progress < 1 else { return path }
        let lengths = zip(path, path.dropFirst()).map { length($1 - $0) }
        var travel = lengths.reduce(0, +) * progress
        var points = [first]
        for (index, segment) in lengths.enumerated() {
            if travel < segment {
                points.append(path[index] + (path[index + 1] - path[index]) * (travel / segment))
                break
            }
            points.append(path[index + 1])
            travel -= segment
        }
        return points
    }

    private static func length(_ point: MeminaIsoPoint) -> Double {
        sqrt(point.x * point.x + point.y * point.y + point.z * point.z)
    }
}
