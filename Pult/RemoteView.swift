import SwiftUI
import UIKit
import WebKit

/// Mi Box беретін пульт бетін толық экранда көрсетеді.
struct RemoteView: UIViewRepresentable {
    let box: Box
    let finder: Finder

    func makeCoordinator() -> Coordinator { Coordinator(box: box, finder: finder) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "pult")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = UIColor(Palette.body)
        web.scrollView.backgroundColor = UIColor(Palette.body)
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        context.coordinator.load(web)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) { }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.closed = true
        web.configuration.userContentController.removeScriptMessageHandler(forName: "pult")
        web.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let box: Box
        private let finder: Finder
        private let haptic = UIImpactFeedbackGenerator(style: .light)
        var closed = false

        init(box: Box, finder: Finder) {
            self.box = box
            self.finder = finder
        }

        func load(_ web: WKWebView) {
            var url = URLComponents()
            url.scheme = "http"
            url.host = box.host
            url.port = box.port
            url.path = "/"
            if let pin = finder.pin(for: box) { url.queryItems = [URLQueryItem(name: "k", value: pin)] }
            if let link = url.url {
                web.load(URLRequest(url: link, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8))
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["t"] as? String else { return }
            switch type {
            case "tap": haptic.impactOccurred()
            case "pin": if let pin = body["v"] as? String { finder.savePin(pin, for: box) }
            case "pick": finder.chooseAnother()
            case "lost": finder.recover()
            default: break
            }
        }

        /// Программа тек Mi Box-тың өз бетін ашады.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            navigationAction.request.url?.host == box.host ? .allow : .cancel
        }

        func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            retry(web)
        }

        func webViewWebContentProcessDidTerminate(_ web: WKWebView) { load(web) }

        private func retry(_ web: WKWebView) {
            finder.recover()
            Task { [weak self, weak web] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, let web, !self.closed else { return }
                self.load(web)
            }
        }
    }
}
