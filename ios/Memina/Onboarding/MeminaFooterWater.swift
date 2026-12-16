import SwiftUI
import WebKit

/// The same glyph school as the website footer. The canvas and its renderer ship with the app.
struct MeminaFooterWater: View {
    let active: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        WaterCanvas(playing: active && phase == .active && !reduceMotion)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Swimming sharks drawn with characters", tableName: "MeminaEntry"))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("onboarding-footer-water")
    }
}

private struct WaterCanvas: UIViewRepresentable {
    let playing: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = UIColor(white: 7.0 / 255, alpha: 1)
        view.scrollView.backgroundColor = view.backgroundColor
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.isScrollEnabled = false
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.navigationDelegate = context.coordinator
        context.coordinator.load(in: view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.playing != playing else { return }
        coordinator.playing = playing
        if coordinator.ready { coordinator.updatePlayback(in: view) }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var playing = false
        var ready = false

        func load(in view: WKWebView) {
            ready = false
            guard let url = Bundle.main.url(forResource: "MeminaFooterWater", withExtension: "html") else {
                assertionFailure("Missing bundled footer animation")
                return
            }
            view.loadFileURL(url, allowingReadAccessTo: url)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            updatePlayback(in: webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            load(in: webView)
        }

        func updatePlayback(in view: WKWebView) {
            view.evaluateJavaScript("window.setWaterPlaying(\(playing ? "true" : "false"))", completionHandler: nil)
        }
    }
}
