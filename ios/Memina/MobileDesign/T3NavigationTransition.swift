import UIKit
import ObjectiveC

/// One retained delegate per app navigation stack. SwiftUI's delegate still receives lifecycle events.
@MainActor
final class T3NavigationCoordinator: NSObject, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    private static var associationKey: UInt8 = 0
    private weak var navigation: UINavigationController?
    private weak var originalDelegate: (any UINavigationControllerDelegate)?
    private var reduced = false
    private var preferredSourceFrame: CGRect?
    private var lastSourceFrame = CGRect.zero
    private var lastTouchTime: TimeInterval = 0
    private var origins: [ObjectIdentifier: T3NavigationOrigin] = [:]
    private var interaction: UIPercentDrivenInteractiveTransition?
    private let touchObserver = UITapGestureRecognizer()
    private let edgeReturn = UIPanGestureRecognizer()
    private weak var shownController: UIViewController?
    private var shownStack: Set<ObjectIdentifier> = []
    private var cover: UIView?
    private var coverAnimator: T3NavigationAnimator?
    private var pendingCover: (snapshot: UIView, push: Bool, origin: T3NavigationOrigin)?

    static func install(on navigation: UINavigationController, reduced: Bool, sourceFrame: CGRect?) {
        let coordinator: T3NavigationCoordinator
        if let existing = objc_getAssociatedObject(navigation, &associationKey) as? T3NavigationCoordinator {
            coordinator = existing
        } else {
            coordinator = T3NavigationCoordinator(navigation: navigation)
            objc_setAssociatedObject(navigation, &associationKey, coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        coordinator.reduced = reduced
        if let sourceFrame { coordinator.preferredSourceFrame = sourceFrame }
        if navigation.delegate !== coordinator {
            coordinator.originalDelegate = navigation.delegate
            navigation.delegate = coordinator
        }
        navigation.interactivePopGestureRecognizer?.isEnabled = false
        navigation.interactiveContentPopGestureRecognizer?.isEnabled = false
    }

    private init(navigation: UINavigationController) {
        self.navigation = navigation
        super.init()
        touchObserver.cancelsTouchesInView = false
        touchObserver.delaysTouchesBegan = false
        touchObserver.delaysTouchesEnded = false
        touchObserver.delegate = self
        navigation.view.addGestureRecognizer(touchObserver)
        edgeReturn.addTarget(self, action: #selector(handleReturn(_:)))
        edgeReturn.delegate = self
        navigation.view.addGestureRecognizer(edgeReturn)
        NotificationCenter.default.addObserver(self, selector: #selector(deactivate),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func deactivate() {
        interaction?.cancel()
        interaction = nil
        coverAnimator?.finishCover()
        cover?.removeFromSuperview()
        cover = nil
        pendingCover = nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let navigation else { return false }
        let point = touch.location(in: navigation.view)
        if gestureRecognizer === edgeReturn {
            return navigation.view.effectiveUserInterfaceLayoutDirection == .rightToLeft
                ? point.x >= navigation.view.bounds.width - 24 : point.x <= 24
        }
        if let frame = preferredSourceFrame,
           navigation.view.convert(frame, from: navigation.view.window).contains(point) {
            lastSourceFrame = navigation.view.convert(frame, from: navigation.view.window)
        } else {
            var hit = touch.view
            while let view = hit, view !== navigation.view, !(view is UIControl) { hit = view.superview }
            if let control = hit as? UIControl {
                lastSourceFrame = control.convert(control.bounds, to: navigation.view)
            } else {
                lastSourceFrame = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
            }
        }
        lastTouchTime = ProcessInfo.processInfo.systemUptime
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === touchObserver || otherGestureRecognizer === touchObserver
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgeReturn else { return true }
        guard let navigation else { return false }
        let velocity = edgeReturn.velocity(in: navigation.view)
        let direction: CGFloat = navigation.view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil && cover == nil
            && velocity.x * direction > 0 && abs(velocity.x) > abs(velocity.y)
    }

    @objc private func handleReturn(_ gesture: UIPanGestureRecognizer) {
        guard let navigation else { return }
        let direction: CGFloat = navigation.view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        let width = max(1, navigation.view.bounds.width)
        let progress = min(1, max(0, gesture.translation(in: navigation.view).x * direction / width))
        switch gesture.state {
        case .began:
            interaction = UIPercentDrivenInteractiveTransition()
            navigation.popViewController(animated: true)
        case .changed:
            interaction?.update(progress)
        case .ended:
            let projected = progress + gesture.velocity(in: navigation.view).x * direction * 0.2 / width
            if projected > 0.5 { interaction?.finish() } else { interaction?.cancel() }
            interaction = nil
        case .cancelled, .failed:
            interaction?.cancel()
            interaction = nil
        default: break
        }
    }

    func navigationController(_ navigationController: UINavigationController,
                              animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController, to toVC: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        let bounds = navigationController.view.bounds
        let origin: T3NavigationOrigin
        if operation == .push {
            let fallback = CGRect(x: 16, y: navigationController.view.safeAreaInsets.top + 4, width: 44, height: 44)
            let rect = ProcessInfo.processInfo.systemUptime - lastTouchTime < 1 ? lastSourceFrame : fallback
            origin = T3NavigationOrigin(rect: rect, bounds: bounds)
            origins[ObjectIdentifier(toVC)] = origin
        } else {
            origin = origins[ObjectIdentifier(fromVC)] ?? T3NavigationOrigin(
                rect: CGRect(x: 16, y: navigationController.view.safeAreaInsets.top + 4, width: 44, height: 44), bounds: bounds)
        }
        let direction: CGFloat = navigationController.view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        return T3NavigationAnimator(push: operation == .push, origin: origin, reduced: reduced, direction: direction)
    }

    func navigationController(_ navigationController: UINavigationController,
                              interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning) -> (any UIViewControllerInteractiveTransitioning)? {
        interaction
    }

    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        // SwiftUI also commits navigation with animated=false. Cover that commit with the same
        // transition instead of changing its path or starting a second push.
        if !animated, let shownController, shownController !== viewController,
           let snapshot = shownController.view.snapshotView(afterScreenUpdates: false) {
            coverAnimator?.finishCover()
            cover?.removeFromSuperview()
            let bounds = navigationController.view.bounds
            let push = !shownStack.contains(ObjectIdentifier(viewController))
            let origin: T3NavigationOrigin
            if push {
                let fallback = CGRect(x: 16, y: navigationController.view.safeAreaInsets.top + 4, width: 44, height: 44)
                origin = T3NavigationOrigin(rect: ProcessInfo.processInfo.systemUptime - lastTouchTime < 1 ? lastSourceFrame : fallback,
                                            bounds: bounds)
                origins[ObjectIdentifier(viewController)] = origin
            } else {
                origin = origins[ObjectIdentifier(shownController)] ?? T3NavigationOrigin(rect: CGRect(x: 16, y: navigationController.view.safeAreaInsets.top + 4, width: 44, height: 44), bounds: bounds)
            }
            let surface = UIView(frame: bounds)
            surface.backgroundColor = .black
            surface.accessibilityElementsHidden = true
            snapshot.frame = surface.bounds
            surface.addSubview(snapshot)
            navigationController.view.addSubview(surface)
            cover = surface
            pendingCover = (snapshot, push, origin)
        }
        originalDelegate?.navigationController?(navigationController, willShow: viewController, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        originalDelegate?.navigationController?(navigationController, didShow: viewController, animated: animated)
        shownController = viewController
        shownStack = Set(navigationController.viewControllers.map(ObjectIdentifier.init))
        if let surface = cover, let pending = pendingCover {
            pendingCover = nil
            navigationController.view.bringSubviewToFront(surface)
            Task { @MainActor [weak self, weak navigationController] in
                await Task.yield()
                guard let self, self.cover === surface else { return }
                viewController.view.layoutIfNeeded()
                guard let snapshot = viewController.view.snapshotView(afterScreenUpdates: true) else {
                    surface.removeFromSuperview()
                    self.cover = nil
                    return
                }
                let direction: CGFloat = navigationController?.view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
                let transition = T3NavigationAnimator(push: pending.push, origin: pending.origin, reduced: self.reduced, direction: direction)
                self.coverAnimator = transition
                transition.animateCover(from: pending.snapshot, to: snapshot, in: surface) { [weak self] in
                    surface.removeFromSuperview()
                    guard self?.cover === surface else { return }
                    self?.cover = nil
                    self?.coverAnimator = nil
                    UIAccessibility.post(notification: .screenChanged, argument: nil)
                }
            }
        }
        navigationController.interactivePopGestureRecognizer?.isEnabled = false
        navigationController.interactiveContentPopGestureRecognizer?.isEnabled = false
        let retained = Set(navigationController.viewControllers.map(ObjectIdentifier.init))
        origins = origins.filter { retained.contains($0.key) }
    }

    func navigationControllerSupportedInterfaceOrientations(_ navigationController: UINavigationController) -> UIInterfaceOrientationMask {
        originalDelegate?.navigationControllerSupportedInterfaceOrientations?(navigationController)
            ?? navigationController.topViewController?.supportedInterfaceOrientations ?? .all
    }

    func navigationControllerPreferredInterfaceOrientationForPresentation(_ navigationController: UINavigationController) -> UIInterfaceOrientation {
        originalDelegate?.navigationControllerPreferredInterfaceOrientationForPresentation?(navigationController)
            ?? navigationController.topViewController?.preferredInterfaceOrientationForPresentation ?? .portrait
    }
}

private struct T3NavigationOrigin {
    let unitRect: CGRect
    init(rect: CGRect, bounds: CGRect) {
        unitRect = CGRect(x: rect.minX / max(1, bounds.width), y: rect.minY / max(1, bounds.height),
                          width: rect.width / max(1, bounds.width), height: rect.height / max(1, bounds.height))
    }
    func rect(in bounds: CGRect) -> CGRect {
        CGRect(x: unitRect.minX * bounds.width, y: unitRect.minY * bounds.height,
               width: unitRect.width * bounds.width, height: unitRect.height * bounds.height).intersection(bounds)
    }
}

/// The approved 1+2: a32pt slide and a trigger-origin reveal share the same interruptible animation.
private final class T3NavigationAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let push: Bool
    let origin: T3NavigationOrigin
    let reduced: Bool
    let direction: CGFloat
    private var animator: UIViewPropertyAnimator?
    init(push: Bool, origin: T3NavigationOrigin, reduced: Bool, direction: CGFloat) {
        self.push = push
        self.origin = origin
        self.reduced = reduced
        self.direction = direction
    }

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        reduced ? 0.15 : push ? MeminaMotion.push.duration : 0.2
    }

    private var timing: any UITimingCurveProvider {
        // Keep the edge-driven return under the user's finger.
        if push && !reduced {
            let spring = MeminaMotion.push
            return UISpringTimingParameters(mass: spring.mass, stiffness: spring.stiffness,
                                            damping: spring.damping, initialVelocity: .zero)
        }
        return UICubicTimingParameters(controlPoint1: CGPoint(x: 0.4, y: 0), controlPoint2: CGPoint(x: 0.2, y: 1))
    }
    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        interruptibleAnimator(using: transitionContext).startAnimation()
    }
    func interruptibleAnimator(using context: any UIViewControllerContextTransitioning) -> any UIViewImplicitlyAnimating {
        if let animator { return animator }
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to) else {
            let empty = UIViewPropertyAnimator(duration: 0, curve: .linear)
            empty.addCompletion { _ in context.completeTransition(false) }
            return empty
        }
        return makeAnimator(from: from, to: to, in: context.containerView) { context.completeTransition(!context.transitionWasCancelled) }
    }

    func animateCover(from: UIView, to: UIView, in container: UIView, completion: @escaping () -> Void) {
        makeAnimator(from: from, to: to, in: container) { [weak self] in
            self?.animator = nil
            completion()
        }.startAnimation()
    }

    func finishCover() {
        guard let animator, animator.state == .active else { return }
        animator.stopAnimation(false)
        animator.finishAnimation(at: .end)
    }

    private func makeAnimator(from: UIView, to: UIView, in container: UIView, completion: @escaping () -> Void) -> UIViewPropertyAnimator {
        let animation = UIViewPropertyAnimator(duration: transitionDuration(using: nil), timingParameters: timing)
        animator = animation
        let bounds = container.bounds
        let source = origin.rect(in: bounds)
        let wrapper = UIView(frame: push ? source : bounds)
        wrapper.clipsToBounds = true
        wrapper.layer.cornerRadius = push ? 8 : 0
        to.frame = bounds
        if push { container.addSubview(to) } else { container.insertSubview(to, belowSubview: from) }
        let wrapped = push ? to : from
        if !reduced {
            container.addSubview(wrapper)
            wrapper.addSubview(wrapped)
            wrapped.frame = push ? bounds.offsetBy(dx: -source.minX, dy: -source.minY) : bounds
        }
        let distance: CGFloat = reduced ? 0 : 32 * direction
        to.alpha = 0
        to.transform = CGAffineTransform(translationX: push ? distance : -distance, y: 0)
        animation.addAnimations {
            to.alpha = 1
            to.transform = .identity
            from.alpha = 0
            from.transform = CGAffineTransform(translationX: self.push ? -distance : distance, y: 0)
            if !self.reduced {
                wrapper.frame = self.push ? bounds : source
                wrapper.layer.cornerRadius = self.push ? 0 : 8
                // Counter the moving mask origin, keeping the page's full-size layout stable.
                wrapped.center = self.push ? CGPoint(x: bounds.midX, y: bounds.midY)
                    : CGPoint(x: bounds.midX - source.minX, y: bounds.midY - source.minY)
            }
        }
        animation.addCompletion { _ in
            from.transform = .identity
            to.transform = .identity
            from.alpha = 1
            to.alpha = 1
            if !self.reduced {
                container.addSubview(wrapped)
                wrapped.frame = bounds
                wrapper.removeFromSuperview()
            }
            completion()
        }
        return animation
    }
    func animationEnded(_ transitionCompleted: Bool) { animator = nil }
}
