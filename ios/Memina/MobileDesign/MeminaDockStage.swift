import SwiftUI
import UIKit
import Combine

/// Content avoids the keyboard; navigation slides away with the keyboard during input and returns
/// to the same position. Both follow the keyboard's own duration and curve.
struct MeminaDockStage<Page: View, Dock: View>: View {
    var showsDock: Bool
    var dockHeight: CGFloat
    @ViewBuilder var page: () -> Page
    @ViewBuilder var dock: () -> Dock
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var bounds: CGRect = .zero
    @State private var keyboardFrame: CGRect = .null
    @State private var inputFocused = false
    @State private var keyboardMotion = MeminaKeyboardMotion.standard

    private var keyboardInset: CGFloat {
        guard !keyboardFrame.isNull, bounds.intersects(keyboardFrame) else { return 0 }
        return max(0, bounds.maxY - keyboardFrame.minY)
    }
    private var keyboardVisible: Bool { inputFocused || keyboardInset > 0 }
    /// Reduce Motion keeps a short fade for the dock and moves nothing.
    private var dockAnimation: Animation { reduceMotion ? .easeOut(duration: 0.16) : keyboardMotion.animation }

    var body: some View {
        GeometryReader { geometry in
            let dockVisible = showsDock && !keyboardVisible
            let bottom = min(20, geometry.safeAreaInsets.bottom)
            let lowering = geometry.safeAreaInsets.bottom - bottom
            page()
                // Each root reserves enough room at the end of its scroll content for the floating dock.
                .environment(\.bandDockHeight, dockVisible ? max(0, dockHeight - lowering) : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaPadding(.bottom, keyboardInset)
                .scrollEdgeEffectHidden(dockVisible, for: .bottom)
                .clipped()
                .ignoresSafeArea(.container, edges: dockVisible ? .bottom : [])
                .animation(reduceMotion ? nil : keyboardMotion.animation, value: keyboardInset)
                .overlay(alignment: .bottom) {
                    if dockVisible {
                        dock()
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, -lowering)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bounds = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
            .merge(with: NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification))) { note in
            keyboardMotion = MeminaKeyboardMotion(note) ?? keyboardMotion
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .null
            withAnimation(dockAnimation) { keyboardFrame = frame }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
            keyboardMotion = MeminaKeyboardMotion(note) ?? keyboardMotion
            withAnimation(dockAnimation) { keyboardFrame = .null }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)
            .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification))) { _ in
            withAnimation(dockAnimation) { inputFocused = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)
            .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification))) { _ in
            withAnimation(dockAnimation) { inputFocused = false }
        }
    }
}

/// The keyboard's announced duration and curve, as a SwiftUI animation.
struct MeminaKeyboardMotion: Equatable {
    var duration: TimeInterval
    var curve: Int

    static let standard = MeminaKeyboardMotion(duration: 0.25, curve: 7)

    init(duration: TimeInterval, curve: Int) {
        self.duration = duration
        self.curve = curve
    }

    init?(_ note: Notification) {
        guard let info = note.userInfo,
              let duration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue else { return nil }
        self.duration = duration
        self.curve = (info[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 7
    }

    var animation: Animation {
        // A hardware keyboard reports no travel; a short ease keeps the dock change soft.
        let seconds = duration > 0 ? duration : 0.2
        switch curve {
        case UIView.AnimationCurve.easeIn.rawValue: return .easeIn(duration: seconds)
        case UIView.AnimationCurve.easeOut.rawValue: return .easeOut(duration: seconds)
        case UIView.AnimationCurve.linear.rawValue: return .linear(duration: seconds)
        case UIView.AnimationCurve.easeInOut.rawValue: return .easeInOut(duration: seconds)
        // Curve 7 is the system keyboard spring (mass 3, stiffness 1000, damping 500).
        default: return .interpolatingSpring(mass: 3, stiffness: 1000, damping: 500, initialVelocity: 0)
        }
    }
}
