import CoreMotion
import SwiftUI

/// One illustrated medal, using a thumbnail in the grid and the original for large displays.
struct MeminaMilestoneMedal: View {
    let milestone: MeminaMilestone
    var isLit = true
    var size: CGFloat = 80
    /// How far the medal leans, -1...1 on each axis.
    var tilt: CGSize = .zero
    /// While a medal lights up: 0 is dark, 1 is fully lit.
    var light: Double?

    var body: some View {
        Image(size > 140 ? milestone.artwork : milestone.thumbnailArtwork)
            .renderingMode(.original).resizable().interpolation(.high).scaledToFit()
            .saturation(isLit ? light ?? 1 : 0)
            .frame(width: size, height: size)
            .rotation3DEffect(.degrees(tilt.width * 9), axis: (0, 1, 0), perspective: 0.55)
            .rotation3DEffect(.degrees(-tilt.height * 9), axis: (1, 0, 0), perspective: 0.55)
            .accessibilityHidden(true)
    }
}

/// The phone's lean, so a medal in the hand catches the light. Runs only while a medal is shown large.
@Observable @MainActor final class MeminaGlassTilt {
    private(set) var lean = CGSize.zero
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var rest: CMAttitude?
    #if DEBUG
    @ObservationIgnored private var sweep: Task<Void, Never>?
    #endif

    func start() {
        #if DEBUG
        // The Simulator has no sensors: a phone leaning in a slow circle goes through the same steps.
        if MeminaLaunchOptions.current.contains(.milestoneTiltSweep) {
            sweep = Task { [weak self] in
                var angle = 0.0
                while !Task.isCancelled, let self {
                    lean = Self.eased(lean, roll: sin(angle) * 0.42, pitch: cos(angle) * 0.42)
                    angle += 0.03
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            return
        }
        #endif
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        rest = nil
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            MainActor.assumeIsolated { self.update(data.attitude) }
        }
    }

    func stop() {
        #if DEBUG
        sweep?.cancel()
        #endif
        motion.stopDeviceMotionUpdates()
        lean = .zero
    }

    private func update(_ attitude: CMAttitude) {
        guard let rest else { rest = attitude.copy() as? CMAttitude; return }
        attitude.multiply(byInverseOf: rest)
        lean = Self.eased(lean, roll: attitude.roll, pitch: attitude.pitch)
    }

    /// One sensor sample: roll and pitch are radians from the pose the medal opened in. The glass eases
    /// towards them, so the highlight does not tremble with the hand.
    nonisolated static func eased(_ lean: CGSize, roll: Double, pitch: Double) -> CGSize {
        let reach = 0.42 // radians of lean that take the glass to its limit
        let target = CGSize(width: max(-1, min(1, roll / reach)), height: max(-1, min(1, pitch / reach)))
        return CGSize(width: lean.width + (target.width - lean.width) * 0.18,
                      height: lean.height + (target.height - lean.height) * 0.18)
    }
}
