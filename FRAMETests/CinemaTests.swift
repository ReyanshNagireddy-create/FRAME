import AVFoundation
import ComposableArchitecture
import RealityKit
import XCTest
@testable import FRAME

/// The virtual cinema: where a video appears on the screen, and the playback service.
@MainActor
final class CinemaTests: XCTestCase {
    private let room = AuditoriumGeometry.representative

    // MARK: Projection

    func testFlatVideoFillsTheScreenHeightAndIsPillarboxed() {
        let area = CinemaScreen.projectionArea(videoAspect: 16.0 / 9.0, room: room)
        XCTAssertEqual(area.bottom, room.screenBottom, accuracy: 0.0001)
        XCTAssertEqual(area.top, room.screenBottom + room.screenHeight, accuracy: 0.0001)
        XCTAssertEqual(area.aspect, 16.0 / 9.0, accuracy: 0.001, "Never stretched")
        XCTAssertLessThan(area.halfWidth * 2, room.screenWidth, "Dark masking either side, as in a real cinema")
    }

    func testScopeVideoFillsTheWholeScreen() {
        let area = CinemaScreen.projectionArea(videoAspect: room.screenWidth / room.screenHeight, room: room)
        XCTAssertEqual(area.halfWidth * 2, room.screenWidth, accuracy: 0.0001)
        XCTAssertEqual(area.top - area.bottom, room.screenHeight, accuracy: 0.0001)
    }

    func testExtraWideVideoIsLetterboxedAndCentred() {
        let area = CinemaScreen.projectionArea(videoAspect: 2.76, room: room)
        XCTAssertEqual(area.halfWidth * 2, room.screenWidth, accuracy: 0.0001)
        XCTAssertEqual(area.aspect, 2.76, accuracy: 0.001)
        let gapBelow = area.bottom - room.screenBottom
        let gapAbove = room.screenBottom + room.screenHeight - area.top
        XCTAssertEqual(gapBelow, gapAbove, accuracy: 0.0001)
        XCTAssertGreaterThan(gapBelow, 0)
    }

    func testAnUnknownShapeUsesTheWholeScreen() {
        let area = CinemaScreen.projectionArea(videoAspect: .nan, room: room)
        XCTAssertEqual(area.halfWidth * 2, room.screenWidth, accuracy: 0.0001)
    }

    func testTheProjectionFollowsTheScreenCurveJustInFrontOfIt() throws {
        let panel = try XCTUnwrap(CinemaScreen.makePanel(player: AVPlayer(), videoAspect: 16.0 / 9.0, room: room))
        XCTAssertEqual(panel.name, CinemaScreen.panelName)
        XCTAssertTrue(panel.model?.materials.first is VideoMaterial, "The picture is the video itself, on 3D geometry")
        let bounds = panel.visualBounds(relativeTo: nil)
        XCTAssertGreaterThan(bounds.min.z, 0, "In front of the screen surface, so the two never flicker")
        XCTAssertLessThan(bounds.max.z, 1, "Still on the screen wall")
    }

    // MARK: Playback

    func testTheTestReelLoadsWithItsShapeAndLength() async {
        let cinema = CinemaPlaybackService(audioSession: nil)
        await cinema.load(.testReel)
        XCTAssertEqual(cinema.state, .ready)
        XCTAssertTrue(cinema.hasVideo)
        XCTAssertEqual(cinema.videoAspect ?? 0, 16.0 / 9.0, accuracy: 0.01)
        XCTAssertEqual(cinema.duration, 20, accuracy: 0.2)
        XCTAssertEqual(cinema.loadID, 1)
        XCTAssertNotNil(cinema.player.currentItem)
    }

    func testSeekingStaysWithinTheVideo() async {
        let cinema = CinemaPlaybackService(audioSession: nil)
        await cinema.load(.testReel)
        cinema.seek(to: 7.5)
        XCTAssertEqual(cinema.currentTime, 7.5, accuracy: 0.001)
        XCTAssertEqual(cinema.remaining, cinema.duration - 7.5, accuracy: 0.001)
        cinema.seek(to: -3)
        XCTAssertEqual(cinema.currentTime, 0)
        cinema.seek(to: 500)
        XCTAssertEqual(cinema.currentTime, cinema.duration, accuracy: 0.001)
    }

    func testReleasingFreesTheVideo() async {
        let cinema = CinemaPlaybackService(audioSession: nil)
        await cinema.load(.testReel)
        cinema.setMuted(true)
        XCTAssertTrue(cinema.player.isMuted)
        cinema.release()
        XCTAssertEqual(cinema.state, .idle)
        XCTAssertFalse(cinema.hasVideo)
        XCTAssertNil(cinema.player.currentItem, "Leaving the cinema frees the decoder")
    }

    func testAMissingVideoSaysSo() async {
        let cinema = CinemaPlaybackService(audioSession: nil)
        await cinema.load(CinemaSource(origin: .bundled(resource: "no_such_reel", fileExtension: "mp4"), title: "Missing", credit: ""))
        XCTAssertEqual(cinema.failureIssue, .invalidSource)
        XCTAssertEqual(cinema.state, .failed(CinemaTrailerIssue.invalidSource.message))
        XCTAssertFalse(cinema.hasVideo)
    }

    func testTheShowIsOnFromTheDimUntilTheEnd() async {
        let cinema = CinemaPlaybackService(audioSession: nil)
        cinema.beginShow()
        XCTAssertFalse(cinema.isShowing, "Nothing loaded, no show")
        await cinema.load(.testReel)
        XCTAssertFalse(cinema.isShowing, "Loading leaves the house lights up")
        cinema.beginShow()
        XCTAssertTrue(cinema.isShowing, "The lights go down before the picture starts")
        cinema.pause()
        XCTAssertTrue(cinema.isShowing, "Pausing keeps the room dark")
        cinema.release()
        XCTAssertFalse(cinema.isShowing, "Leaving brings the lights up")
    }

    func testFrontSeatsPlayALittleLouderThanBackSeats() {
        let front = CinemaPlaybackService.seatVolume(distanceToScreen: 5)
        let middle = CinemaPlaybackService.seatVolume(distanceToScreen: 12)
        let back = CinemaPlaybackService.seatVolume(distanceToScreen: 22)
        XCTAssertGreaterThan(front, middle)
        XCTAssertGreaterThan(middle, back)
        XCTAssertEqual(middle, 0.9, accuracy: 0.001)
        XCTAssertLessThanOrEqual(front, 1)
        XCTAssertGreaterThanOrEqual(CinemaPlaybackService.seatVolume(distanceToScreen: 400), 0.75, "Never near-silent")
        XCTAssertEqual(CinemaPlaybackService.seatVolume(distanceToScreen: 0), 0.9)
        XCTAssertEqual(CinemaPlaybackService.seatVolume(distanceToScreen: .nan), 0.9)
    }

    // MARK: Lighting

    func testTheScreenSamplerAveragesTheFrame() throws {
        let half = try XCTUnwrap(Self.image(width: 32, height: 18) { x, _ in x < 16 ? (255, 0, 0) : (0, 0, 255) })
        let sample = try XCTUnwrap(ScreenColorSampler.average(of: half))
        XCTAssertEqual(sample.color.x, 0.5, accuracy: 0.02)
        XCTAssertEqual(sample.color.y, 0, accuracy: 0.02)
        XCTAssertEqual(sample.color.z, 0.5, accuracy: 0.02)

        let white = try XCTUnwrap(Self.image(width: 8, height: 8) { _, _ in (255, 255, 255) })
        XCTAssertEqual(try XCTUnwrap(ScreenColorSampler.average(of: white)).luminance, 1, accuracy: 0.01)
        let black = try XCTUnwrap(Self.image(width: 8, height: 8) { _, _ in (0, 0, 0) })
        XCTAssertEqual(try XCTUnwrap(ScreenColorSampler.average(of: black)).luminance, 0, accuracy: 0.01)
    }

    func testTheSpillTintsTheRoomWithoutFloodingIt() {
        let red = CinemaLighting.spillColor(for: SIMD3(0.8, 0.1, 0.1))
        XCTAssertEqual(red.x, 1, accuracy: 0.001, "The picture's strongest channel leads")
        XCTAssertGreaterThan(red.x, red.y)
        XCTAssertGreaterThan(red.y, 0.4, "Softened toward white, never a pure colour")
        let dim = CinemaLighting.spillColor(for: SIMD3(0.08, 0.01, 0.01))
        XCTAssertEqual(dim, red, "Brightness is the level's job, not the tint's")
        let black = CinemaLighting.spillColor(for: .zero)
        XCTAssertTrue(black.x.isFinite && black.y.isFinite && black.z.isFinite)
    }

    func testTheSpillFollowsThePictureOnlyDuringTheShow() {
        XCTAssertEqual(CinemaLighting.spillLevel(showing: false, screenLevel: 1, reactive: true), 0.55)
        let dark = CinemaLighting.spillLevel(showing: true, screenLevel: 0, reactive: true)
        let bright = CinemaLighting.spillLevel(showing: true, screenLevel: 1, reactive: true)
        XCTAssertGreaterThan(dark, 0, "Never fully dark")
        XCTAssertGreaterThan(bright, dark)
        XCTAssertEqual(CinemaLighting.spillLevel(showing: true, screenLevel: 7, reactive: true), bright, "Clamped")
        XCTAssertEqual(
            CinemaLighting.spillLevel(showing: true, screenLevel: 0, reactive: false),
            CinemaLighting.spillLevel(showing: true, screenLevel: 1, reactive: false),
            "With Reduce Motion the room doesn't flicker with the picture"
        )
    }

    func testTheHouseLightsFadeGently() {
        XCTAssertEqual(CinemaLighting.eased(0), 0)
        XCTAssertEqual(CinemaLighting.eased(1), 1)
        XCTAssertEqual(CinemaLighting.eased(0.5), 0.5, accuracy: 0.001)
        XCTAssertLessThan(CinemaLighting.eased(0.1), 0.1, "Starts slowly")
        XCTAssertGreaterThan(CinemaLighting.eased(0.9), 0.9, "Lands softly")
        XCTAssertEqual(CinemaLighting.eased(-2), 0)
        XCTAssertEqual(CinemaLighting.eased(3), 1)
        for level in [CinemaLighting.house, CinemaLighting.wallWash, CinemaLighting.backFill, CinemaLighting.lamps, CinemaLighting.environment] {
            XCTAssertLessThan(level.during, level.before, "Everything dims for the show")
        }
        XCTAssertGreaterThan(CinemaLighting.aisle.during, 0.5, "Aisle lights stay on for safety")
    }

    @MainActor
    func testLightingRebuiltMidShowStartsDimmed() {
        // Rotating rebuilds the 3D view; the house lights mustn't flash up and fade down again.
        XCTAssertEqual(CinemaLighting(root: Entity(), dimmed: true).dim, 1)
        XCTAssertEqual(CinemaLighting(root: Entity(), dimmed: false).dim, 0)
    }

    func testTheRoomStaysVisibleDuringTheShow() {
        // Dark like a cinema, but the seats, walls and ceiling never vanish around the screen.
        XCTAssertGreaterThanOrEqual(CinemaLighting.house.during, 0.2)
        XCTAssertGreaterThanOrEqual(CinemaLighting.wallWash.during, 0.28)
        XCTAssertGreaterThanOrEqual(CinemaLighting.spillLevel(showing: true, screenLevel: 0, reactive: true), 0.5,
                                    "Even a dark scene leaves the nearby seats softly lit")
        XCTAssertGreaterThanOrEqual(CinemaLighting.spillLevel(showing: true, screenLevel: 1, reactive: true), 1.6,
                                    "A bright scene lights the upholstery around you")
    }

    private static func image(width: Int, height: Int, pixel: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b) = pixel(x, y)
                let offset = (y * width + x) * 4
                bytes[offset] = r; bytes[offset + 1] = g; bytes[offset + 2] = b
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    // MARK: The virtual cinema's seat flow

    private var film: CinemaFilm {
        CinemaFilm(id: .tmdb(.movie, 1), name: "Fixture")
    }

    func testTheCinemaOffersFrontMiddleAndBack() {
        let state = VirtualCinemaFeature.State(film: film)
        XCTAssertNil(state.seat, "The viewer chooses a seat before entering")
        XCTAssertEqual(state.quickPicks.map(\.name), ["Front", "Middle", "Back"])
        XCTAssertEqual(state.quickPicks.compactMap { state.map.seat($0.seat)?.row }, ["C", "G", "K"])
        XCTAssertEqual(state.pendingSeatDetails?.row, "G", "The chart starts on a middle seat")
        for pick in state.quickPicks {
            let column = Double(state.map.seat(pick.seat)?.column ?? -1)
            XCTAssertLessThanOrEqual(abs(column - Double(AuditoriumLayout.columnCount - 1) / 2), 0.5, "\(pick.name) sits on the centre line")
        }
    }

    func testChoosingAndChangingSeats() async {
        let store = TestStore(initialState: VirtualCinemaFeature.State(film: film)) { VirtualCinemaFeature() }
        let back = store.state.quickPicks[2].seat
        let front = store.state.quickPicks[0].seat

        await store.send(.seatPicked(back)) { $0.pendingSeat = back }
        await store.send(.sitTapped) {
            $0.seat = back
            $0.cameraResetCount = 1
        }

        await store.send(.changeSeatTapped) { $0.isChangingSeat = true }
        await store.send(.seatPicked(front)) { $0.pendingSeat = front }
        await store.send(.sitTapped) {
            $0.seat = front
            $0.cameraResetCount = 2
            $0.isChangingSeat = false
        }

        // Reopening and cancelling keeps the seat.
        await store.send(.changeSeatTapped) { $0.isChangingSeat = true }
        await store.send(.seatPicked(back)) { $0.pendingSeat = back }
        await store.send(.changeSeatDismissed) { $0.isChangingSeat = false }
        XCTAssertEqual(store.state.seat, front)

        await store.send(.resetCameraTapped) { $0.cameraResetCount = 3 }
        await store.send(.seatPicked("Z99"))
    }

    func testChangingSeatsDoesNotTouchPlayback() async {
        let cinema = CinemaPlaybackService(audioSession: nil)
        await cinema.load(.testReel)
        cinema.seek(to: 6)
        let store = TestStore(initialState: VirtualCinemaFeature.State(film: film)) { VirtualCinemaFeature() }
        await store.send(.sitTapped) {
            $0.seat = $0.pendingSeat
            $0.cameraResetCount = 1
        }
        await store.send(.changeSeatTapped) { $0.isChangingSeat = true }
        let front = store.state.quickPicks[0].seat
        await store.send(.seatPicked(front)) { $0.pendingSeat = front }
        await store.send(.sitTapped) {
            $0.seat = front
            $0.cameraResetCount = 2
            $0.isChangingSeat = false
        }
        XCTAssertEqual(cinema.currentTime, 6, accuracy: 0.001, "Playback lives outside the seat state")
        XCTAssertEqual(cinema.loadID, 1, "The video was never reloaded")
    }

    func testExitingClosesTheCinema() async {
        let dismissed = LockedBox(false)
        let store = TestStore(initialState: VirtualCinemaFeature.State(film: film)) {
            VirtualCinemaFeature()
        } withDependencies: {
            $0.dismiss = DismissEffect { dismissed.value = true }
        }
        await store.send(.exitTapped)
        XCTAssertTrue(dismissed.value)
    }

    func testTimesReadLikeAPlayer() {
        XCTAssertEqual(CinemaPlaybackService.timeText(0), "0:00")
        XCTAssertEqual(CinemaPlaybackService.timeText(65.9), "1:05")
        XCTAssertEqual(CinemaPlaybackService.timeText(.nan), "0:00")
    }
}

/// FRAME's own test reel (every frame and sound generated by `tools/cinema-sample`). It ships in
/// the test bundle only: the app plays real trailers in YouTube's player.
extension CinemaSource {
    static var testReel: CinemaSource {
        CinemaSource(
            origin: .authorizedURL(Bundle(for: CinemaTests.self).url(forResource: "frame_test_reel", withExtension: "mp4")!),
            title: "FRAME test reel",
            credit: "Sample footage made by FRAME."
        )
    }
}
