import ComposableArchitecture
import XCTest
@testable import FRAME

@MainActor
final class DetailFeatureTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func liveTitle(_ id: Int = 603, kind: Title.Kind = .movie, name: String = "Fixture") -> Title {
        Title(id: .tmdb(kind, id), name: name, artwork: .generated(seed: "\(id)"))
    }

    private func details(for title: Title, refreshedName: String) -> TitleDetails {
        var refreshed = title
        refreshed.name = refreshedName
        refreshed.runtimeMinutes = 136
        return TitleDetails(
            title: refreshed, tagline: nil, status: "Released", certification: "R", cast: [], crew: [], creators: [],
            trailers: [], seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil,
            similar: [], recommendations: [], countries: [], spokenLanguages: []
        )
    }

    // MARK: Title

    func testDetailsLoadAndRefreshTheSavedCopy() async {
        let title = liveTitle()
        let loaded = details(for: title, refreshedName: "Fixture (refreshed)")
        let state = TitleDetailFeature.State(title: title)
        state.$watchlist.withLock { $0 = [SavedTitle(title: title, addedAt: Date(timeIntervalSince1970: 0))] }
        let store = TestStore(initialState: state) {
            TitleDetailFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
            $0.catalogClient.details = { _ in loaded }
        }

        await store.send(.task) { $0.isLoading = true }
        await store.receive(\.detailsLoaded) {
            $0.isLoading = false
            $0.details = loaded
            $0.title = loaded.title
            $0.$watchlist.withLock {
                $0 = [SavedTitle(title: loaded.title, addedAt: Date(timeIntervalSince1970: 0), refreshedAt: self.now)]
            }
        }
        // Opening it again doesn't refetch.
        await store.send(.task)
    }

    // MARK: Theatrical dates

    private func theatricalStatus(release: Date?) -> TheatricalStatus {
        TheatricalStatus.status(for: release, now: Date(timeIntervalSince1970: 1_800_000_000), calendar: .current)
    }

    func testTheatricalDatesAreStatedNotGuessed() {
        let today = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }
        XCTAssertEqual(theatricalStatus(release: day(-20)), .opened(day(-20)))
        XCTAssertEqual(theatricalStatus(release: today), .opened(today))
        XCTAssertEqual(theatricalStatus(release: day(-76)), .unlisted, "Long out of theaters")
        XCTAssertEqual(theatricalStatus(release: day(45)), .opening(day(45)))
        XCTAssertEqual(theatricalStatus(release: nil), .unlisted, "No regional release, no claim")
    }

    func testFailedDetailsExplainAndRetry() async {
        let title = liveTitle()
        let store = TestStore(initialState: TitleDetailFeature.State(title: title)) {
            TitleDetailFeature()
        } withDependencies: {
            $0.catalogClient.details = { _ in throw BackendError.notFound }
        }

        await store.send(.task) { $0.isLoading = true }
        await store.receive(\.detailsFailed) {
            $0.isLoading = false
            $0.errorMessage = BackendError.notFound.message
        }
        XCTAssertEqual(store.state.title, title, "The summary stays on screen")
    }

    func testFavoriteRatingAndWatchedAreRecordedAndSynced() async {
        let title = liveTitle()
        let recorded = LockedBox<[LibraryChange]>([])
        let store = TestStore(initialState: TitleDetailFeature.State(title: title)) {
            TitleDetailFeature()
        } withDependencies: {
            $0.date.now = now
            $0.uuid = .incrementing
            $0.librarySync.record = { recorded.value.append($0) }
        }

        await store.send(.favoriteButtonTapped) {
            $0.$favorites.withLock { $0 = [SavedTitle(title: title, addedAt: self.now)] }
        }
        await store.send(.ratingSelected(8)) {
            $0.$ratings.withLock { $0 = [PersonalRating(title: title, value: 8, ratedAt: self.now)] }
        }
        XCTAssertEqual(store.state.personalRating, 8)
        await store.send(.ratingSelected(nil)) {
            $0.$ratings.withLock { $0 = [] }
        }
        await store.send(.markWatchedButtonTapped) {
            $0.$viewingHistory.withLock {
                $0 = [ViewingEvent(id: UUID(0), title: title, watchedAt: self.now)]
            }
            // Aftertaste's optional questions open for films.
            $0.aftertaste = AftertasteFeature.State(mode: .initial(title, watchedAt: self.now))
        }
        XCTAssertEqual(store.state.lastWatched, now)
        await store.finish()
        XCTAssertEqual(recorded.value, [
            .favorite(title.id, added: true, at: now),
            .rating(title.id, value: 8, at: now),
            .rating(title.id, value: nil, at: now),
            .watched(title.id, at: now, season: nil, episode: nil),
        ])
    }

    func testOutOfRangeRatingsAreNotStored() async {
        let title = liveTitle()
        let store = TestStore(initialState: TitleDetailFeature.State(title: title)) {
            TitleDetailFeature()
        } withDependencies: {
            $0.date.now = now
        }
        await store.send(.ratingSelected(11))
        XCTAssertNil(store.state.personalRating)
    }

    // MARK: Person

    func testFollowingAPersonIsRecordedWithTheirRole() async {
        let person = PersonSummary(id: .tmdb(137427), name: "Fixture Director", department: "Directing")
        let recorded = LockedBox<[LibraryChange]>([])
        let store = TestStore(initialState: PersonDetailFeature.State(person: person)) {
            PersonDetailFeature()
        } withDependencies: {
            $0.date.now = now
            $0.librarySync.record = { recorded.value.append($0) }
        }

        await store.send(.followButtonTapped) {
            $0.$followedPeople.withLock { $0 = [FollowedPerson(person: person, followedAt: self.now)] }
        }
        XCTAssertTrue(store.state.isFollowing)
        await store.send(.followButtonTapped) {
            $0.$followedPeople.withLock { $0 = [] }
        }
        await store.finish()
        XCTAssertEqual(recorded.value, [
            .follow(person.id, role: .director, followed: true, at: now),
            .follow(person.id, role: .director, followed: false, at: now),
        ])
    }

    func testPersonPageLoadsFilmography() async {
        let person = SampleCatalogLists.summary(for: "Denis Villeneuve")
        let store = TestStore(initialState: PersonDetailFeature.State(person: person)) {
            PersonDetailFeature()
        } withDependencies: {
            $0.catalogClient = .sample
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.loaded)
        XCTAssertFalse(store.state.details?.credits(in: .directing).isEmpty ?? true)
    }

    // MARK: Season

    func testEpisodesCanBeMarkedWatchedAndRevealed() async {
        let series = liveTitle(1396, kind: .series, name: "Series")
        let summary = SeasonSummary(seriesID: series.id, number: 1, name: "Season 1", episodeCount: 7, airDate: nil, poster: nil, overview: "")
        let episode = Episode(season: 1, number: 3, name: "Third", overview: "Spoilers.", airDate: now, runtimeMinutes: 47, still: nil, rating: nil)
        let store = TestStore(initialState: SeasonDetailFeature.State(series: series, summary: summary)) {
            SeasonDetailFeature()
        } withDependencies: {
            $0.date.now = now
            $0.uuid = .incrementing
        }

        await store.send(.revealEpisodeTapped(episode.id)) {
            $0.revealedEpisodes = [episode.id]
        }
        await store.send(.episodeWatchedToggled(episode)) {
            $0.$viewingHistory.withLock {
                $0 = [ViewingEvent(id: UUID(0), title: series, watchedAt: self.now, season: 1, episode: 3)]
            }
        }
        XCTAssertTrue(store.state.isWatched(episode))
        await store.send(.episodeWatchedToggled(episode)) {
            $0.$viewingHistory.withLock { $0 = [] }
        }
    }

    // MARK: Collection

    func testCollectionPagesAsTheViewerScrolls() async {
        let pageOne = (0..<20).map { liveTitle(100 + $0) }
        let pageTwo = (0..<20).map { liveTitle(200 + $0) }
        let store = TestStore(initialState: CollectionFeature.State(title: "Drama", query: .genres([.drama], .movie))) {
            CollectionFeature()
        } withDependencies: {
            $0.catalogClient.list = { _, page in
                Page(items: page == 1 ? pageOne : pageTwo, page: page, totalPages: 2, totalResults: 40)
            }
        }

        await store.send(.task) { $0.isLoading = true }
        await store.receive(\.pageLoaded) {
            $0.isLoading = false
            $0.page = 1
            $0.totalPages = 2
            $0.items = IdentifiedArray(uniqueElements: pageOne)
        }
        await store.send(.itemAppeared(pageOne[2].id))
        await store.send(.itemAppeared(pageOne[16].id)) { $0.isLoading = true }
        await store.receive(\.pageLoaded) {
            $0.isLoading = false
            $0.page = 2
            $0.items.append(contentsOf: pageTwo)
        }
        await store.send(.itemAppeared(pageTwo[19].id))
        XCTAssertFalse(store.state.canLoadMore)
    }
}
