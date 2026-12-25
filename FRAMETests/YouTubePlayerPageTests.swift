import XCTest

@testable import FRAME

final class YouTubePlayerPageTests: XCTestCase {
    private let origin = URL(string: "https://com.framecinema.frame")!

    func testTheClientOriginIsTheLowercaseBundleID() {
        XCTAssertEqual(YouTubePlayerPage.clientOrigin(bundleID: "com.FrameCinema.FRAME").absoluteString, "https://com.framecinema.frame")
        XCTAssertEqual(YouTubePlayerPage.clientOrigin(bundleID: nil).absoluteString, "https://com.framecinema.frame")
    }

    func testThePageUsesYouTubesOfficialEmbedAndIdentifiesTheApp() throws {
        let html = try XCTUnwrap(YouTubePlayerPage.html(videoKey: "dQw4w9WgXcQ", origin: origin, autoplay: true, autoplayDelay: 2))
        XCTAssertTrue(html.contains("src=\"https://www.youtube.com/embed/dQw4w9WgXcQ?playsinline=1&"), "The official embed address")
        XCTAssertTrue(html.contains("enablejsapi=1"))
        XCTAssertTrue(html.contains("origin=https%3A%2F%2Fcom.framecinema.frame"), "Client identity, against error 153")
        XCTAssertTrue(html.contains("widget_referrer=https%3A%2F%2Fcom.framecinema.frame"))
        XCTAssertTrue(html.contains("https://www.youtube.com/iframe_api"), "YouTube's own IFrame Player API")
        XCTAssertTrue(html.contains("referrerpolicy=\"strict-origin-when-cross-origin\""))
        XCTAssertTrue(html.contains("allowfullscreen"))
        XCTAssertTrue(html.contains("background:#000"), "Black while loading")
        XCTAssertTrue(html.contains("2000"), "Autoplay waits for the lights to dim")
        XCTAssertTrue(html.contains("player.unMute(); player.playVideo();"), "A delayed start still has sound")
        XCTAssertFalse(html.contains("controls=0"), "YouTube's controls stay")
    }

    func testABadKeyNeverReachesThePage() {
        XCTAssertNil(YouTubePlayerPage.html(videoKey: "\"><script>", origin: origin, autoplay: false, autoplayDelay: 0))
        XCTAssertNil(YouTubePlayerPage.html(videoKey: "", origin: origin, autoplay: false, autoplayDelay: 0))
    }

    func testPlayerMessagesBecomeStates() {
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "ready"]), .ready)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "state", "data": 1]), .playing)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "state", "data": 2]), .paused)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "state", "data": 3]), .buffering)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "state", "data": 0]), .ended)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "state", "data": 5]), .ready)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 150]), .failed(.embeddingDisabled))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 101]), .failed(.embeddingDisabled))
        // Undocumented siblings of 150 that YouTube returns for owner-restricted embeds (seen live: 151).
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 151]), .failed(.embeddingDisabled))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 152]), .failed(.embeddingDisabled))
        // YouTube sometimes sends the code as a string.
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "state", "data": "-1"]), .ready)
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": "150"]), .failed(.embeddingDisabled))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 100]), .failed(.unavailable))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 2]), .failed(.unavailable))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 5]), .failed(.playback))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "error", "data": 153]), .failed(.clientIdentity))
        XCTAssertEqual(YouTubePlayerPage.state(from: ["event": "apiFailed"]), .failed(.network))
        XCTAssertNil(YouTubePlayerPage.state(from: "garbage"))
        XCTAssertNil(YouTubePlayerPage.state(from: ["event": "state", "data": 42]))
    }

    func testErrorsSayWhatToDo() {
        XCTAssertTrue(TrailerPlaybackError.embeddingDisabled.offersYouTube, "Only when it can't play here")
        XCTAssertFalse(TrailerPlaybackError.embeddingDisabled.canRetry)
        XCTAssertTrue(TrailerPlaybackError.network.canRetry)
        XCTAssertFalse(TrailerPlaybackError.network.offersYouTube)
        XCTAssertFalse(TrailerPlaybackError.unavailable.offersYouTube, "A removed video won't play on YouTube either")
        for error in [TrailerPlaybackError.embeddingDisabled, .unavailable, .network, .playback, .clientIdentity] {
            XCTAssertFalse(error.title.isEmpty)
            XCTAssertFalse(error.message.isEmpty)
        }
    }
}
