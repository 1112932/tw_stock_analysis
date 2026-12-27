import SwiftUI
import WebKit

struct WebPortalView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let target = URL(string: urlString), uiView.url?.absoluteString != target.absoluteString {
            uiView.load(URLRequest(url: target))
        }
    }
}
