import SwiftUI
import WebKit

struct Game: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        if let page = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

@main
struct RampartYardApp: App {
    var body: some Scene {
        WindowGroup {
            Game().ignoresSafeArea().statusBarHidden(true).hideSystemOverlays()
        }
    }
}

extension View {
    // persistentSystemOverlays only exists on iOS 16 and later
    @ViewBuilder func hideSystemOverlays() -> some View {
        if #available(iOS 16.0, *) {
            persistentSystemOverlays(.hidden)
        } else {
            self
        }
    }
}
