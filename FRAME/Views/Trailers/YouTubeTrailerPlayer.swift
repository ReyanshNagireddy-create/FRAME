import AVFoundation
import SwiftUI
import UIKit
import WebKit

/// YouTube's official embedded player (IFrame Player API) in a web view, with YouTube's own
/// controls, inline and fullscreen playback, and the app's client identity so YouTube accepts it.
///
/// FRAME never downloads or extracts the video: it shows YouTube's player, unaltered.
struct YouTubeTrailerPlayer: UIViewRepresentable {
    /// The YouTube video id.
    let videoKey: String
    /// Start once the player is ready. Only used after the viewer asked for a trailer.
    var autoplay = true
    var autoplayDelay: TimeInterval = 0
    /// Change to load the video again (Try Again).
    var reloadToken = 0
    var onStateChange: @MainActor (TrailerPlayerState) -> Void = { _ in }

    static let clientOrigin = YouTubePlayerPage.clientOrigin(bundleID: Bundle.main.bundleIdentifier)
    /// How long to wait for YouTube's player before calling it a network problem.
    static let readyTimeout: Duration = .seconds(20)

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        // The viewer already chose to watch: no second tap needed.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.userContentController.add(WeakScriptHandler(context.coordinator), name: YouTubePlayerPage.messageHandler)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.accessibilityLabel = "YouTube trailer player"
        context.coordinator.load(into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        // SwiftUI updates often; the player reloads only for a different video or a retry.
        if context.coordinator.loadedKey != videoKey || context.coordinator.loadedToken != reloadToken {
            context.coordinator.load(into: webView)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.tearDown(webView)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: YouTubeTrailerPlayer
        private(set) var loadedKey: String?
        private(set) var loadedToken: Int?
        private var readyTimer: Task<Void, Never>?
        private var isReady = false

        init(parent: YouTubeTrailerPlayer) {
            self.parent = parent
        }

        func load(into webView: WKWebView) {
            loadedKey = parent.videoKey
            loadedToken = parent.reloadToken
            isReady = false
            readyTimer?.cancel()
            guard let html = YouTubePlayerPage.html(
                videoKey: parent.videoKey, origin: YouTubeTrailerPlayer.clientOrigin,
                autoplay: parent.autoplay, autoplayDelay: parent.autoplayDelay
            ) else {
                report(.failed(.unavailable))
                return
            }
            TrailerAudio.activate()
            report(.loading)
            // The base URL makes the app's identity the page's origin and the embed's referrer.
            webView.loadHTMLString(html, baseURL: YouTubeTrailerPlayer.clientOrigin)
            readyTimer = Task { [weak self] in
                try? await Task.sleep(for: YouTubeTrailerPlayer.readyTimeout)
                guard let self, !Task.isCancelled, !self.isReady else { return }
                self.report(.failed(.network))
            }
        }

        func tearDown(_ webView: WKWebView) {
            readyTimer?.cancel()
            webView.evaluateJavaScript("if (window.player && player.stopVideo) { player.stopVideo(); }")
            webView.pauseAllMediaPlayback()
            webView.stopLoading()
            webView.configuration.userContentController.removeScriptMessageHandler(forName: YouTubePlayerPage.messageHandler)
            webView.loadHTMLString("", baseURL: nil)
            TrailerAudio.deactivate()
        }

        private func report(_ state: TrailerPlayerState) {
            if case .failed = state { readyTimer?.cancel() }
            parent.onStateChange(state)
        }

        // MARK: Messages from YouTube's player

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let state = YouTubePlayerPage.state(from: message.body) else { return }
            if state != .loading {
                isReady = true
                readyTimer?.cancel()
            }
            report(state)
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        private func fail(_ error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            report(.failed(.network))
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.allow) }
            // YouTube's player loads inside its frame; the page itself loads once.
            let isPlayerPage = url.host == YouTubeTrailerPlayer.clientOrigin.host || url.scheme == "about"
            if action.targetFrame?.isMainFrame == false || isPlayerPage {
                return decisionHandler(.allow)
            }
            // Anything else (the YouTube logo, "Watch on YouTube") opens outside FRAME, as YouTube intends.
            if ["http", "https"].contains(url.scheme ?? "") { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { UIApplication.shared.open(url) }
            return nil
        }
    }
}

/// Lets the web view hold its message handler without keeping the coordinator alive.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// Trailer sound plays like a video app's: even with the ring switch on silent.
enum TrailerAudio {
    static func activate() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
