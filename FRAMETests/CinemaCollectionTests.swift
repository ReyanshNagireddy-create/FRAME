import ComposableArchitecture
import XCTest
@testable import FRAME

/// The Cinema Collection: films whose official trailer is confirmed to play on the 3D screen, and
/// how the movie page decides what to offer.
@MainActor
final class CinemaCollectionTests: XCTestCase {
    // MARK: Candidates

    func testCandidatesAreFilmsWithATrailerOnWikidataInSearchOrder() async throws {
        let get: @Sendable (URL) async throws -> Data = { url in
            if url.absoluteString.contains("list=search") {
                XCTAssertTrue(url.absoluteString.contains("haswbstatement"), "A structured query, not a text search")
                return Data(#"{"query":{"search":[{"title":"Q2"},{"title":"Q1"},{"title":"Q3"}]}}"#.utf8)
            }
            return Data(#"""
            {"entities":{
              "Q1":{"claims":{"P4947":[{"mainsnak":{"datavalue":{"value":"289"}}}],"P10":[{"mainsnak":{"datavalue":{"value":"a.webm"}},"qualifiers":{"P3831":[{"datavalue":{"value":{"id":"Q622550"}}}]}}]}},
              "Q2":{"claims":{"P4947":[{"mainsnak":{"datavalue":{"value":"15"}}}],"P10":[{"mainsnak":{"datavalue":{"value":"b.webm"}},"qualifiers":{"P3831":[{"datavalue":{"value":{"id":"Q622550"}}}]}}]}},
              "Q3":{"claims":{"P4947":[{"mainsnak":{"datavalue":{"value":"10331"}}}],"P10":[{"mainsnak":{"datavalue":{"value":"full.webm"}},"qualifiers":{"P3831":[{"datavalue":{"value":{"id":"Q89347362"}}}]}}]}}
            }}
            """#.utf8)
        }
        let ids = try await WikidataTrailerCandidates(get: get).candidates(limit: 10)
        XCTAssertEqual(ids, [.tmdb(.movie, 15), .tmdb(.movie, 289)], "Search order kept; a film with only a full-length video isn't a candidate")
    }

    // MARK: Collection

    private nonisolated static func title(_ id: Int, _ name: String) -> Title {
        Title(id: .tmdb(.movie, id), name: name, artwork: .generated(seed: "\(id)"))
    }

    private nonisolated static func details(_ title: Title) -> TitleDetails {
        TitleDetails(
            title: title, tagline: nil, status: nil, certification: nil, cast: [], crew: [], creators: [],
            trailers: [], seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil,
            similar: [], recommendations: [], countries: [], spokenLanguages: []
        )
    }

    private nonisolated static let watch = WatchLink.search(title: "x", year: nil)
    private nonisolated static func direct(_ name: String) -> DirectTrailer {
        DirectTrailer(url: URL(string: "https://example.org/\(name).mov")!, title: name, kind: .theatrical, provider: "Test", license: "Public domain", credit: nil, pageURL: nil)
    }

    private struct FakeCandidates: CinemaCandidateSource {
        let ids: [MediaID]
        let asked: LockedBox<Int>
        func candidates(limit: Int) async throws -> [MediaID] {
            asked.value += 1
            return Array(ids.prefix(limit))
        }
    }

    private func collection(
        candidates: [MediaID], withTrailers: Set<String>, unplayable: Set<String> = [],
        store: CinemaCollectionStore, asked: LockedBox<Int> = LockedBox(0)
    ) -> CinemaCollectionClient {
        let titles = [Self.title(15, "Citizen Kane"), Self.title(289, "Casablanca"), Self.title(157336, "Interstellar")]
        let resolver = TrailerSourceResolver(
            resolve: { film in
                let name = film.name
                return TrailerResolution(direct: withTrailers.contains(name) ? [Self.direct(name)] : [], watch: Self.watch)
            },
            markUnplayable: { _, _ in }
        )
        return .live(
            candidates: [FakeCandidates(ids: candidates, asked: asked)],
            details: { id in Self.details(titles.first { $0.id == id }!) },
            resolver: resolver,
            isPlayable: { url in !unplayable.contains(where: { url.absoluteString.contains($0) }) },
            store: store,
            pause: { }
        )
    }

    func testOnlyFilmsWithAConfirmedPlayableTrailerJoin() async {
        let store = CinemaCollectionStore(fileURL: nil)
        let client = collection(
            candidates: [.tmdb(.movie, 15), .tmdb(.movie, 289), .tmdb(.movie, 157336)],
            withTrailers: ["Citizen Kane", "Casablanca"], unplayable: ["Casablanca"], store: store
        )
        let titles = await client.refresh()
        XCTAssertEqual(titles.map(\.name), ["Citizen Kane"], "Interstellar has no direct trailer; Casablanca's didn't open")
        let cached = await client.cached()
        XCTAssertEqual(cached.map(\.name), ["Citizen Kane"])
    }

    func testAFreshCollectionIsNotRebuilt() async {
        let asked = LockedBox(0)
        let store = CinemaCollectionStore(fileURL: nil)
        let client = collection(candidates: [.tmdb(.movie, 15)], withTrailers: ["Citizen Kane"], store: store, asked: asked)
        _ = await client.refresh()
        _ = await client.refresh()
        XCTAssertEqual(asked.value, 1)
    }

    func testTheCollectionIsRebuiltWhenStaleAndSurvivesRelaunch() async throws {
        let file = FileManager.default.temporaryDirectory.appending(component: "cinema-collection-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let start = Date(timeIntervalSince1970: 2_000_000)
        let asked = LockedBox(0)
        let first = collection(candidates: [.tmdb(.movie, 15)], withTrailers: ["Citizen Kane"], store: CinemaCollectionStore(fileURL: file, now: { start }), asked: asked)
        _ = await first.refresh()

        let relaunched = collection(candidates: [.tmdb(.movie, 15)], withTrailers: ["Citizen Kane"], store: CinemaCollectionStore(fileURL: file, now: { start.addingTimeInterval(60) }), asked: asked)
        let cached = await relaunched.cached()
        XCTAssertEqual(cached.map(\.name), ["Citizen Kane"])
        _ = await relaunched.refresh()
        XCTAssertEqual(asked.value, 1, "Still fresh after relaunch")

        let later = collection(candidates: [.tmdb(.movie, 289)], withTrailers: ["Casablanca"], store: CinemaCollectionStore(fileURL: file, now: { start.addingTimeInterval(CinemaCollectionStore.lifetime + 1) }), asked: asked)
        let rebuilt = await later.refresh()
        XCTAssertEqual(asked.value, 2)
        XCTAssertEqual(rebuilt.map(\.name), ["Casablanca"], "Rebuilt from what's confirmed now")
    }

    func testAFilmConfirmedOnItsPageJoins() async {
        let store = CinemaCollectionStore(fileURL: nil)
        let client = collection(candidates: [], withTrailers: [], store: store)
        await client.record(Self.title(244, "King Kong"))
        await client.record(Self.title(244, "King Kong"))
        let cached = await client.cached()
        XCTAssertEqual(cached.map(\.name), ["King Kong"], "Once")
    }

    // MARK: The check

    private func check(_ resolution: TrailerResolution?, unplayable: Set<String> = [], opened: LockedBox<[String]> = LockedBox([])) -> CinemaCheck {
        .live(
            resolve: { _ in
                guard let resolution else { throw CinemaTrailerIssue.offline }
                return resolution
            },
            isPlayable: { url in
                opened.value.append(url.lastPathComponent)
                return !unplayable.contains(where: { url.absoluteString.contains($0) })
            }
        )
    }

    private let kane = CinemaFilm(id: .tmdb(.movie, 15), name: "Citizen Kane", year: 1941)

    func testTheCinemaNeedsATrailerThatWasOpenedAndPlays() async {
        let playable = await check(TrailerResolution(direct: [Self.direct("kane")], watch: Self.watch)).isAvailable(kane)
        XCTAssertTrue(playable)

        let broken = await check(TrailerResolution(direct: [Self.direct("kane")], watch: Self.watch), unplayable: ["kane"]).isAvailable(kane)
        XCTAssertFalse(broken, "Listed, but it doesn't open")

        let second = await check(TrailerResolution(direct: [Self.direct("kane"), Self.direct("teaser")], watch: Self.watch), unplayable: ["kane"]).isAvailable(kane)
        XCTAssertTrue(second, "The film's next trailer counts")
    }

    func testTheCinemaIsNotOfferedForYouTubeOnlyOrUnknownFilms() async {
        let verified = WatchLink(url: URL(string: "https://www.youtube.com/watch?v=zyv19bg0scg")!, isVerified: true)
        let opened = LockedBox<[String]>([])
        let youTube = await check(TrailerResolution(direct: [], watch: verified), opened: opened).isAvailable(kane)
        XCTAssertFalse(youTube)
        XCTAssertTrue(opened.value.isEmpty)
        let offline = await check(nil).isAvailable(kane)
        XCTAssertFalse(offline, "A check that couldn't finish isn't a yes")
    }

    // MARK: Movie page

    private func detailStore(_ title: Title? = nil, available: Bool, recorded: LockedBox<[Title]> = LockedBox([])) -> TestStoreOf<TitleDetailFeature> {
        let film = title ?? Self.title(15, "Citizen Kane")
        let store = TestStore(initialState: TitleDetailFeature.State(title: film)) { TitleDetailFeature() } withDependencies: {
            $0.cinemaCheck.isAvailable = { _ in available }
            $0.cinemaCollection.record = { recorded.value.append($0) }
        }
        store.exhaustivity = .off
        return store
    }

    func testAFilmWithAVerifiedTrailerOffersTheCinema() async {
        let recorded = LockedBox<[Title]>([])
        let store = detailStore(available: true, recorded: recorded)
        XCTAssertFalse(store.state.isCinemaAvailable, "Nothing is offered before the check")
        await store.send(.cinemaCheckTask)
        await store.receive(\.cinemaChecked)
        XCTAssertTrue(store.state.isCinemaAvailable)
        await store.finish()
        XCTAssertEqual(recorded.value.map(\.name), ["Citizen Kane"], "Joins the Cinema Collection")
        await store.send(.cinemaButtonTapped)
        XCTAssertEqual(store.state.cinema?.film, kane.withoutYear)
    }

    func testEveryOtherFilmHasNoCinema() async {
        let recorded = LockedBox<[Title]>([])
        let store = detailStore(available: false, recorded: recorded)
        await store.send(.cinemaCheckTask)
        await store.receive(\.cinemaChecked)
        XCTAssertFalse(store.state.isCinemaAvailable)
        await store.send(.cinemaButtonTapped)
        XCTAssertNil(store.state.cinema)
        await store.finish()
        XCTAssertTrue(recorded.value.isEmpty)
    }

    func testATrailerThatWouldNotPlayTakesTheCinemaAway() async {
        let store = detailStore(available: true)
        await store.send(.cinemaCheckTask)
        await store.receive(\.cinemaChecked)

        // A visit where the trailer plays changes nothing.
        await store.send(.cinemaButtonTapped)
        await store.send(\.cinema.resolved, TrailerResolution(direct: [Self.direct("kane")], watch: Self.watch))
        await store.send(\.cinema.dismiss)
        XCTAssertNil(store.state.cinema)
        XCTAssertTrue(store.state.isCinemaAvailable)

        await store.send(.cinemaButtonTapped)
        await store.send(\.cinema.resolveFailed, .noMetadata)
        store.dependencies.cinemaCheck.isAvailable = { _ in false }
        await store.send(\.cinema.dismiss)
        XCTAssertNil(store.state.cinema)
        XCTAssertFalse(store.state.isCinemaAvailable, "Not offered again until it's been checked")
        await store.receive(\.cinemaChecked)
        XCTAssertFalse(store.state.isCinemaAvailable)
        await store.finish()
    }

    func testSeriesAreNeverChecked() async {
        let series = Title(id: .tmdb(.series, 1), name: "A Series", artwork: .generated(seed: "s"))
        let store = detailStore(series, available: true)
        await store.send(.cinemaCheckTask)
        await store.finish()
        XCTAssertFalse(store.state.isCinemaAvailable)
    }

    // MARK: Discover

    func testDiscoverShowsTheCollectionFromTheDeviceThenRefreshed() async {
        let kane = Self.title(15, "Citizen Kane"), kong = Self.title(244, "King Kong")
        let store = TestStore(initialState: DiscoverFeature.State()) { DiscoverFeature() } withDependencies: {
            $0.cinemaCollection.cached = { [kane] }
            $0.cinemaCollection.refresh = { [kane, kong] }
        }
        store.exhaustivity = .off
        await store.send(.cinemaCollectionTask)
        await store.receive(\.cinemaCollectionLoaded)
        await store.receive(\.cinemaCollectionLoaded)
        XCTAssertEqual(store.state.cinemaCollection.map(\.name), ["Citizen Kane", "King Kong"])
    }
}

private extension CinemaFilm {
    var withoutYear: CinemaFilm { CinemaFilm(id: id, name: name, imdbID: imdbID) }
}
