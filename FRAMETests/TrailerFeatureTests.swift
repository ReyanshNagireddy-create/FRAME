import ComposableArchitecture
import XCTest

@testable import FRAME

@MainActor
final class TrailerFeatureTests: XCTestCase {
    private func trailer(_ key: String, name: String) -> Trailer {
        Trailer(
            id: "id-\(key)", name: name, kind: "Trailer", url: URL(string: "https://www.youtube.com/watch?v=\(key)")!,
            thumbnailURL: nil, isOfficial: true, youtubeKey: key, language: "en", publishedAt: nil
        )
    }

    private func detailState(trailers: [Trailer]) -> TitleDetailFeature.State {
        let film = Title(id: .tmdb(.movie, 7), name: "Fixture", artwork: .generated(seed: "7"))
        var state = TitleDetailFeature.State(title: film)
        state.details = TitleDetails(
            title: film, tagline: nil, status: nil, certification: nil, cast: [], crew: [], creators: [],
            trailers: trailers, seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil,
            similar: [], recommendations: [], countries: [], spokenLanguages: []
        )
        return state
    }

    func testPlayTrailerOpensTheBestTrailerInsideFRAME() async {
        let opened = LockedBox<[URL]>([])
        let main = trailer("mainTrailer", name: "Official Trailer"), teaser = trailer("teaserVideo", name: "Teaser")
        let store = TestStore(initialState: detailState(trailers: [main, teaser])) { TitleDetailFeature() } withDependencies: {
            $0.openURL = OpenURLEffect { opened.value.append($0); return true }
        }
        store.exhaustivity = .off
        await store.send(.playTrailerTapped)
        XCTAssertEqual(store.state.trailerPlayer?.selected, main)
        XCTAssertEqual(store.state.trailerPlayer?.trailers, [main, teaser])
        XCTAssertEqual(store.state.trailerPlayer?.filmName, "Fixture")
        XCTAssertTrue(opened.value.isEmpty, "No trip to YouTube")
    }

    func testTappingATrailerCardPlaysThatTrailer() async {
        let main = trailer("mainTrailer", name: "Official Trailer"), teaser = trailer("teaserVideo", name: "Teaser")
        let store = TestStore(initialState: detailState(trailers: [main, teaser])) { TitleDetailFeature() }
        store.exhaustivity = .off
        await store.send(.trailerTapped(teaser.id))
        XCTAssertEqual(store.state.trailerPlayer?.selected, teaser)
    }

    func testNoTrailerNoPlayer() async {
        let store = TestStore(initialState: detailState(trailers: [])) { TitleDetailFeature() }
        store.exhaustivity = .off
        await store.send(.playTrailerTapped)
        XCTAssertNil(store.state.trailerPlayer)
    }

    private func playerStore(opened: LockedBox<[URL]> = LockedBox([]), dismissed: LockedBox<Int> = LockedBox(0)) -> TestStoreOf<TrailerPlayerFeature> {
        let main = trailer("mainTrailer", name: "Official Trailer"), teaser = trailer("teaserVideo", name: "Teaser")
        let store = TestStore(initialState: TrailerPlayerFeature.State(filmName: "Fixture", trailers: [main, teaser], selectedID: main.id)) {
            TrailerPlayerFeature()
        } withDependencies: {
            $0.openURL = OpenURLEffect { opened.value.append($0); return true }
            $0.dismiss = DismissEffect { dismissed.value += 1 }
        }
        store.exhaustivity = .off
        return store
    }

    func testSwitchingTrailersLoadsTheOtherOne() async {
        let store = playerStore()
        await store.send(.playerStateChanged(.playing))
        await store.send(.trailerSelected("id-teaserVideo"))
        XCTAssertEqual(store.state.selected?.youtubeKey, "teaserVideo")
        XCTAssertEqual(store.state.playerState, .loading)
        await store.send(.trailerSelected("unknown"))
        XCTAssertEqual(store.state.selected?.youtubeKey, "teaserVideo", "Unknown ids are ignored")
    }

    func testTryAgainReloadsThePlayer() async {
        let store = playerStore()
        await store.send(.playerStateChanged(.failed(.network)))
        await store.send(.retryTapped)
        XCTAssertEqual(store.state.reloadToken, 1)
        XCTAssertEqual(store.state.playerState, .loading)
    }

    func testYouTubeIsOnlyAFallback() async {
        let opened = LockedBox<[URL]>([])
        let store = playerStore(opened: opened)
        await store.send(.playerStateChanged(.playing))
        await store.send(.watchOnYouTubeTapped)
        XCTAssertTrue(opened.value.isEmpty, "Playing fine: stay in FRAME")
        await store.send(.playerStateChanged(.failed(.embeddingDisabled)))
        await store.send(.watchOnYouTubeTapped)
        await store.finish()
        XCTAssertEqual(opened.value, [URL(string: "https://www.youtube.com/watch?v=mainTrailer")!])
    }

    func testClosingDismissesThePlayer() async {
        let dismissed = LockedBox(0)
        let store = playerStore(dismissed: dismissed)
        await store.send(.closeTapped)
        await store.finish()
        XCTAssertEqual(dismissed.value, 1)
    }
}
