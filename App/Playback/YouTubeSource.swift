import SwiftUI
import WebKit

/// Source B: YouTube's official embedded player, driven through its IFrame API.
///
/// It never touches the media streams. YouTube's terms ask for a visible player of at least
/// 200×200 with nothing over it, so this source says it can't play in the background and
/// `PlayerModel` pauses it whenever its view is hidden.
@MainActor
final class YouTubeSource: NSObject, MusicSource, WKScriptMessageHandler, WKNavigationDelegate {
    let playsInBackground = false
    var onEvent: ((SourceEvent) -> Void)?
    private(set) var time: TimeInterval = 0
    let webView: WKWebView
    private var ready = false
    private var pageRequested = false
    private var waiting: String?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.configuration.userContentController.add(WeakHandler(self), name: "player")
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
    }

    func load(_ track: Track) {
        // The id goes into a script, so only YouTube's own alphabet may pass.
        guard track.location.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else {
            onEvent?(.failed("This YouTube link is not valid."))
            return
        }
        time = 0
        waiting = track.location
        if ready { startWaiting() } else if !pageRequested { loadPage() }
    }

    func play() { run("player.playVideo()") }
    func pause() { run("player.pauseVideo()"); onEvent?(.playing(false)) }
    func stop() { waiting = nil; run("player.stopVideo()") }
    func seek(to seconds: TimeInterval) { time = seconds; run("player.seekTo(\(seconds), true)") }
    func setRate(_ rate: Float) { run("player.setPlaybackRate(\(rate))") }

    private func run(_ script: String) {
        guard ready else { return }
        webView.evaluateJavaScript(script + "; null")
    }

    private func startWaiting() {
        guard let id = waiting else { return }
        waiting = nil
        run("player.\(Pref.noAutoplay.on ? "cueVideoById" : "loadVideoById")('\(id)')")
    }

    private func loadPage() {
        pageRequested = true
        // YouTube identifies an app by its bundle id, sent as the page's address.
        let origin = "https://" + (Bundle.main.bundleIdentifier ?? "dev.mochyios.app").lowercased()
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body,#p{margin:0;width:100%;height:100%;background:#000;overflow:hidden}</style>
        <div id="p"></div>
        <script>
        var player, send = function (m) { webkit.messageHandlers.player.postMessage(m) };
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('p', { width: '100%', height: '100%',
            playerVars: { playsinline: 1, origin: '\(origin)' },
            events: {
              onReady: function () { send({ ready: true }) },
              onStateChange: function (e) { send({ state: e.data, duration: player.getDuration() }) },
              onError: function (e) { send({ error: e.data }) } } });
          setInterval(function () { if (player.getCurrentTime) send({ time: player.getCurrentTime() }) }, 250);
        }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="send({ error: 0 })"></script>
        """
        webView.loadHTMLString(html, baseURL: URL(string: origin))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Frames inside the page, YouTube's own included, must not be able to steer the app.
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        if body["ready"] != nil {
            ready = true
            startWaiting()
        } else if let seconds = body["time"] as? Double {
            time = seconds
        } else if let code = body["error"] as? Int {
            if code == 0 { forgetPage() }
            onEvent?(.failed(Self.message(for: code)))
        } else if let state = body["state"] as? Int {
            if let duration = body["duration"] as? Double, duration > 0 { onEvent?(.duration(duration)) }
            switch state {
            case 0: onEvent?(.ended)
            case 1: onEvent?(.playing(true))
            // 5 is a video that waits for its play button.
            case 2, 5: onEvent?(.playing(false))
            default: break
            }
        }
    }

    static func message(for code: Int) -> String {
        switch code {
        case 0: "YouTube's player could not be loaded. Check your connection and try again."
        case 100: "This video was removed or is private."
        case 101, 150: "YouTube does not let this video play here. Sign in under Settings › Integrations › YouTube Music, or enable JioSaavn/Monochrome in Modules."
        case 153: "YouTube could not identify this app, so it refused to play."
        default: "YouTube could not play this video (error \(code))."
        }
    }

    /// The next load starts from a fresh page.
    private func forgetPage() {
        ready = false
        pageRequested = false
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        forgetPage()
        onEvent?(.failed("YouTube's player stopped. Play the song again."))
    }

    /// Links in the player, such as the YouTube logo, open outside the app.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame == nil || action.navigationType == .linkActivated else { return .allow }
        if let url = action.request.url, url.scheme == "https" { await UIApplication.shared.open(url) }
        return .cancel
    }
}

/// WebKit keeps its handlers alive, which would keep the source alive too.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var target: YouTubeSource?
    init(_ target: YouTubeSource) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

struct YouTubePlayerView: UIViewRepresentable {
    let source: YouTubeSource
    func makeUIView(context: Context) -> WKWebView { source.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
