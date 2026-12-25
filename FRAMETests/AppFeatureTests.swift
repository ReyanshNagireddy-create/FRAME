import ComposableArchitecture
import XCTest
@testable import FRAME

@MainActor
final class AppFeatureTests: XCTestCase {
    func testSelectingATabSwitchesTabs() async {
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        }

        await store.send(.tabSelected(.search)) {
            $0.selectedTab = .search
        }
        await store.send(.tabSelected(.profile)) {
            $0.selectedTab = .profile
        }
    }

    func testLosingAndRegainingTheConnection() async {
        let (updates, connection) = AsyncStream.makeStream(of: Bool.self)
        let loads = LockedBox(0)
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() } withDependencies: {
            $0.connectivity.updates = { updates }
            $0.recommendationClient.discoverFeed = { _, _, _ in
                loads.value += 1
                if loads.value == 1 { throw BackendError.offline }
                return PlaceholderFeed.discover
            }
            $0.catalogClient.list = { _, _ in .empty }
            $0.continuousClock = ImmediateClock()
            $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
            $0.calendar = .current
        }
        store.exhaustivity = .off
        await store.send(.connectionTask)
        connection.yield(true)
        await store.receive(\.connectionChanged)
        XCTAssertFalse(store.state.isOffline)
        XCTAssertEqual(store.state.reconnections, 0, "Starting online isn't a reconnection")

        connection.yield(false)
        await store.receive(\.connectionChanged)
        XCTAssertTrue(store.state.isOffline)
        await store.send(.discover(.task))
        await store.receive(\.discover.feedFailed)

        connection.yield(true)
        await store.receive(\.connectionChanged)
        XCTAssertFalse(store.state.isOffline)
        XCTAssertEqual(store.state.reconnections, 1)
        await store.receive(\.discover.feedLoaded)
        XCTAssertNotNil(store.state.discover.feed, "Discover fills in without a tap")
        connection.finish()
        await store.finish()
    }

    func testANewDayRefreshesTheCatalogScreens() async {
        let today = Date(timeIntervalSince1970: 1_800_000_000)
        let loads = LockedBox(0)
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in loads.value += 1; return PlaceholderFeed.discover }
            $0.catalogClient.list = { _, _ in .empty }
            $0.date.now = today
            $0.calendar = .current
        }
        store.exhaustivity = .off
        await store.send(.becameActive)
        await store.send(.becameActive)
        await store.finish()
        XCTAssertEqual(loads.value, 0, "Same day: nothing to refresh")

        store.dependencies.date.now = today.addingTimeInterval(86_400)
        await store.send(.becameActive)
        await store.receive(\.discover.feedLoaded)
        XCTAssertEqual(loads.value, 1)
    }

    func testSavedTitlesAreLabelledEvenWithAConnection() async {
        var state = AppFeature.State()
        XCTAssertNil(state.catalogNotice)
        state.discover.feed = PlaceholderFeed.discover
        XCTAssertNil(state.catalogNotice)

        state.discover.savedCopyFilters = [.all]
        XCTAssertEqual(state.catalogNotice, .unreachable, "The catalog isn't answering")
        state.discover.isLoading = true
        XCTAssertNil(state.catalogNotice, "Being asked again")
        state.discover.isLoading = false

        state.selectedTab = .upcoming
        XCTAssertNil(state.catalogNotice, "The calendar is up to date")
        state.upcoming.isSavedCopy = true
        XCTAssertEqual(state.catalogNotice, .unreachable)
        state.selectedTab = .search
        state.search.isSavedCopy = true
        XCTAssertEqual(state.catalogNotice, .unreachable)
        state.search.query = "dune"
        XCTAssertNil(state.catalogNotice, "Results are always asked for")

        state.isOffline = true
        XCTAssertEqual(state.catalogNotice, .offline(hasSavedCatalog: true), "The connection explains it")
        state.selectedTab = .frillion
        XCTAssertNil(state.catalogNotice, "Frillion doesn't need the catalog")
    }

    func testComingBackToTheAppAsksAgainForWhatWasOutOfDate() async {
        let loads = LockedBox(0)
        var state = AppFeature.State()
        state.discover.feed = PlaceholderFeed.discover
        state.discover.savedCopyFilters = [.all]
        let store = TestStore(initialState: state) { AppFeature() } withDependencies: {
            $0.recommendationClient.discoverFeed = { _, _, _ in loads.value += 1; return PlaceholderFeed.discover }
            $0.catalogClient.list = { _, _ in XCTFail("The other tabs are up to date"); return .empty }
            $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
            $0.calendar = .current
        }
        store.exhaustivity = .off
        await store.send(.becameActive)
        await store.send(.becameActive)
        await store.receive(\.discover.feedLoaded)
        XCTAssertEqual(loads.value, 1)
        XCTAssertFalse(store.state.discover.isSavedCopy)
        await store.send(.becameActive)
        await store.finish()
        XCTAssertEqual(loads.value, 1, "Up to date now")
    }

    func testReselectingTheCurrentTabPopsToRoot() async {
        var state = AppFeature.State()
        state.discover.path.append(.title(PlaceholderCatalog.title("arrival")))
        state.discover.path.append(.person(SampleCatalogLists.summary(for: "Denis Villeneuve")))
        XCTAssertTrue(state.isTabBarHidden, "The tab bar steps aside while a page is pushed")

        let store = TestStore(initialState: state) {
            AppFeature()
        }

        await store.send(.tabSelected(.discover)) {
            $0.discover.path.removeAll()
        }
        XCTAssertFalse(store.state.isTabBarHidden)
    }

    func testEveryTabHidesTheTabBarWhilePushed() {
        let title = PlaceholderCatalog.title("arrival")
        for tab in AppTab.allCases {
            var state = AppFeature.State()
            state.selectedTab = tab
            switch tab {
            case .discover: state.discover.path.append(.title(title))
            case .upcoming: state.upcoming.path.append(.title(title))
            case .search: state.search.path.append(.title(title))
            case .frillion: state.frillion.phase = .playing
            case .profile: state.profile.path.append(.title(title))
            }
            XCTAssertTrue(state.isTabBarHidden, "\(tab)")
        }
    }

    func testExploreFromTheEmptyWatchlistInProfileOpensDiscover() async {
        var state = AppFeature.State()
        state.selectedTab = .profile
        state.profile.path.append(.watchlist(WatchlistFeature.State()))
        let id = state.profile.path.ids.last!
        let store = TestStore(initialState: state) { AppFeature() }
        store.exhaustivity = .off

        await store.send(.profile(.path(.element(id: id, action: .watchlist(.exploreButtonTapped)))))
        await store.receive(\.profile.path)
        XCTAssertEqual(store.state.selectedTab, .discover)
    }
}
