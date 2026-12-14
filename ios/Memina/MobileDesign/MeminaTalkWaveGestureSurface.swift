import SwiftUI
import UIKit

/// Direct manipulation uses a snapshot of the range at touch-down. Playback and
/// SwiftUI updates cannot move that coordinate system during the gesture.
struct MeminaTalkWaveGestureSurface: UIViewRepresentable {
    @Binding var range: MeminaTalkTimeRange
    let duration: Double
    let seek: (Double) -> Void
    let explore: () -> Void
    let playbackTime: () -> Double
    let scrubbing: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = TouchSurface()
        view.onTouchesFinished = { [weak coordinator = context.coordinator] in coordinator?.touchesFinished() }
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.scrub(_:)))
        pan.maximumNumberOfTouches = 1
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.require(toFail: pinch)
        tap.require(toFail: pan)
        for recognizer in [pinch, pan, tap] {
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = context.coordinator
            view.addGestureRecognizer(recognizer)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.parent = self }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: MeminaTalkWaveGestureSurface
        private var originalRange: MeminaTalkTimeRange?
        private var anchorTime = 0.0
        private var initialPinchScale = 1.0
        private var panRange: MeminaTalkTimeRange?
        private var scrubAnchor: Double?
        private var suppressPan = false

        init(_ parent: MeminaTalkWaveGestureSurface) { self.parent = parent }

        private func fraction(_ recognizer: UIGestureRecognizer) -> Double {
            guard let view = recognizer.view else { return 0.5 }
            return min(1, max(0, recognizer.location(in: view).x / max(1, view.bounds.width)))
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                // A remaining finger after a pinch must never become a seek.
                suppressPan = true
                finishPan()
                originalRange = parent.range
                initialPinchScale = max(0.001, recognizer.scale)
                anchorTime = parent.range.time(at: fraction(recognizer))
                parent.explore()
            case .changed:
                guard let originalRange, parent.duration > 0, recognizer.numberOfTouches == 2 else { return }
                // The centroid may move while pinching; retain the audio point between the fingers.
                parent.range = originalRange.zoomed(
                    to: parent.duration / max(0.001, originalRange.span) * recognizer.scale / initialPinchScale,
                    duration: parent.duration, anchor: anchorTime, fraction: fraction(recognizer))
            case .ended, .cancelled, .failed:
                originalRange = nil
            default:
                break
            }
        }

        @objc func scrub(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view).x / max(1, view.bounds.width)
            switch recognizer.state {
            case .began:
                guard originalRange == nil, !suppressPan, recognizer.numberOfTouches == 1 else { return }
                let range = parent.range
                let touch = fraction(recognizer) - translation
                let clock = parent.playbackTime()
                let grabsCursor = clock >= range.start && clock <= range.end
                    && abs(touch - range.fraction(at: clock)) * view.bounds.width <= 22
                panRange = range
                parent.explore()
                if grabsCursor || range.span >= parent.duration * 0.99 {
                    scrubAnchor = grabsCursor ? clock : range.time(at: touch)
                    parent.scrubbing(true)
                }
                updatePan(translation: translation)
            case .changed:
                guard originalRange == nil, !suppressPan, recognizer.numberOfTouches == 1 else { return }
                updatePan(translation: translation)
            case .ended, .cancelled, .failed:
                finishPan()
            default: break
            }
        }

        private func updatePan(translation: Double) {
            guard let panRange else { return }
            if let scrubAnchor {
                parent.seek(min(panRange.end, max(panRange.start, scrubAnchor + translation * panRange.span)))
            } else {
                parent.range = panRange.panned(to: panRange.start - translation * panRange.span, duration: parent.duration)
            }
        }

        private func finishPan() {
            panRange = nil
            if scrubAnchor != nil {
                scrubAnchor = nil
                parent.scrubbing(false)
            }
        }

        func touchesFinished() { suppressPan = false }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, originalRange == nil else { return }
            parent.seek(parent.range.time(at: fraction(recognizer)))
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // A second finger can take over an in-progress scrub. It never changes playback time.
            (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer)
                || (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
        }
    }

    /// A pinch stays exclusive until every finger is lifted, including when
    /// UIKit ends its recognizer as soon as the first finger leaves the glass.
    private final class TouchSurface: UIView {
        var onTouchesFinished: (() -> Void)?
        private var activeTouches = Set<UITouch>()

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches.formUnion(touches)
            super.touchesBegan(touches, with: event)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches.subtract(touches)
            if activeTouches.isEmpty { onTouchesFinished?() }
            super.touchesEnded(touches, with: event)
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches.subtract(touches)
            if activeTouches.isEmpty { onTouchesFinished?() }
            super.touchesCancelled(touches, with: event)
        }
    }
}
