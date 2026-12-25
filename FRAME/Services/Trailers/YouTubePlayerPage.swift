import Foundation

/// What the trailer player is doing.
enum TrailerPlayerState: Equatable, Sendable {
    case loading
    case ready
    case playing
    case paused
    case buffering
    case ended
    case failed(TrailerPlaybackError)

    /// Started and not finished: the cinema keeps its lights down.
    var isUnderway: Bool {
        switch self {
        case .playing, .paused, .buffering: true
        default: false
        }
    }
}

/// Why a trailer can't play, in words a viewer can act on.
enum TrailerPlaybackError: Equatable, Sendable {
    /// The video's owner doesn't allow playback outside YouTube.
    case embeddingDisabled
    /// Removed, private or not found.
    case unavailable
    /// No connection, or YouTube didn't answer.
    case network
    /// The video started but couldn't keep playing.
    case playback
    /// YouTube refused the player's identity (its error 153).
    case clientIdentity

    var title: String {
        switch self {
        case .embeddingDisabled: "This trailer only plays on YouTube"
        case .unavailable: "This trailer isn't available"
        case .network: "Can't reach YouTube"
        case .playback: "The trailer stopped playing"
        case .clientIdentity: "YouTube wouldn't load the player"
        }
    }

    var message: String {
        switch self {
        case .embeddingDisabled: "Its owner doesn't allow it to play inside other apps."
        case .unavailable: "It may have been removed or made private on YouTube."
        case .network: "Check your connection and try again."
        case .playback: "Something interrupted playback. Try again."
        case .clientIdentity: "Try again, or watch it on YouTube."
        }
    }

    /// Opening the trailer in YouTube is offered only when it can't play here but would there.
    var offersYouTube: Bool {
        switch self {
        case .embeddingDisabled, .clientIdentity, .playback: true
        case .unavailable, .network: false
        }
    }

    var canRetry: Bool {
        switch self {
        case .network, .playback, .clientIdentity: true
        case .embeddingDisabled, .unavailable: false
        }
    }
}

/// The page that hosts YouTube's official IFrame player inside FRAME.
enum YouTubePlayerPage {
    static let messageHandler = "frameTrailer"

    /// YouTube identifies iOS embeds by the app's lowercase bundle id as an HTTPS origin, sent as
    /// the referrer. Without it YouTube refuses to play (error 153).
    static func clientOrigin(bundleID: String?) -> URL {
        let id = (bundleID ?? "com.framecinema.FRAME").lowercased()
        return URL(string: "https://\(id)") ?? URL(string: "https://com.framecinema.frame")!
    }

    static func html(videoKey: String, origin: URL, autoplay: Bool, autoplayDelay: TimeInterval) -> String? {
        guard let embed = YouTubeEmbed.url(for: videoKey) else { return nil }
        // Percent-encoded for a query value (unreserved characters stay as they are).
        let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let identity = origin.absoluteString.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
        // YouTube's embed address, plus what its IFrame API needs: JS control and the app's identity.
        let source = "\(embed.absoluteString)&enablejsapi=1&rel=0&origin=\(identity)&widget_referrer=\(identity)"
        let delay = Int((max(0, autoplayDelay) * 1000).rounded())
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html, body { margin:0; padding:0; height:100%; overflow:hidden; background:#000; }
        #player { position:absolute; top:0; left:0; width:100%; height:100%; border:0; background:#000; }
        </style>
        </head>
        <body>
        <iframe id="player" src="\(source)" title="YouTube video player"
          allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
          referrerpolicy="strict-origin-when-cross-origin" allowfullscreen></iframe>
        <script>
        function post(message) {
          try { window.webkit.messageHandlers.\(messageHandler).postMessage(message); } catch (e) {}
        }
        var player;
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('player', {
            events: {
              onReady: function () {
                post({ event: 'ready' });
                // The viewer asked for this trailer, so it starts with sound (YouTube would
                // otherwise mute a delayed start and switch captions on).
                if (\(autoplay ? "true" : "false")) { setTimeout(function () { player.unMute(); player.playVideo(); }, \(delay)); }
              },
              onStateChange: function (e) { post({ event: 'state', data: e.data }); },
              onError: function (e) { post({ event: 'error', data: e.data }); }
            }
          });
        }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="post({ event: 'apiFailed' })"></script>
        </body>
        </html>
        """
    }

    /// Reads a message from the page.
    static func state(from message: Any) -> TrailerPlayerState? {
        guard let body = message as? [String: Any], let event = body["event"] as? String else { return nil }
        // Usually a number, but YouTube sometimes sends it as a string.
        let code = (body["data"] as? NSNumber)?.intValue ?? (body["data"] as? String).flatMap { Int($0) }
        switch event {
        case "ready":
            return .ready
        case "apiFailed":
            return .failed(.network)
        case "state":
            switch code {
            case 0: return .ended
            case 1: return .playing
            case 2: return .paused
            case 3: return .buffering
            case -1, 5: return .ready
            default: return nil
            }
        case "error":
            switch code {
            // 101 and 150 are documented; 151 and 152 are undocumented variants YouTube returns for
            // owner-restricted embeds (151 seen live).
            case 101, 150, 151, 152: return .failed(.embeddingDisabled)
            case 100, 2: return .failed(.unavailable)
            case 153: return .failed(.clientIdentity)
            default: return .failed(.playback)
            }
        default:
            return nil
        }
    }
}
