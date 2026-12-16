#if DEBUG
import SwiftUI

/// These labels are reported states, never progress inferred from a timer.
/// The current transport reports only `waiting`; its decorative matrix still moves.
nonisolated enum MeminaAgentWaitingStage: String, CaseIterable, Sendable {
    case waiting
    case scanning
    case building
    case refining

    var title: String {
        switch self {
        case .waiting: String(memina: "Preparing your answer")
        case .scanning: String(memina: "Scanning context")
        case .building: String(memina: "Building summary")
        case .refining: String(memina: "Refining answer")
        }
    }

    var detail: String {
        switch self {
        case .waiting: String(memina: "Waiting for Memina to reply")
        case .scanning: String(memina: "Finding the details that matter")
        case .building: String(memina: "Structuring the main ideas")
        case .refining: String(memina: "Checking the flow before replying")
        }
    }

    var accessibilityDescription: String { title + ", " + detail }
}

/// A fixed 3 by 3 matrix, with bright dots travelling through its faint persistent grid.
/// Its decorative cycle does not publish scanning/building/refining backend progress.
struct MeminaAgentWaitingIndicator: View {
    let stage: MeminaAgentWaitingStage
    var isActive = true

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @State private var motionOrigin = Date.now
    @State private var heldElapsed = 0.0

    private var isMoving: Bool {
        isActive && isVisible && scenePhase == .active && !reduceMotion
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isMoving)) { tick in
            let elapsed = heldElapsed + (isMoving ? max(0, tick.date.timeIntervalSince(motionOrigin)) : 0)
            MeminaAgentWaitingLayout(
                stage: stage,
                dots: reduceMotion
                    ? MeminaAgentWaitingGeometry.representativeDots(stage: stage)
                    : MeminaAgentWaitingGeometry.dots(stage: stage, elapsed: elapsed)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.accessibilityDescription)
        .accessibilityIdentifier("agent.waiting." + stage.rawValue)
        .onAppear {
            heldElapsed = 0
            motionOrigin = .now
            isVisible = true
        }
        .onDisappear { isVisible = false }
        .onScrollVisibilityChange(threshold: 0.05) { isVisible = $0 }
        .onChange(of: isMoving) { wasMoving, moving in
            if wasMoving {
                heldElapsed += max(0, Date.now.timeIntervalSince(motionOrigin))
            }
            if moving { motionOrigin = .now }
        }
    }
}

private struct MeminaAgentWaitingLayout: View {
    let stage: MeminaAgentWaitingStage
    let dots: [MeminaAgentWaitingGeometry.Dot]

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var markSize: CGFloat = 14

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            MeminaAgentWaitingMatrix(dots: dots)
                .frame(width: markSize, height: markSize)
                .padding(.top, 3)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(stage.title)
                    .font(MeminaPieceFont.subheadline)
                    .foregroundStyle(MeminaPieceTheme.text)
                    .contentTransition(.opacity)
                Text(stage.detail)
                    .font(MeminaPieceFont.caption)
                    .foregroundStyle(MeminaPieceTheme.muted)
                    .contentTransition(.opacity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: stage)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MeminaAgentWaitingMatrix: View {
    let dots: [MeminaAgentWaitingGeometry.Dot]

    var body: some View {
        let ink = MeminaPieceTheme.text
        Canvas { context, size in
            for dot in dots {
                let diameter = min(size.width, size.height) * dot.diameter
                let circle = CGRect(
                    x: size.width * dot.x - diameter / 2,
                    y: size.height * dot.y - diameter / 2,
                    width: diameter,
                    height: diameter
                )
                context.fill(Path(ellipseIn: circle), with: .color(ink.opacity(dot.opacity)))
            }
        }
    }
}

/// Reconstructed from the original 9.4 second video inspected in Chrome at 175%.
/// Coordinates stay fixed: the observed animation changes dot emphasis, not line topology.
/// The measured frames anchor these tracks; unobserved intermediate frames remain a reconstruction.
nonisolated enum MeminaAgentWaitingGeometry {
    struct Dot: Equatable, Sendable {
        let x: Double
        let y: Double
        let diameter: Double
        let opacity: Double
    }

    private struct Keyframe: Sendable {
        let time: Double
        let bright: [Int]
    }

    static let cycleDuration = 9.4
    static let ghostOpacity = 0.16

    // Row-major indices. Observed source anchors include bottom row at 0.469,
    // right cluster at 1.210, top row at 2.356, ghost grid at 3.485,
    // bottom-left at 4.825, vertical pair at 6.437, and right clusters at 6.571 / 7.806.
    // Extra keys carry those dots between the observed poses, without adding new primitives.
    private static let cycle: [Keyframe] = [
        .init(time: 0, bright: [6, 7, 8]),
        .init(time: 0.469, bright: [6, 7, 8]),
        .init(time: 0.84, bright: [3, 4, 5]),
        .init(time: 1.210, bright: [4, 5, 7, 8]),
        .init(time: 1.70, bright: [1, 2, 4, 5]),
        .init(time: 2.356, bright: [0, 1, 2]),
        .init(time: 2.82, bright: [3, 4, 5]),
        .init(time: 3.16, bright: [6, 7, 8]),
        .init(time: 3.485, bright: []),
        .init(time: 3.85, bright: [0]),
        .init(time: 4.17, bright: [4]),
        .init(time: 4.49, bright: [8]),
        .init(time: 4.825, bright: [6]),
        .init(time: 5.16, bright: [4]),
        .init(time: 5.49, bright: [2]),
        .init(time: 5.83, bright: [0, 4, 8]),
        .init(time: 6.16, bright: [2, 4, 6]),
        .init(time: 6.437, bright: [2, 5]),
        .init(time: 6.571, bright: [1, 2, 4, 5]),
        .init(time: 6.91, bright: [4, 5, 7, 8]),
        .init(time: 7.21, bright: [3, 4, 6, 7]),
        .init(time: 7.50, bright: [0, 1, 3, 4]),
        .init(time: 7.806, bright: [1, 2, 4, 5]),
        .init(time: 8.15, bright: [4, 5, 7, 8]),
        .init(time: 8.48, bright: [3, 4, 6, 7]),
        .init(time: 8.78, bright: [0, 1, 3, 4]),
        .init(time: 9.040, bright: [1, 2, 4, 5, 8]),
        .init(time: cycleDuration, bright: [6, 7, 8])
    ]

    static func dots(stage: MeminaAgentWaitingStage, elapsed: Double) -> [Dot] {
        let elapsed = sanitized(elapsed)
        if stage == .waiting {
            return matrix(opacities: opacities(at: elapsed.truncatingRemainder(dividingBy: cycleDuration)))
        }
        let (start, duration): (Double, Double) = switch stage {
        case .waiting, .scanning: (0, 3.3)
        case .building: (3.3, 3.0)
        case .refining: (6.3, 3.1)
        }
        let offset = elapsed.truncatingRemainder(dividingBy: duration)
        let values = opacities(at: start + offset)
        let remaining = duration - offset
        guard remaining < 0.22 else { return matrix(opacities: values) }
        let first = opacities(at: start)
        let blend = easeInOut(1 - remaining / 0.22)
        return matrix(opacities: zip(values, first).map { a, b in a + (b - a) * blend })
    }

    static func representativeDots(stage: MeminaAgentWaitingStage) -> [Dot] {
        let time: Double
        switch stage {
        case .waiting, .scanning: time = 0.469
        case .building: time = 4.825
        case .refining: time = 7.806
        }
        return matrix(opacities: opacities(at: time))
    }

    /// Used only by the isolated original-sequence Preview, never as transport progress.
    static func referenceStage(elapsed: Double) -> MeminaAgentWaitingStage {
        let time = sanitized(elapsed).truncatingRemainder(dividingBy: cycleDuration)
        if time < 3.3 { return .scanning }
        if time < 6.3 { return .building }
        return .refining
    }

    private static func sanitized(_ elapsed: Double) -> Double {
        elapsed.isFinite ? max(0, elapsed) : 0
    }

    private static func matrix(opacities: [Double]) -> [Dot] {
        (0..<9).map { index in
            .init(
                x: 0.12 + Double(index % 3) * 0.38,
                y: 0.12 + Double(index / 3) * 0.38,
                diameter: 0.20,
                opacity: opacities[index]
            )
        }
    }

    private static func opacities(at time: Double) -> [Double] {
        let upper = cycle.firstIndex(where: { $0.time > time }) ?? (cycle.count - 1)
        let lower = max(0, upper - 1)
        let from = cycle[lower]
        let to = cycle[upper]
        let duration = min(0.22, max(0.001, to.time - from.time))
        let blendStart = to.time - duration
        let fraction = min(1, max(0, (time - blendStart) / duration))
        let blend = easeInOut(fraction)
        return (0..<9).map { index in
            let a = from.bright.contains(index) ? 1.0 : ghostOpacity
            let b = to.bright.contains(index) ? 1.0 : ghostOpacity
            return a + (b - a) * blend
        }
    }

    /// The existing on-screen morph curve: cubic-bezier(0.77,0,0.175,1).
    /// Solving its x axis keeps elapsed time and authored opacity travel synchronized.
    private static func easeInOut(_ x: Double) -> Double {
        guard x > 0, x < 1 else { return x }
        var lower = 0.0
        var upper = 1.0
        for _ in 0..<12 {
            let t = (lower + upper) / 2
            let oneMinus = 1 - t
            let curveX = 3 * oneMinus * oneMinus * t * 0.77
                + 3 * oneMinus * t * t * 0.175 + t * t * t
            if curveX < x { lower = t } else { upper = t }
        }
        let t = (lower + upper) / 2
        return 3 * (1 - t) * t * t + t * t * t
    }
}

private struct MeminaAgentWaitingReferencePreview: View {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var origin = Date.now
    @State private var isVisible = false
    @State private var heldElapsed = 0.0

    private var isMoving: Bool { isVisible && scenePhase == .active && !reduceMotion }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Can you review this conversation and summarize the key points?")
                .font(MeminaPieceFont.body)
                .foregroundStyle(MeminaPieceTheme.text)
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isMoving)) { tick in
                let elapsed = reduceMotion ? 0
                    : heldElapsed + (isMoving ? max(0, tick.date.timeIntervalSince(origin)) : 0)
                let stage = MeminaAgentWaitingGeometry.referenceStage(elapsed: elapsed)
                MeminaAgentWaitingLayout(
                    stage: stage,
                    dots: reduceMotion
                        ? MeminaAgentWaitingGeometry.representativeDots(stage: stage)
                        : MeminaAgentWaitingGeometry.dots(stage: .waiting, elapsed: elapsed)
                )
            }
        }
        .padding(24)
        .background(MeminaPieceTheme.background)
        .preferredColorScheme(.dark)
        .onAppear { origin = .now; isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: isMoving) { wasMoving, moving in
            if wasMoving { heldElapsed += max(0, Date.now.timeIntervalSince(origin)) }
            if moving { origin = .now }
        }
    }
}

#Preview("Original status choreography") {
    MeminaAgentWaitingReferencePreview()
}

#Preview("Honest transport waiting") {
    MeminaAgentWaitingIndicator(stage: .waiting)
        .padding(24)
        .background(MeminaPieceTheme.background)
        .preferredColorScheme(.dark)
}
#endif
