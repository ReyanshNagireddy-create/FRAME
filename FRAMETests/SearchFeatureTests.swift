import ComposableArchitecture
import XCTest
@testable import FRAME

@MainActor
final class SearchFeatureTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000) // Jan 2027

    private func query(_ text: String, _ scope: SearchScope = .all) -> SearchQuery {
        SearchQuery.parse(text, scope: scope, currentYear: Calendar(identifier: .gregorian).component(.year, from: now))
    }

    private func page(_ hits: [SearchHit], page: Int = 1, of total: Int = 1) -> Page<SearchHit> {
        Page(items: hits, page: page, totalPages: total, totalResults: hits.count * total)
    }

    func testTypingDebouncesThenShowsResults() async {
        let clock = TestClock()
        let store = TestStore(initialState: SearchFeature.State()) {
            SearchFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.catalogClient = .sample
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
        }

        await store.send(.binding(.set(\.query, "villeneuve"))) {
            $0.query = "villeneuve"
            $0.isSearching = true
        }
        // Nothing is requested until typing pauses.
        await clock.advance(by: .milliseconds(200))
        await clock.advance(by: .milliseconds(50))
        let expected = SampleSearch.hits(for: query("villeneuve"), in: PlaceholderCatalog.all)
        await store.receive(\.searchResponse) {
            $0.isSearching = false
            $0.hits = IdentifiedArray(uniqueElements: expected)
            $0.resultsQuery = self.query("villeneuve")
            $0.page = 1
            $0.totalPages = 1
            $0.totalResults = expected.count
        }
        XCTAssertEqual(store.state.hits.count, 5)
    }

    func testEachKeystrokeCancelsTheSearchInFlight() async {
        let clock = TestClock()
        let requested = LockedBox<[String]>([])
        let store = TestStore(initialState: SearchFeature.State()) {
            SearchFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
            $0.catalogClient.search = { query, _ in
                requested.value.append(query.text)
                return Page(items: [], page: 1, totalPages: 1, totalResults: 0)
            }
        }
        store.exhaustivity = .off

        await store.send(.binding(.set(\.query, "du")))
        await clock.advance(by: .milliseconds(100))
        await store.send(.binding(.set(\.query, "dun")))
        await clock.advance(by: .milliseconds(100))
        await store.send(.binding(.set(\.query, "dune")))
        await clock.advance(by: .milliseconds(250))
        await store.receive(\.searchResponse)
        XCTAssertEqual(requested.value, ["dune"], "Only the settled query reaches the catalog")
    }

    func testPreviousResultsStayVisibleWhileTheNextSearchRuns() async {
        let clock = TestClock()
        var state = SearchFeature.State()
        state.query = "dune"
        state.hits = [.title(PlaceholderCatalog.title("dune-part-two"))]
        let store = TestStore(initialState: state) {
            SearchFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.catalogClient = .sample
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
        }
        store.exhaustivity = .off

        await store.send(.binding(.set(\.query, "dune part")))
        XCTAssertTrue(store.state.isSearching)
        XCTAssertEqual(store.state.hits.count, 1, "Results don't blank between keystrokes")
        await clock.run()
    }

    func testAFailedSearchDoesNotLeaveTheLastSearchsResults() async {
        var state = SearchFeature.State()
        state.query = "heat"
        state.hits = [.title(PlaceholderCatalog.title("arrival"))]
        state.resultsQuery = SearchQuery(text: "arrival", scope: .all, year: nil)
        let store = TestStore(initialState: state) { SearchFeature() } withDependencies: {
            $0.catalogClient.search = { _, _ in throw BackendError.offline }
            $0.continuousClock = ImmediateClock()
            $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
            $0.calendar = Calendar(identifier: .gregorian)
        }
        store.exhaustivity = .off
        await store.send(.retryButtonTapped)
        await store.receive(\.searchResponse)
        XCTAssertTrue(store.state.hits.isEmpty, "Results for another search would be wrong")
        XCTAssertEqual(store.state.errorMessage, BackendError.offline.message)

        // Back online, the search runs again by itself.
        store.dependencies.catalogClient.search = { _, _ in Page(items: [.title(PlaceholderCatalog.title("arrival"))], page: 1, totalPages: 1, totalResults: 1) }
        store.dependencies.catalogClient.list = { _, _ in .empty }
        await store.send(.connectionRestored)
        await store.receive(\.searchResponse)
        XCTAssertEqual(store.state.hits.count, 1)
        XCTAssertNil(store.state.errorMessage)
    }

    func testOutOfDateTrendingTitlesReloadWhenTheConnectionReturns() async {
        let title = Title(id: .tmdb(.movie, 1), name: "A Film", artwork: .generated(
            seed: "a", poster: RemoteImage(small: URL(string: "https://image.tmdb.org/t/p/w342/a.jpg")!, large: URL(string: "https://image.tmdb.org/t/p/w780/a.jpg")!)
        ))
        let page = Page(items: [title], page: 1, totalPages: 1, totalResults: 1)
        let store = TestStore(initialState: SearchFeature.State()) {
            SearchFeature()
        } withDependencies: {
            $0.catalogClient.list = { _, _ in SavedCopies.noteUse(); return page }
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.browseLoaded)
        XCTAssertEqual(store.state.trending, [title])
        XCTAssertTrue(store.state.isSavedCopy)
        store.dependencies.catalogClient.list = { _, _ in page }
        await store.send(.connectionRestored)
        await store.receive(\.browseLoaded)
        XCTAssertFalse(store.state.isSavedCopy)
        await store.send(.connectionRestored)
        await store.finish()
    }

    func testStaleResponsesAreIgnored() async {
        var state = SearchFeature.State()
        state.query = "arrival"
        state.isSearching = true
        let store = TestStore(initialState: state) {
            SearchFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
        }

        // A late answer for a query the viewer already changed.
        let stale = page([.title(PlaceholderCatalog.title("dune-part-two"))])
        await store.send(.searchResponse(query("dune"), page: 1, .success(stale)))
        XCTAssertTrue(store.state.hits.isEmpty)
    }

    func testScrollingNearTheEndLoadsTheNextPage() async {
        let first = (0..<20).map { index in SearchHit.title(Self.title(index)) }
        let second = (20..<40).map { index in SearchHit.title(Self.title(index)) }
        var state = SearchFeature.State()
        state.query = "night"
        state.hits = IdentifiedArray(uniqueElements: first)
        state.resultsQuery = query("night")
        state.page = 1
        state.totalPages = 2
        state.totalResults = 40
        let store = TestStore(initialState: state) {
            SearchFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
            $0.catalogClient.search = { _, page in
                XCTAssertEqual(page, 2)
                return Page(items: second, page: 2, totalPages: 2, totalResults: 40)
            }
        }

        // An item far from the end doesn't trigger paging.
        await store.send(.hitAppeared(first[3].id))
        await store.send(.hitAppeared(first[17].id)) {
            $0.isLoadingMore = true
        }
        await store.receive(\.searchResponse) {
            $0.isLoadingMore = false
            $0.isSearching = false
            $0.hits.append(contentsOf: second)
            $0.page = 2
        }
        // Last page: no more requests.
        await store.send(.hitAppeared(second[19].id))
    }

    func testChangingScopeSearchesAgain() async {
        let clock = TestClock()
        var state = SearchFeature.State()
        state.query = "villeneuve"
        let store = TestStore(initialState: state) {
            SearchFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.catalogClient = .sample
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
        }
        store.exhaustivity = .off

        await store.send(.binding(.set(\.searchScope, .people))) {
            $0.searchScope = .people
            $0.isSearching = true
        }
        await clock.run()
        await store.receive(\.searchResponse)
        XCTAssertEqual(store.state.hits.ids.first, SearchHit.person(SampleCatalogLists.summary(for: "Denis Villeneuve")).id)
    }

    func testClearingTheQueryClearsResults() async {
        var state = SearchFeature.State()
        state.query = "dune"
        state.hits = [.title(PlaceholderCatalog.title("dune-part-two"))]
        state.page = 1
        state.totalPages = 1
        state.totalResults = 1
        let store = TestStore(initialState: state) {
            SearchFeature()
        }

        await store.send(.binding(.set(\.query, ""))) {
            $0.query = ""
            $0.hits = []
            $0.page = 0
            $0.totalPages = 0
            $0.totalResults = 0
        }
    }

    func testTappingAPersonOpensTheirPage() async {
        let person = SampleCatalogLists.summary(for: "Bong Joon Ho")
        let store = TestStore(initialState: SearchFeature.State()) {
            SearchFeature()
        }

        await store.send(.hitTapped(.person(person))) {
            $0.path[id: 0] = .person(person)
        }
    }

    func testRecentSearchesAreDeduplicatedAndCapped() async {
        let store = TestStore(initialState: SearchFeature.State()) {
            SearchFeature()
        } withDependencies: {
            $0.catalogClient = .sample
            $0.date.now = now
            $0.calendar = Calendar(identifier: .gregorian)
        }
        store.exhaustivity = .off

        for query in ["Nolan", "Fincher", "nolan"] {
            await store.send(.suggestionTapped(query))
            await store.skipReceivedActions()
        }
        XCTAssertEqual(store.state.recentSearches, ["nolan", "Fincher"])

        for index in 0..<10 {
            await store.send(.suggestionTapped("query \(index)"))
            await store.skipReceivedActions()
        }
        XCTAssertEqual(store.state.recentSearches.count, SearchFeature.maxRecentSearches)
    }

    // MARK: Query parsing

    func testTrailingYearIsUnderstood() {
        XCTAssertEqual(query("dune 1984"), SearchQuery(text: "dune", scope: .all, year: 1984))
        XCTAssertEqual(query("  Alien   1979 "), SearchQuery(text: "Alien", scope: .all, year: 1979))
    }

    func testYearsThatAreTitlesStayTitles() {
        XCTAssertEqual(query("1917"), SearchQuery(text: "1917", scope: .all, year: nil), "A lone year is a title")
        XCTAssertEqual(query("Blade Runner 2049").year, nil, "Far-future years are part of the title")
        XCTAssertEqual(query("Villeneuve 2016", .people).year, nil, "People have no release year")
    }

    // MARK: Sample search

    func testSampleSearchIgnoresCaseAndDiacritics() {
        let hits = SampleSearch.hits(for: query("shogun"), in: PlaceholderCatalog.all)
        XCTAssertEqual(hits.first, .title(PlaceholderCatalog.title("shogun")))
    }

    private static func title(_ index: Int) -> Title {
        Title(id: .tmdb(.movie, 10_000 + index), name: "Fixture \(index)", artwork: .generated(seed: "\(index)"))
    }
}
