// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Status Morph
// description: A constant-speed loading arc resolves into a stationary success or failure mark, with an optional caption.
// category: feedback
// minIOSVersion: "17.0"
// version: "2.0.0"
// pro: tool-execution-card
// tags: [status, loading, success, failure, trim, haptic, upload]

import SwiftUI

/// Idle, loading, success, and failure in one ring that lands as a solid block.
/// - Parameters:
///   - state: `.idle`, `.loading`, `.success`, or `.failure`.
///   - captions: Optional caption per state shown under the ring, morphed with `.blurReplace`. Use `.saving` for "Saving / Saved / Failed".
///   - size: Ring diameter in points; scales with Dynamic Type.
///   - lineWidth: Stroke width for the ring, check, and cross.
///   - tint: Overrides the success block color. Defaults to `style.success`.
///   - pops: Subtle settling scale when a result arrives; no overshoot.
///   - style: Block, stroke and caption colors. `.standard` lands green for success and red for failure, with dark ink marks.
struct MeminaStatusMorph: View {
    enum State: Hashable, Sendable { case idle, loading, success, failure }

    /// Colors for each state. Defaults follow the Swift Pieces house palette and adapt to light and dark.
    struct Style: Sendable {
        /// Block the ring floods into on success.
        var success: Color
        /// Block the ring floods into on failure.
        var failure: Color
        /// Check and cross color on the blocks.
        var ink: Color
        /// The spinning arc and idle stroke.
        var stroke: Color
        /// The quiet track behind the arc.
        var track: Color
        /// Caption color while idle or loading.
        var muted: Color
        /// Caption color once settled.
        var text: Color

        init(
            success: Color = MeminaPieceTheme.success,
            failure: Color = MeminaPieceTheme.error,
            ink: Color = Style.blockInk,
            stroke: Color = MDSTheme.adaptive(\.text),
            track: Color = MDSTheme.adaptive(\.line),
            muted: Color = MDSTheme.adaptive(\.secondary),
            text: Color = MDSTheme.adaptive(\.text)
        ) {
            self.success = success
            self.failure = failure
            self.ink = ink
            self.stroke = stroke
            self.track = track
            self.muted = muted
            self.text = text
        }

        static let standard = Style()

        static var blockInk: Color { MeminaPieceTheme.ink }
    }

    /// Captions for each state; `nil` hides the caption in that state.
    struct Captions: Sendable {
        var idle: String?
        var loading: String?
        var success: String?
        var failure: String?

        init(idle: String? = nil, loading: String? = nil, success: String? = nil, failure: String? = nil) {
            self.idle = idle
            self.loading = loading
            self.success = success
            self.failure = failure
        }

        static var saving: Captions { Captions(loading: String(memina: "Saving"), success: String(memina: "Saved"), failure: String(memina: "Failed")) }

        func text(for state: State) -> String? {
            switch state {
            case .idle: idle
            case .loading: loading
            case .success: success
            case .failure: failure
            }
        }
    }

    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.meminaPieceReduceMotion) private var systemReduced
    @Environment(\.scenePhase) private var scene
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 32
    private var reduceMotion: Bool { appReduced || systemReduced }

    private let state: State
    private let captions: Captions?
    private let lineWidth: CGFloat
    private let tint: Color?
    private let pops: Bool
    private let style: Style

    init(state: State, captions: Captions? = nil, size: CGFloat = 32, lineWidth: CGFloat = 3, tint: Color? = nil, pops: Bool = true, style: Style = .standard) {
        self.state = state
        self.captions = captions
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.lineWidth = lineWidth
        self.tint = tint
        self.pops = pops
        self.style = style
    }

    var body: some View {
        VStack(spacing: max(6, size * 0.16)) {
            MeminaStatusRing(state: state, lineWidth: lineWidth, tint: tint,
                             style: style, reduced: reduceMotion, active: scene == .active, pops: pops)
                .frame(width: size, height: size)
                // Core Animation owns the icon. Ancestor state/layout transactions
                // must never interpolate the spinner's clock or its bounds.
                .transaction { $0.animation = nil }
            if let captions { caption(captions) }
        }
        .sensoryFeedback(.success, trigger: state) { (_: State, new: State) in scene == .active && new == .success }
        .sensoryFeedback(.error, trigger: state) { (_: State, new: State) in scene == .active && new == .failure }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(captions?.text(for: state) ?? label)
        .accessibilityAddTraits(state == .loading ? .updatesFrequently : [])
    }

    private func caption(_ captions: Captions) -> some View {
        let quiet = state == .idle || state == .loading
        return ZStack {
            if let text = captions.text(for: state) {
                Text(text)
                    .id(text)
                    .transition(morph)
            }
        }
        .font(MeminaPieceFont.fixed(max(12, size * 0.2), weight: quiet ? .medium : .bold))
        .foregroundStyle(quiet ? style.muted : style.text)
        .frame(minHeight: max(16, size * 0.26))
        .animation(.smooth(duration: 0.3), value: state)
    }

    private var morph: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }

    private var label: String {
        switch state {
        case .idle: String(memina: "Idle")
        case .loading: String(memina: "Loading")
        case .success: String(memina: "Success")
        case .failure: String(memina: "Failed")
        }
    }
}

/// The compositor rotates one persistent layer. Results retarget opacity from
/// presentation values, so retry/back/background cannot replay delayed marks.
private struct MeminaStatusRing: UIViewRepresentable {
    let state: MeminaStatusMorph.State
    let lineWidth: CGFloat
    let tint: Color?
    let style: MeminaStatusMorph.Style
    let reduced: Bool
    let active: Bool
    let pops: Bool

    func makeUIView(context: Context) -> MeminaStatusRingView { MeminaStatusRingView() }
    func updateUIView(_ view: MeminaStatusRingView, context: Context) {
        view.update(state: state, lineWidth: lineWidth, success: UIColor(tint ?? style.success),
                    failure: UIColor(style.failure), ink: UIColor(style.ink),
                    stroke: UIColor(style.stroke), track: UIColor(style.track),
                    reduced: reduced, active: active, pops: pops)
    }
    static func dismantleUIView(_ view: MeminaStatusRingView, coordinator: ()) { view.stop() }
}

final class MeminaStatusRingView: UIView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let success = CALayer()
    private let failure = CALayer()
    private let successDisc = CAShapeLayer()
    private let failureDisc = CAShapeLayer()
    private let check = CAShapeLayer()
    private let cross = CAShapeLayer()
    private var state: MeminaStatusMorph.State?
    private var reduced = false
    private var active = true
    private var strokeWidth: CGFloat = 3
    private var rotation: CGFloat = -.pi / 2
    private let easeOut = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
        [track, arc, success, failure].forEach { layer.addSublayer($0) }
        success.addSublayer(successDisc); success.addSublayer(check)
        failure.addSublayer(failureDisc); failure.addSublayer(cross)
        [track, arc, check, cross].forEach {
            $0.fillColor = UIColor.clear.cgColor
            $0.lineCap = .round; $0.lineJoin = .round
        }
        arc.strokeEnd = 0.72
        [arc, success, failure].forEach { $0.opacity = 0 }
    }
    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        [track, arc, success, failure, successDisc, failureDisc, check, cross].forEach {
            // Setting frame on a rotating layer changes its geometry.
            $0.bounds = bounds
            $0.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        let ring = UIBezierPath(ovalIn: bounds.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)).cgPath
        track.path = ring; arc.path = ring
        track.lineWidth = strokeWidth; arc.lineWidth = strokeWidth
        successDisc.path = UIBezierPath(ovalIn: bounds).cgPath
        failureDisc.path = successDisc.path
        let rect = bounds.insetBy(dx: bounds.width * 0.29, dy: bounds.height * 0.29)
        let mark = UIBezierPath()
        mark.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.04))
        mark.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.1))
        mark.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.12))
        check.path = mark.cgPath
        let errorRect = bounds.insetBy(dx: bounds.width * 0.33, dy: bounds.height * 0.33)
        let error = UIBezierPath()
        error.move(to: CGPoint(x: errorRect.minX, y: errorRect.minY))
        error.addLine(to: CGPoint(x: errorRect.maxX, y: errorRect.maxY))
        error.move(to: CGPoint(x: errorRect.maxX, y: errorRect.minY))
        error.addLine(to: CGPoint(x: errorRect.minX, y: errorRect.maxY))
        cross.path = error.cgPath
        check.lineWidth = max(strokeWidth, bounds.width * 0.07); cross.lineWidth = check.lineWidth
        CATransaction.commit()
    }

    func update(state new: MeminaStatusMorph.State, lineWidth: CGFloat, success successColor: UIColor,
                failure failureColor: UIColor, ink: UIColor, stroke: UIColor, track trackColor: UIColor,
                reduced: Bool, active: Bool, pops: Bool) {
        let changed = state != new
        let environmentChanged = self.reduced != reduced || self.active != active
        let animate = state != nil && active && self.active && !environmentChanged
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strokeWidth = lineWidth
        successDisc.fillColor = successColor.cgColor; failureDisc.fillColor = failureColor.cgColor
        check.strokeColor = ink.cgColor; cross.strokeColor = ink.cgColor
        arc.strokeColor = stroke.cgColor; track.strokeColor = trackColor.cgColor
        if changed || environmentChanged {
            // Freeze at the actual displayed angle, never at modulo 360 or zero.
            freezeRotation()
            if new == .loading && !reduced && active { startRotation() }
            fade(track, to: new == .idle || new == .loading ? 1 : 0, animated: animate)
            fade(arc, to: new == .loading ? 1 : 0, animated: animate)
            fade(success, to: new == .success ? 1 : 0, animated: animate)
            fade(failure, to: new == .failure ? 1 : 0, animated: animate)
            for result in [success, failure] {
                let current = result.presentation()?.transform ?? result.transform
                result.removeAnimation(forKey: "settle")
                result.transform = CATransform3DIdentity
                if animate && !reduced && pops && result.opacity == 1 {
                    let settling = CABasicAnimation(keyPath: "transform")
                    settling.fromValue = (result.presentation()?.opacity ?? 0) > 0 ? current : CATransform3DMakeScale(0.97, 0.97, 1)
                    settling.toValue = CATransform3DIdentity
                    settling.duration = 0.2; settling.timingFunction = easeOut
                    result.add(settling, forKey: "settle")
                }
            }
        }
        self.state = new; self.reduced = reduced; self.active = active
        CATransaction.commit()
        setNeedsLayout()
    }

    private func fade(_ target: CALayer, to value: Float, animated: Bool) {
        let from = target.presentation()?.opacity ?? target.opacity
        target.removeAnimation(forKey: "opacity")
        target.opacity = value
        guard animated, from != value else { return }
        let transition = CABasicAnimation(keyPath: "opacity")
        transition.fromValue = from; transition.toValue = value
        transition.duration = 0.2; transition.timingFunction = easeOut
        target.add(transition, forKey: "opacity")
    }

    private func freezeRotation() {
        if let displayed = arc.presentation() { rotation = atan2(displayed.transform.m12, displayed.transform.m11) }
        arc.removeAnimation(forKey: "spin")
        arc.transform = CATransform3DMakeRotation(rotation, 0, 0, 1)
    }
    private func startRotation() {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = rotation; spin.toValue = rotation + .pi * 2
        spin.duration = 1 / 1.1; spin.repeatCount = .infinity
        spin.timingFunction = CAMediaTimingFunction(name: .linear)
        arc.add(spin, forKey: "spin")
    }
    func stop() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        freezeRotation()
        [track, arc, success, failure].forEach { $0.removeAllAnimations() }
        CATransaction.commit()
    }
}
