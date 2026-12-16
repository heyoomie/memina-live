import SwiftUI
import UIKit

/// A single native touch owner. The visual layer never installs a DragGesture.
struct MeminaPressSurface: UIViewRepresentable {
    enum Event {
        case began(CGPoint, CGSize)
        case moved(CGSize)
        case released
        case cancelled
    }

    var enabled: Bool
    var margin: CGFloat = 0
    var maximumTravel: CGFloat? = nil
    var onEvent: (Event) -> Void

    func makeUIView(context: Context) -> Control {
        let control = Control()
        control.backgroundColor = .clear
        control.isAccessibilityElement = false
        control.isMultipleTouchEnabled = false
        return control
    }

    func updateUIView(_ control: Control, context: Context) {
        control.isEnabled = enabled
        control.margin = margin
        control.maximumTravel = maximumTravel
        control.onEvent = onEvent
    }

    static func dismantleUIView(_ control: Control, coordinator: ()) {
        control.onEvent = nil
        control.cancelTracking(with: nil)
    }

    final class Control: UIControl {
        var margin: CGFloat = 0
        var maximumTravel: CGFloat?
        var onEvent: ((MeminaPressSurface.Event) -> Void)?
        private var press = MeminaPressSession()

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            let point = touch.location(in: self)
            guard press.begin(at: point, bounds: bounds, enabled: isEnabled) else { return false }
            onEvent?(.began(point, bounds.size))
            return true
        }

        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            let point = touch.location(in: self)
            guard press.move(to: point, bounds: bounds, enabled: isEnabled,
                             margin: margin, maximumTravel: maximumTravel) else {
                onEvent?(.cancelled)
                return false
            }
            onEvent?(.moved(press.translation))
            return true
        }

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            guard press.active else { return }
            let valid = touch.map {
                press.move(to: $0.location(in: self), bounds: bounds, enabled: isEnabled,
                           margin: margin, maximumTravel: maximumTravel)
            } ?? false
            press.cancel()
            onEvent?(valid ? .released : .cancelled)
        }

        override func cancelTracking(with event: UIEvent?) {
            let wasActive = press.active
            press.cancel()
            super.cancelTracking(with: event)
            if wasActive { onEvent?(.cancelled) }
        }
    }
}

/// Cancellation is terminal for this finger; returning inside cannot reactivate it.
struct MeminaPressSession {
    private(set) var active = false
    private(set) var origin: CGPoint = .zero
    private(set) var translation: CGSize = .zero

    mutating func begin(at point: CGPoint, bounds: CGRect, enabled: Bool) -> Bool {
        guard enabled, !active, bounds.contains(point) else { return false }
        active = true
        origin = point
        translation = .zero
        return true
    }

    mutating func move(to point: CGPoint, bounds: CGRect, enabled: Bool,
                       margin: CGFloat = 0, maximumTravel: CGFloat? = nil) -> Bool {
        guard active else { return false }
        translation = CGSize(width: point.x - origin.x, height: point.y - origin.y)
        guard enabled, bounds.insetBy(dx: -margin, dy: -margin).contains(point),
              maximumTravel.map({ hypot(translation.width, translation.height) <= $0 }) ?? true else {
            cancel()
            return false
        }
        return true
    }

    mutating func cancel() { active = false; translation = .zero }

    static func rubberBand(_ value: CGFloat) -> CGFloat {
        value / (1 + abs(value) / 40)
    }
}
