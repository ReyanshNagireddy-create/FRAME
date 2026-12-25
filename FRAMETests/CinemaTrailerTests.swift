import ComposableArchitecture
import CoreGraphics
import simd
import XCTest

@testable import FRAME

@MainActor
final class CinemaTrailerTests: XCTestCase {
    // MARK: Projection

    private func camera(at position: SIMD3<Float>) -> simd_float4x4 {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(position, 1)
        return transform
    }

    func testPointsProjectThroughAHorizontalFieldOfView() throws {
        let viewport = CGSize(width: 400, height: 200)
        let eye = camera(at: SIMD3(0, 0, 10))
        let center = try XCTUnwrap(CinemaScreenProjection.project(.zero, camera: eye, horizontalFieldOfView: 90, viewport: viewport))
        XCTAssertEqual(center.x, 200, accuracy: 0.01)
        XCTAssertEqual(center.y, 100, accuracy: 0.01)
        let rightEdge = try XCTUnwrap(CinemaScreenProjection.project(SIMD3(10, 0, 0), camera: eye, horizontalFieldOfView: 90, viewport: viewport))
        XCTAssertEqual(rightEdge.x, 400, accuracy: 0.01, "90° across: the edge of view at 10 m is 10 m to the side")
        let topEdge = try XCTUnwrap(CinemaScreenProjection.project(SIMD3(0, 5, 0), camera: eye, horizontalFieldOfView: 90, viewport: viewport))
        XCTAssertEqual(topEdge.y, 0, accuracy: 0.01, "A 2:1 view sees half as far vertically")
        XCTAssertNil(CinemaScreenProjection.project(SIMD3(0, 0, 20), camera: eye, horizontalFieldOfView: 90, viewport: viewport), "Behind the camera")
    }

    func testTheScreenCornersFollowItsCurve() {
        let area = CinemaScreen.Area(halfWidth: 4, bottom: 1.4, top: 6.9)
        let corners = CinemaScreenProjection.corners(of: area, curveRadius: 40, standoff: 0.012)
        XCTAssertEqual(corners.count, 4)
        XCTAssertEqual(corners[0], SIMD3(-4, 6.9, 40 - (1600 - 16 as Float).squareRoot() + 0.012))
        XCTAssertEqual(corners[2].y, 1.4)
        XCTAssertEqual(corners[1].x, 4)
    }

    func testTheInscribedRectKeepsTheVideoShape() throws {
        let square = [CGPoint(x: 0, y: 0), CGPoint(x: 320, y: 0), CGPoint(x: 320, y: 180), CGPoint(x: 0, y: 180)]
        let exact = try XCTUnwrap(CinemaScreenProjection.inscribedRect(in: square, aspect: 16 / 9))
        XCTAssertEqual(exact.width, 320, accuracy: 0.01)
        XCTAssertEqual(exact.height, 180, accuracy: 0.01)
        // Seen from the side, the near edge looks taller: the player sits inside, undistorted.
        let trapezoid = [CGPoint(x: 0, y: 0), CGPoint(x: 320, y: 20), CGPoint(x: 320, y: 160), CGPoint(x: 0, y: 180)]
        let inside = try XCTUnwrap(CinemaScreenProjection.inscribedRect(in: trapezoid, aspect: 16 / 9))
        XCTAssertEqual(inside.width / inside.height, 16 / 9, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(inside.minY, 20)
        XCTAssertLessThanOrEqual(inside.maxY, 160)
        XCTAssertNil(CinemaScreenProjection.inscribedRect(in: [], aspect: 16 / 9))
    }

    // MARK: Player layout

    // MARK: Trailer sources in the cinema

    private var film: CinemaFilm {
        CinemaFilm(id: .tmdb(.movie, 15), name: "Citizen Kane", year: 1941)
    }

    private nonisolated static func direct(_ name: String, kind: DirectTrailer.Kind = .theatrical) -> DirectTrailer {
        DirectTrailer(
            url: URL(string: "https://upload.wikimedia.org/\(name).mov")!, title: name, kind: kind,
            provider: "Wikimedia Commons", license: "Public domain", credit: nil, pageURL: nil
        )
    }

    private nonisolated static let verified = WatchLink(url: URL(string: "https://www.youtube.com/watch?v=zyv19bg0scg")!, isVerified: true)

    private func store(
        resolution: TrailerResolution? = nil,
        failure: CinemaTrailerIssue? = nil,
        opened: LockedBox<[URL]> = LockedBox([]),
        unplayable: LockedBox<[URL]> = LockedBox([]),
        dismissed: LockedBox<Int> = LockedBox(0)
    ) -> TestStoreOf<VirtualCinemaFeature> {
        let store = TestStore(initialState: VirtualCinemaFeature.State(film: film)) { VirtualCinemaFeature() } withDependencies: {
            $0.trailerSourceResolver.resolve = { _ in
                if let failure { throw failure }
                return resolution!
            }
            $0.trailerSourceResolver.markUnplayable = { url, _ in unplayable.value.append(url) }
            $0.openURL = OpenURLEffect { opened.value.append($0); return true }
            $0.dismiss = DismissEffect { dismissed.value += 1 }
        }
        store.exhaustivity = .off
        return store
    }

    func testTheCinemaProjectsTheFilmsBestDirectTrailer() async {
        let store = store(resolution: TrailerResolution(direct: [Self.direct("main"), Self.direct("teaser", kind: .teaser)], watch: Self.verified))
        await store.send(.task)
        await store.receive(\.resolved)
        XCTAssertEqual(store.state.screen, .projecting(Self.direct("main")))
        XCTAssertEqual(store.state.projectedVideo?.url, Self.direct("main").url)
        XCTAssertEqual(store.state.projectedVideo?.credit, "Wikimedia Commons · Public domain")
    }

    func testTheCinemaAsksForThisFilmsTrailerByItsTMDBID() async {
        let asked = LockedBox<[CinemaFilm]>([])
        let store = TestStore(initialState: VirtualCinemaFeature.State(film: film)) { VirtualCinemaFeature() } withDependencies: {
            $0.trailerSourceResolver.resolve = { film in
                asked.value.append(film)
                return TrailerResolution(direct: [Self.direct("main")], watch: Self.verified)
            }
        }
        store.exhaustivity = .off
        XCTAssertEqual(store.state.screen, .finding, "The screen starts on \"Finding trailer for…\"")
        await store.send(.task)
        await store.receive(\.resolved)
        XCTAssertEqual(asked.value.map(\.id), [.tmdb(.movie, 15)])
        XCTAssertEqual(asked.value.first?.name, "Citizen Kane")
        XCTAssertEqual(store.state.projectedVideo?.url, Self.direct("main").url, "That trailer goes on the screen")
    }

    func testAYouTubeOnlyFilmStaysInTheCinemaWithAnUnavailableScreen() async {
        let opened = LockedBox<[URL]>([])
        let store = store(resolution: TrailerResolution(direct: [], watch: Self.verified), opened: opened)
        await store.send(.task)
        await store.receive(\.resolved)
        XCTAssertEqual(store.state.screen, .unavailable(.immersiveUnavailable))
        XCTAssertNil(store.state.projectedVideo)
        XCTAssertEqual(store.state.watchLink, Self.verified)
        XCTAssertTrue(opened.value.isEmpty, "Never sent to YouTube automatically")
        await store.send(.watchOnYouTubeTapped)
        await store.finish()
        XCTAssertEqual(opened.value, [Self.verified.url])
    }

    func testWithoutAnyTrailerTheLinkIsASearch() async {
        let search = WatchLink.search(title: "Citizen Kane", year: 1941)
        let store = store(resolution: TrailerResolution(direct: [], watch: search))
        await store.send(.task)
        await store.receive(\.resolved)
        XCTAssertEqual(store.state.screen, .unavailable(.noMetadata))
        XCTAssertEqual(store.state.watchLink?.isVerified, false)
    }

    func testABrokenDirectTrailerFallsBackToTheNextOneOfTheSameFilm() async {
        let unplayable = LockedBox<[URL]>([])
        let store = store(resolution: TrailerResolution(direct: [Self.direct("main"), Self.direct("alt", kind: .alternate)], watch: Self.verified), unplayable: unplayable)
        await store.send(.task)
        await store.receive(\.resolved)
        await store.send(.projectionFailed(.removed))
        XCTAssertEqual(store.state.screen, .projecting(Self.direct("alt", kind: .alternate)))
        await store.send(.projectionFailed(.unsupportedFormat))
        XCTAssertEqual(store.state.screen, .unavailable(.unsupportedFormat), "Out of trailers: say why, offer YouTube")
        await store.finish()
        XCTAssertEqual(unplayable.value, [Self.direct("main").url, Self.direct("alt", kind: .alternate).url], "Not offered again")
    }

    func testANetworkFailureOffersRetryWithoutSkippingTheTrailer() async {
        let store = store(resolution: TrailerResolution(direct: [Self.direct("main"), Self.direct("alt", kind: .alternate)], watch: Self.verified))
        await store.send(.task)
        await store.receive(\.resolved)
        await store.send(.projectionFailed(.offline))
        XCTAssertEqual(store.state.screen, .unavailable(.offline))
        let attempt = store.state.loadAttempt
        await store.send(.retryTapped)
        XCTAssertEqual(store.state.screen, .projecting(Self.direct("main")), "The same trailer, tried again")
        XCTAssertEqual(store.state.loadAttempt, attempt + 1)
    }

    func testALookupFailureCanBeRetried() async {
        let store = store(failure: .temporaryNetwork)
        await store.send(.task)
        await store.receive(\.resolveFailed)
        XCTAssertEqual(store.state.screen, .unavailable(.temporaryNetwork))
        await store.send(.retryTapped)
        XCTAssertEqual(store.state.screen, .finding)
        await store.receive(\.resolveFailed)
    }

    func testReturnToMovieLeavesTheCinema() async {
        let dismissed = LockedBox(0)
        let store = store(resolution: TrailerResolution(direct: [], watch: Self.verified), dismissed: dismissed)
        await store.send(.returnToMovieTapped)
        await store.finish()
        XCTAssertEqual(dismissed.value, 1)
    }

    func testChangingSeatsNeverRestartsTheTrailer() async {
        let store = store(resolution: TrailerResolution(direct: [Self.direct("main")], watch: Self.verified))
        await store.send(.task)
        await store.receive(\.resolved)
        let attempt = store.state.loadAttempt
        await store.send(.seatPicked(store.state.quickPicks[0].seat))
        await store.send(.sitTapped)
        XCTAssertEqual(store.state.screen, .projecting(Self.direct("main")))
        XCTAssertEqual(store.state.loadAttempt, attempt)
    }

    func testPickingAnotherDirectTrailerProjectsIt() async {
        let store = store(resolution: TrailerResolution(direct: [Self.direct("main"), Self.direct("teaser", kind: .teaser)], watch: Self.verified))
        await store.send(.task)
        await store.receive(\.resolved)
        await store.send(.directTrailerPicked(1))
        XCTAssertEqual(store.state.screen, .projecting(Self.direct("teaser", kind: .teaser)))
    }
}
