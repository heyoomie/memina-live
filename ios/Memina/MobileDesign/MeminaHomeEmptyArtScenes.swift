import CoreGraphics
import Foundation

nonisolated enum MeminaHomeEmptyArtwork: String, CaseIterable, Sendable {
    case talks, tasks, meetings, decisions

    var idleInterval: Duration {
        switch self {
        case .talks: .seconds(13)
        case .tasks: .seconds(17)
        case .meetings: .seconds(21)
        case .decisions: .seconds(25)
        }
    }

    var duration: TimeInterval {
        switch self {
        case .talks: 1.68
        case .tasks: 1.40
        case .meetings: 1.42
        case .decisions: 1.65
        }
    }

    /// Fixed throughout playback so a moving piece cannot resize or recenter its surroundings.
    var viewport: CGRect {
        switch self {
        case .talks: CGRect(x: -49, y: -41, width: 99, height: 70)
        case .tasks: CGRect(x: -49, y: -42, width: 96, height: 74)
        case .meetings: CGRect(x: -58, y: -37, width: 111, height: 72)
        case .decisions: CGRect(x: -57, y: -38, width: 112, height: 72)
        }
    }

    func frame(progress: Double) -> MeminaIsoFrame {
        let t = min(1, max(0, progress))
        var art = MeminaIsoFrame()
        switch self {
        case .talks: cassette(in: &art, t)
        case .tasks: checklist(in: &art, t)
        case .meetings: timeline(in: &art, t)
        case .decisions: paths(in: &art, t)
        }
        return art
    }

    private func cassette(in art: inout MeminaIsoFrame, _ t: Double) {
        let pose = MeminaCassettePose(progress: t)
        let tape = pose.tape
        art.slab(x: -33, y: -22, z: 9, width: 66, depth: 45, thickness: 7, radius: 5.5)
        art.panel(x: -28.5, y: -18, z: 9.1, width: 57, depth: 35, radius: 4,
                  fill: .recess, ink: .guide)
        art.slab(x: -29.5, y: -22, z: 11.3, width: 59, depth: 6, thickness: 2.3,
                 radius: 1.8, fill: .face, ink: .outline, stroke: 0.75)
        art.line([.init(-22, -19, 11.45), .init(10, -19, 11.45)], width: 0.75)
        art.line([.init(-17, 23, 5.6), .init(17, 23, 5.6)], width: 0.74)

        drawReel(in: &art, at: MeminaCassetteTape.leftReel, pack: tape.leftRadius, turn: tape.leftTurn)
        drawReel(in: &art, at: MeminaCassetteTape.rightReel, pack: tape.rightRadius, turn: tape.rightTurn)
        for roller in [MeminaCassetteTape.leftGuide, MeminaCassetteTape.rightGuide] {
            art.disk(at: roller, z: 11.2, radius: MeminaCassetteTape.guideRadius, thickness: 1.9,
                     fill: .side, stroke: 0.66)
        }
        art.panel(x: -5.6, y: 14.7, z: 10.3, width: 11.2, depth: 4.4, radius: 1.25,
                  fill: .side, ink: .outline, stroke: 0.66)
        let belt = tape.path(slack: pose.slack).map { MeminaIsoPoint($0.x, $0.y, 11.4) }
        art.line(belt, ink: .blue, width: 1.13)
        if pose.shineOpacity > 0 {
            let passed = MeminaIsoMotion.prefix(of: belt, progress: pose.shinePosition)
            let glint = MeminaIsoMotion.prefix(of: Array(passed.reversed()), progress: min(1, 0.11 / pose.shinePosition))
            art.line(glint, ink: .blue, width: 2.5, opacity: pose.shineOpacity)
        }
        for x in [-29.0, 29] {
            art.ring(at: .init(x, 18.5), z: 9.2, radius: 1.25, ink: .guide, width: 0.62)
        }
    }

    private func drawReel(in art: inout MeminaIsoFrame, at center: MeminaIsoPlanar, pack: Double, turn: Double) {
        art.disk(at: center, z: 11.3, radius: 9.4, thickness: 2.1, fill: .side, stroke: 0.78)
        art.ring(at: center, z: 11.44, radius: pack, fill: .recess, ink: .guide, width: 0.68)
        art.ring(at: center, z: 11.55, radius: 2.65, fill: .face, ink: .outline, width: 0.72)
        for index in 0..<3 {
            let angle = turn + Double(index) * 2 * .pi / 3
            let direction = MeminaIsoPlanar(cos(angle), sin(angle))
            let spoke = [center + 2.65 * direction, center + 5.1 * direction]
            art.line(spoke.map { .init($0.x, $0.y, 11.58) }, ink: .outline, width: 0.77)
        }
    }

    private func checklist(in art: inout MeminaIsoFrame, _ t: Double) {
        let order = MeminaChecklistPose(progress: t)
        art.slab(x: -29, y: -24, z: 4.2, width: 58, depth: 50, thickness: 4.2, radius: 5.5)
        for row in [MeminaChecklistPose.first, MeminaChecklistPose.second, MeminaChecklistPose.third] {
            art.panel(x: -25, y: row, z: 4.34, width: 50, depth: MeminaChecklistPose.depth, radius: 2,
                      fill: .recess, ink: .guide, stroke: 0.68)
        }
        drawChecklistRow(in: &art, y: order.otherY, z: MeminaChecklistPose.restZ, selected: false)
        drawChecklistRow(in: &art, y: MeminaChecklistPose.third, z: MeminaChecklistPose.restZ, selected: false)
        if order.shadowOpacity > 0 {
            // The shadow moves with the raised row over the neighboring row and its slot.
            art.panel(x: -25, y: order.activeY - 0.65, z: MeminaChecklistPose.restZ + 0.22,
                      width: 50, depth: MeminaChecklistPose.depth + 1.3, radius: 3,
                      fill: .recess, ink: nil, opacity: order.shadowOpacity * 0.55)
            art.panel(x: -24, y: order.activeY, z: MeminaChecklistPose.restZ + 0.23,
                      width: 48, depth: MeminaChecklistPose.depth, radius: 2.4,
                      fill: .recess, ink: nil, opacity: order.shadowOpacity)
        }
        drawChecklistRow(in: &art, y: order.activeY, z: order.activeZ, selected: true)
    }

    private func drawChecklistRow(in art: inout MeminaIsoFrame, y: Double, z: Double, selected: Bool) {
        let ink: MeminaIsoFrame.Tone = selected ? .blue : .outline
        art.slab(x: -24, y: y, z: z, width: 48, depth: MeminaChecklistPose.depth, thickness: 2.3, radius: 2.4,
                 fill: selected ? .blueFace : .face, side: selected ? .blueSide : .side, ink: ink)
        art.panel(x: -19.8, y: y + 2.2, z: z + 0.18, width: 6.2, depth: 6.2, radius: 1.1,
                  ink: ink, stroke: 0.76)
        art.line([.init(-8, y + 5.2, z + 0.18), .init(16.4, y + 5.2, z + 0.18)],
                 ink: selected ? .blue : .guide, width: 0.84)
    }

    private func timeline(in art: inout MeminaIsoFrame, _ t: Double) {
        let slot = MeminaDayRailPose(progress: t)
        art.slab(x: -43, y: -13, z: 5.2, width: 86, depth: 35, thickness: 4.6, radius: 5)
        art.panel(x: -36, y: -8, z: 5.36, width: 72, depth: 15.2, radius: 3.6,
                  fill: .recess, ink: .guide, stroke: 0.77)
        for index in 0...12 where index != MeminaDayRailPose.appointmentIndex {
            let x = MeminaDayRailPose.tickX(index)
            art.line([.init(x, 14, 5.4), .init(x, index % 3 == 0 ? 19.2 : 16.6, 5.4)],
                     ink: index % 3 == 0 ? .outline : .guide, width: 0.70)
        }
        let appointment = MeminaDayRailPose.appointmentTick
        let appointmentMark = [MeminaIsoPoint(appointment, 12.9, 5.4), .init(appointment, 19.2, 5.4)]
        art.line(appointmentMark, ink: .outline, width: 1.3)
        for x in [-34.0, -9, 16] {
            art.panel(x: x, y: -6.2, z: 5.43, width: 16.2, depth: 11.9, radius: 1.25,
                      ink: .guide, stroke: 0.59)
        }
        let slotFront = MeminaDayRailPose.front
        art.line([.init(slot.cursor, slotFront, 5.52), .init(slot.cursor, 19.2, 5.52)], ink: .blue, width: 1)
        if slot.landingPulse > 0 {
            art.line(appointmentMark, ink: .blue, width: 2.5, opacity: slot.landingPulse)
            art.ring(at: .init(appointment, 19.2), z: 5.56, radius: 1.65 + 1.55 * slot.landingPulse,
                     ink: .blue, width: 0.75, opacity: slot.landingPulse * 0.7)
        }
        if slot.z - 2.7 > 6.2 {
            art.pin(x: slot.cursor, y: slotFront, from: 5.52, to: slot.z - 2.7)
        }
        art.ring(at: .init(slot.cursor, 19.2), z: 5.56, radius: 1.65, fill: .blue, ink: nil)
        art.slab(x: slot.x, y: MeminaDayRailPose.rear, z: slot.z, width: MeminaDayRailPose.slotWidth, depth: MeminaDayRailPose.depth,
                 thickness: 2.7, radius: 2.6, fill: .blueFace, side: .blueSide, ink: .blue, stroke: 1.05)
        let dial = MeminaIsoPlanar(slot.x + 6.5, -0.5)
        let top = slot.z + 0.17
        art.ring(at: dial, z: top, radius: 2.55, ink: .blue, width: 0.78)
        art.line([.init(dial.x, dial.y - 1.5, top), .init(dial.x, dial.y, top), .init(dial.x + 1.18, dial.y + 0.54, top)],
                 ink: .blue, width: 0.68)
        art.line([.init(slot.x + 12.2, dial.y, top), .init(slot.x + 24.3, dial.y, top)], ink: .blue, width: 0.86)
    }

    private func paths(in art: inout MeminaIsoFrame, _ t: Double) {
        let choice = MeminaBranchPose(progress: t)
        art.slab(x: -36, y: -26, z: 4.4, width: 72, depth: 53, thickness: 4, radius: 6,
                 fill: .recess)
        art.line([MeminaBranchPose.entry] + MeminaBranchPose.selected, ink: .outline, width: 1, opacity: 0.66)
        art.line(MeminaBranchPose.alternate, ink: .outline, width: 1, opacity: 0.66)
        for port in [MeminaBranchPose.destination, MeminaBranchPose.otherDestination] {
            art.slab(x: port.x - 7, y: port.y - 5.8, z: port.z + 2.2, width: 14, depth: 11.6,
                     thickness: 1.7, radius: 2.15, fill: .face, stroke: 0.78)
        }
        art.line(choice.signal, ink: .blue, width: 1.24)
        let entry = MeminaBranchPose.entry
        let center = MeminaBranchPose.selected[0]
        art.ring(at: .init(entry.x, entry.y), z: entry.z + 0.15, radius: 2.5, fill: .blueFace, ink: .blue, width: 0.84)
        art.ring(at: .init(center.x, center.y), z: center.z + 0.16, radius: 2.1,
                 fill: choice.hasReachedJunction ? .blueFace : .face,
                 ink: choice.hasReachedJunction ? .blue : .outline, width: 0.79)
        if choice.junctionPulse > 0 {
            art.ring(at: .init(center.x, center.y), z: center.z + 0.18, radius: 2.1 + 2.8 * choice.junctionPulse,
                     ink: .blue, width: 0.78, opacity: choice.junctionPulse * 0.75)
        }

        let tile = choice.tile
        if tile.z - 2.3 > choice.pedestalZ + 0.08 {
            art.pin(x: tile.x, y: tile.y, from: choice.pedestalZ, to: tile.z - 2.3)
        }
        art.slab(x: tile.x - 8, y: tile.y - 6.5, z: tile.z, width: 16, depth: 13, thickness: 2.3, radius: 2.7,
                 fill: .blueFace, side: .blueSide, ink: .blue, stroke: 1.05)
        let face = tile.z + 0.18
        let check = [MeminaIsoPoint(tile.x - 4.5, tile.y, face), .init(tile.x - 1, tile.y + 2.7, face),
                     .init(tile.x + 4.9, tile.y - 3.2, face)]
        art.line(MeminaIsoMotion.prefix(of: check, progress: choice.checkProgress), ink: .blue, width: 1.25)
    }
}

nonisolated struct MeminaCassettePose {
    let tape: MeminaCassetteTape
    let slack: Double
    let shinePosition: Double
    let shineOpacity: Double

    init(progress: Double) {
        let tighten = MeminaIsoMotion.ramp(progress, 0.02, 0.20)
        let release = MeminaIsoMotion.ramp(progress, 0.83, 0.99)
        slack = 2.35 * (1 - tighten + release)
        tape = .init(transport: MeminaIsoMotion.ramp(progress, 0.20, 0.83))
        shinePosition = MeminaIsoMotion.ramp(progress, 0.23, 0.83)
        shineOpacity = MeminaIsoMotion.ramp(progress, 0.23, 0.33) - MeminaIsoMotion.ramp(progress, 0.70, 0.83)
    }
}

/// The tape touches exactly the same circles the illustration draws. The two straight
/// reel spans use common external tangents, followed by clockwise arcs on the guides.
nonisolated struct MeminaCassetteTape {
    static let leftReel = MeminaIsoPlanar(-14, -3)
    static let rightReel = MeminaIsoPlanar(14, -3)
    static let leftGuide = MeminaIsoPlanar(-24, 11)
    static let rightGuide = MeminaIsoPlanar(24, 11)
    static let guideRadius = 2.25
    private static let fullReelRadius = 8.0
    private static let emptyReelRadius = 5.35

    let leftRadius: Double
    let rightRadius: Double
    let leftTangent: (start: MeminaIsoPlanar, end: MeminaIsoPlanar)
    let rightTangent: (start: MeminaIsoPlanar, end: MeminaIsoPlanar)
    // Spoke rotation follows radial winding. The two radii exchange the same tape area.
    var leftTurn: Double { -3 * (Self.fullReelRadius - leftRadius) }
    var rightTurn: Double { -3 * (rightRadius - Self.emptyReelRadius) }

    init(transport: Double) {
        let full = Self.fullReelRadius * Self.fullReelRadius
        let moved = (full - 6.5 * 6.5) * transport
        let source = sqrt(full - moved)
        let takeup = sqrt(Self.emptyReelRadius * Self.emptyReelRadius + moved)
        leftRadius = source
        rightRadius = takeup
        leftTangent = Self.tangent(from: Self.leftReel, radius: source, to: Self.leftGuide, radius: Self.guideRadius)
        rightTangent = Self.tangent(from: Self.rightGuide, radius: Self.guideRadius, to: Self.rightReel, radius: takeup)
    }

    func path(slack: Double = 0) -> [MeminaIsoPlanar] {
        let left = Self.arc(center: Self.leftGuide, from: leftTangent.end, angle: .pi / 2)
        let rightStart = Self.rightGuide + MeminaIsoPlanar(0, Self.guideRadius)
        let rightHeading = rightTangent.start - Self.rightGuide
        let right = Self.arc(center: Self.rightGuide, from: rightStart, angle: atan2(rightHeading.y, rightHeading.x))
        let bow = slack > 0 ? Self.slackSpan(amount: slack) : []
        return [leftTangent.start] + left + bow + right + [rightTangent.end]
    }

    private static func slackSpan(amount: Double) -> [MeminaIsoPlanar] {
        let start = leftGuide + .init(0, guideRadius)
        let end = rightGuide + .init(0, guideRadius)
        return (1..<16).map { step in
            let position = Double(step) / 16
            // Leave the first and last segments tangent to the guide circles.
            let phase = Double(step - 1) / 14
            let offset = 4 * phase * (1 - phase)
            return start + position * (end - start) + .init(0, amount * offset * offset)
        }
    }

    private static func tangent(from start: MeminaIsoPlanar, radius first: Double,
                                to end: MeminaIsoPlanar, radius second: Double) -> (MeminaIsoPlanar, MeminaIsoPlanar) {
        let delta = end - start
        let length = hypot(delta.x, delta.y)
        let along = delta / length
        let offset = (first - second) / length
        let normal = offset * along + sqrt(1 - offset * offset) * MeminaIsoPlanar(-along.y, along.x)
        return (start + first * normal, end + second * normal)
    }

    private static func arc(center: MeminaIsoPlanar, from contact: MeminaIsoPlanar, angle target: Double) -> [MeminaIsoPlanar] {
        let offset = contact - center
        let start = atan2(offset.y, offset.x)
        let end = target > start ? target - 2 * .pi : target
        return (0...16).map { step in
            let angle = MeminaIsoMotion.mix(start, end, Double(step) / 16)
            return center + guideRadius * .init(cos(angle), sin(angle))
        }
    }
}

nonisolated struct MeminaChecklistPose {
    static let first = -19.0
    static let second = -4.0
    static let third = 11.0
    static let depth = 10.5
    static let restZ = 6.8

    let activeY: Double
    let otherY: Double
    let lift: Double
    var activeZ: Double { Self.restZ + lift }
    var shadowOpacity: Double { 0.44 * lift / Self.raisedHeight }
    private static let raisedHeight = 14.0

    init(progress: Double) {
        let activeTravel = MeminaIsoMotion.ramp(progress, 0.31, 0.73)
        let otherTravel = MeminaIsoMotion.ramp(progress, 0.24, 0.62)
        activeY = MeminaIsoMotion.mix(Self.second, Self.first, activeTravel)
        otherY = MeminaIsoMotion.mix(Self.first, Self.second, otherTravel)
        lift = Self.raisedHeight * (MeminaIsoMotion.ramp(progress, 0.04, 0.24) - MeminaIsoMotion.ramp(progress, 0.74, 0.97))
    }
}

nonisolated struct MeminaDayRailPose {
    static let slotWidth = 30.0
    static let rear = -7.4
    static let depth = 13.8
    static let appointmentIndex = 9
    static let restingHeight = 8.35
    static var front: Double { rear + depth }
    static var appointmentTick: Double { tickX(appointmentIndex) }

    let x: Double
    let z: Double
    let landingPulse: Double
    var cursor: Double { x + Self.slotWidth / 2 }

    static func tickX(_ index: Int) -> Double { -34 + Double(index) * (68.0 / 12) }

    init(progress: Double) {
        let travel = MeminaIsoMotion.ramp(progress, 0.10, 0.76)
        let lift = MeminaIsoMotion.ramp(progress, 0.07, 0.25) - MeminaIsoMotion.ramp(progress, 0.61, 0.79)
        x = MeminaIsoMotion.mix(-34, Self.appointmentTick - Self.slotWidth / 2, travel)
        z = Self.restingHeight + 4.8 * lift
        landingPulse = MeminaIsoMotion.ramp(progress, 0.79, 0.86) - MeminaIsoMotion.ramp(progress, 0.88, 0.99)
    }
}

nonisolated struct MeminaBranchPose {
    static let entry = MeminaIsoPoint(-28, 0, 4.62)
    static let destination = MeminaIsoPoint(21, -16, 4.62)
    static let otherDestination = MeminaIsoPoint(21, 16, 4.62)
    static let selected = [MeminaIsoPoint(-8, 0, 4.62), .init(6, -16, 4.62), destination]
    static let alternate = [selected[0], .init(6, 16, 4.62), otherDestination]

    let signal: [MeminaIsoPoint]
    let tile: MeminaIsoPoint
    let checkProgress: Double
    let hasReachedJunction: Bool
    let pedestalZ: Double
    let junctionPulse: Double

    init(progress: Double) {
        let arrival = MeminaIsoMotion.ramp(progress, 0.05, 0.30)
        let travel = MeminaIsoMotion.ramp(progress, 0.43, 0.77)
        let branch = MeminaIsoMotion.prefix(of: Self.selected, progress: travel)
        let cursor = branch.last ?? Self.selected[0]
        hasReachedJunction = arrival == 1
        signal = arrival == 1 ? [Self.entry] + branch : MeminaIsoMotion.prefix(of: [Self.entry, Self.selected[0]], progress: arrival)
        pedestalZ = cursor.z + 2.2 * MeminaIsoMotion.ramp(travel, 0.85, 1)
        let raised = MeminaIsoMotion.ramp(progress, 0.29, 0.45)
        let settled = MeminaIsoMotion.ramp(progress, 0.72, 0.87)
        let clearance = (3.2 + 10 * raised) * (1 - settled)
        tile = .init(cursor.x, cursor.y, pedestalZ + 2.3 + clearance)
        junctionPulse = MeminaIsoMotion.ramp(progress, 0.30, 0.37) - MeminaIsoMotion.ramp(progress, 0.40, 0.53)
        checkProgress = MeminaIsoMotion.ramp(progress, 0.87, 0.99)
    }
}
