import ComposableArchitecture
import XCTest
@testable import FRAME

@MainActor
final class DiscoverFeatureTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func loadedState() -> DiscoverFeature.State {
        var state = DiscoverFeature.State()
        state.feed = PlaceholderFeed.discover
        return state
    }

    func testTaskLoadsFeedOnce() async {
        let store = TestStore(initialState: DiscoverFeature.State()) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in PlaceholderFeed.discover }
        }

        await store.send(.task) {
            $0.isLoading = true
        }
        await store.receive(\.feedLoaded) {
            $0.isLoading = false
            $0.feed = PlaceholderFeed.discover
            $0.cachedFeeds[.all] = PlaceholderFeed.discover
        }

        // Returning to the tab does not refetch.
        await store.send(.task)
    }

    func testFeedRequestIncludesTheViewersFavorites() async {
        let favorite = PlaceholderCatalog.title("arrival")
        let received = LockedBox<[Title]>([])
        let state = DiscoverFeature.State()
        state.$favorites.withLock { $0 = [SavedTitle(title: favorite, addedAt: now)] }
        let store = TestStore(initialState: state) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, favorites, _ in
                received.value = favorites
                return PlaceholderFeed.discover
            }
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.feedLoaded)
        XCTAssertEqual(received.value.map(\.id), [favorite.id])
    }

    func testFailureShowsMessageAndRetryRecovers() async {
        let store = TestStore(initialState: DiscoverFeature.State()) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in throw BackendError.offline }
        }

        await store.send(.task) {
            $0.isLoading = true
        }
        await store.receive(\.feedFailed) {
            $0.isLoading = false
            $0.errorMessage = BackendError.offline.message
        }

        store.dependencies.recommendationClient.discoverFeed = { _, _, _ in PlaceholderFeed.discover }
        await store.send(.retryButtonTapped) {
            $0.isLoading = true
            $0.errorMessage = nil
        }
        await store.receive(\.feedLoaded) {
            $0.isLoading = false
            $0.feed = PlaceholderFeed.discover
            $0.cachedFeeds[.all] = PlaceholderFeed.discover
        }
    }

    func testCatalogNotConnectedIsExplainedPlainly() async {
        let store = TestStore(initialState: DiscoverFeature.State()) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in throw BackendError.catalogNotConnected }
        }

        await store.send(.task) { $0.isLoading = true }
        await store.receive(\.feedFailed) {
            $0.isLoading = false
            $0.errorMessage = "FRAME's film catalog isn't connected yet."
        }
    }

    func testFailedRefreshKeepsTheCurrentFeed() async {
        let store = TestStore(initialState: loadedState()) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in throw BackendError.offline }
        }

        await store.send(.refreshPulled) { $0.isLoading = true }
        await store.receive(\.feedFailed) { $0.isLoading = false }
        XCTAssertNotNil(store.state.feed)
    }

    func testAnOutOfDateFeedReloadsWhenTheConnectionReturns() async {
        let loads = LockedBox(0)
        let isOnline = LockedBox(false)
        let store = TestStore(initialState: DiscoverFeature.State()) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in
                loads.value += 1
                if !isOnline.value { SavedCopies.noteUse() }
                return PlaceholderFeed.discover
            }
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.feedLoaded)
        XCTAssertTrue(store.state.isSavedCopy)
        await store.send(.filterTapped(.series))
        await store.receive(\.feedLoaded)
        XCTAssertEqual(loads.value, 2)

        isOnline.value = true
        await store.send(.connectionRestored)
        XCTAssertNotNil(store.state.feed, "The saved feed stays until the new one is here")
        await store.receive(\.feedLoaded)
        XCTAssertFalse(store.state.isSavedCopy)
        XCTAssertEqual(loads.value, 3)

        await store.send(.connectionRestored)
        await store.finish()
        XCTAssertEqual(loads.value, 3, "An up-to-date feed is left alone")

        await store.send(.filterTapped(.all))
        await store.receive(\.feedLoaded)
        XCTAssertEqual(loads.value, 4, "The other filter's saved feed isn't brought back")
    }

    func testWatchlistButtonTogglesSavedStateAndSyncs() async {
        let title = PlaceholderFeed.discover.featured.title
        let recorded = LockedBox<[LibraryChange]>([])
        let store = TestStore(initialState: loadedState()) {
            DiscoverFeature()
        } withDependencies: {
            $0.date.now = now
            $0.librarySync.record = { recorded.value.append($0) }
        }

        await store.send(.watchlistButtonTapped(title)) {
            $0.$watchlist.withLock { $0 = [SavedTitle(title: title, addedAt: self.now)] }
        }
        XCTAssertTrue(store.state.isSaved(title))

        await store.send(.watchlistButtonTapped(title)) {
            $0.$watchlist.withLock { $0 = [] }
        }
        XCTAssertFalse(store.state.isSaved(title))
        await store.finish()
        XCTAssertEqual(recorded.value, [
            .watchlist(title.id, added: true, at: now),
            .watchlist(title.id, added: false, at: now),
        ])
    }

    func testTappingARecommendationPushesItsDetailWithTheReason() async {
        let recommendation = PlaceholderFeed.cinematography.items[0]
        let store = TestStore(initialState: loadedState()) {
            DiscoverFeature()
        }

        await store.send(.recommendationTapped(recommendation, transitionID: "cinematography/1917")) {
            $0.path[id: 0] = .title(
                TitleDetailFeature.State(
                    title: recommendation.title,
                    recommendation: recommendation,
                    transitionID: "cinematography/1917"
                )
            )
        }
    }

    func testSeeAllOpensTheFullList() async {
        var section = PlaceholderFeed.cinematography
        section.query = .genres([.drama], .movie)
        let store = TestStore(initialState: loadedState()) {
            DiscoverFeature()
        }

        await store.send(.seeAllTapped(section)) {
            $0.path[id: 0] = .collection(section.title, .genres([.drama], .movie), subtitle: section.reason)
        }
    }

    func testSavingFromDetailIsVisibleOnDiscover() async {
        let recommendation = PlaceholderFeed.cinematography.items[0]
        let store = TestStore(initialState: loadedState()) {
            DiscoverFeature()
        } withDependencies: {
            $0.date.now = now
        }

        await store.send(.recommendationTapped(recommendation, transitionID: "t")) {
            $0.path[id: 0] = .title(
                TitleDetailFeature.State(
                    title: recommendation.title,
                    recommendation: recommendation,
                    transitionID: "t"
                )
            )
        }
        await store.send(\.path[id: 0].title.watchlistButtonTapped) {
            $0.$watchlist.withLock {
                $0 = [SavedTitle(title: recommendation.title, addedAt: self.now)]
            }
        }
        XCTAssertTrue(store.state.isSaved(recommendation.title))
        await store.finish()
    }

    func testFiltersLoadTheirOwnFeedAndSwitchBackInstantly() async {
        let requested = LockedBox<[DiscoverFilter]>([])
        let store = TestStore(initialState: loadedState()) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, filter in
                requested.value.append(filter)
                return PlaceholderFeed.discover
            }
        }
        store.exhaustivity = .off

        await store.send(.filterTapped(.series)) {
            $0.filter = .series
            $0.feed = nil
        }
        await store.receive(\.feedLoaded)
        XCTAssertEqual(requested.value, [.series])

        // The first feed was kept, so going back doesn't fetch again.
        await store.send(.filterTapped(.all)) {
            $0.filter = .all
        }
        XCTAssertEqual(requested.value, [.series])
        XCTAssertNotNil(store.state.feed)
    }

    func testRowsLoadTheirNextPageOnceAtATime() async {
        var state = loadedState()
        var feed = PlaceholderFeed.discover
        feed.sections[0].nextPage = 2
        feed.sections[0].source = .popular
        state.feed = feed
        let section = feed.sections[0]
        let extra = Recommendation(title: PlaceholderCatalog.title("arrival"), affinity: 80, reason: "Popular.")
        let calls = LockedBox(0)
        let store = TestStore(initialState: state) {
            DiscoverFeature()
        } withDependencies: {
            $0.recommendationClient.moreForSection = { asked, _ in
                calls.value += 1
                XCTAssertEqual(asked.id, section.id)
                return MorePage(items: [extra], nextPage: nil)
            }
        }
        store.exhaustivity = .off

        await store.send(.rowEndReached(section.id)) {
            $0.loadingRows = [section.id]
        }
        // A second request while the first is loading (or after the row is complete) is ignored.
        await store.send(.rowEndReached(section.id))
        await store.finish()
        XCTAssertEqual(calls.value, 1)
        XCTAssertTrue(store.state.loadingRows.isEmpty)
        let row = store.state.feed?.sections[0]
        XCTAssertEqual(row?.nextPage, nil, "The row has everything now")
        XCTAssertEqual(row?.items.filter { $0.id == extra.id }.count, 1, "No duplicates")
    }

    func testCategoriesOpenThePopularListForTheGenre() async {
        let store = TestStore(initialState: loadedState()) { DiscoverFeature() }
        store.exhaustivity = .off
        await store.send(.categoryTapped(.comedy))
        XCTAssertEqual(store.state.path.count, 1)
    }
}
