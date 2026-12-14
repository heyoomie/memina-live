import SwiftUI
import UIKit

/// Install the approved page transition while SwiftUI keeps ownership of navigation paths.
struct BandNavigationGestures: UIViewControllerRepresentable {
    var sourceFrame: CGRect? = nil
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.reduced = appReduced
        controller.sourceFrame = sourceFrame
        controller.connect()
        Task { @MainActor [weak controller] in controller?.connect() }
    }

    final class Controller: UIViewController {
        var reduced = false
        var sourceFrame: CGRect?
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            connect()
        }
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            connect()
        }
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            connect()
        }
        func connect() {
            if let navigationController {
                T3NavigationCoordinator.install(on: navigationController, reduced: reduced, sourceFrame: sourceFrame)
            } else if let parent {
                install(in: parent)
            }
        }
        private func install(in controller: UIViewController) {
            if let navigation = controller as? UINavigationController {
                T3NavigationCoordinator.install(on: navigation, reduced: reduced, sourceFrame: nil)
            }
            for child in controller.children { install(in: child) }
        }
    }
}
