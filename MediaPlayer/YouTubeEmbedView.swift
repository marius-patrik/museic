import SwiftUI
import WebKit

/// Official YouTube embed. Foreground only — iOS/YouTube do not allow
/// background playback of embeds; UI labels this honestly.
struct YouTubeEmbedView: UIViewRepresentable {
    let videoID: String
    var autoplay: Bool = true

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.isScrollEnabled = false
        web.isOpaque = false
        web.backgroundColor = .black
        load(web)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        if context.coordinator.loadedID != videoID {
            context.coordinator.loadedID = videoID
            load(web)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var loadedID: String? }

    private func load(_ web: WKWebView) {
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body{margin:0;background:#000}iframe{width:100vw;height:56.25vw;border:0}</style></head>
        <body><iframe src="https://www.youtube-nocookie.com/embed/\(videoID)?autoplay=\(autoplay ? 1 : 0)&playsinline=1&rel=0"
        allow="autoplay; encrypted-media; picture-in-picture" allowfullscreen></iframe></body></html>
        """
        web.loadHTMLString(html, baseURL: URL(string: "https://www.youtube-nocookie.com"))
    }
}
