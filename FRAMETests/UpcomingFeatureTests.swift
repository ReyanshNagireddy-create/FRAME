import ComposableArchitecture
import XCTest
@testable import FRAME

@MainActor
final class UpcomingFeatureTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 15))! }
    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: now)! }

    private func film(_ id: Int, _ name: String, primary: Date?) -> Title {
        Title(id: .tmdb(.movie, id), name: name, releaseDate: primary, artwork: .generated(seed: name))
    }

    private func details(_ title: Title, theatrical: Date?) -> TitleDetails {
        var details = TitleDetails(
            title: title, tagline: nil, status: nil, certification: nil, cast: [], crew: [], creators: [], trailers: [],
            seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil, similar: [], recommendations: [],
            countries: [], spokenLanguages: []
        )
        if let theatrical { details.regionalReleases = [RegionalRelease(date: theatrical, kind: .theatrical, certification: nil)] }
        return details
    }

    func testCalendarUsesRegionalTheatricalDatesAndFollowedPeople() async {
        let opening = film(1, "Opening Soon", primary: day(-30)) // festival premiere already passed
        let digitalOnly = film(2, "Streaming Only", primary: day(10))
        let byFollowed = film(3, "Next From A Director", primary: day(40))
        let premiere = Title(id: .tmdb(.series, 4), name: "New Series", releaseDate: day(5), artwork: .generated(seed: "s"))
        let director = PersonSummary(id: .tmdb(9), name: "Followed Director", department: "Directing")
        let openingDetails = details(opening, theatrical: day(20))
        let followedDetails = details(byFollowed, theatrical: day(45))
        let digitalDetails = details(digitalOnly, theatrical: nil)

        let state = UpcomingFeature.State()
        state.$followedPeople.withLock { $0 = [FollowedPerson(person: director, followedAt: day(-1))] }
        let store = TestStore(initialState: state) {
            UpcomingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
            $0.catalogClient.list = { query, _ in
                switch query {
                case .upcoming: Page(items: [opening, digitalOnly], page: 1, totalPages: 1, totalResults: 2)
                case .seriesPremieres: Page(items: [premiere], page: 1, totalPages: 1, totalResults: 1)
                default: .empty
                }
            }
            $0.catalogClient.person = { _ in
                PersonDetails(summary: director, biography: "", birthday: nil, deathday: nil, placeOfBirth: nil,
                              credits: [PersonCredit(title: byFollowed, department: .directing, role: "Director")])
            }
            $0.catalogClient.details = { id in
                switch id {
                case opening.id: openingDetails
                case byFollowed.id: followedDetails
                default: digitalDetails
                }
            }
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.loaded)

        XCTAssertEqual(store.state.releases.map(\.title.name), ["New Series", "Opening Soon", "Next From A Director"])
        XCTAssertEqual(store.state.releases.map(\.venue), [.seriesPremiere, .theatrical, .theatrical])
        let expectedOpening = day(20)
        XCTAssertEqual(store.state.releases[1].release.date, expectedOpening, "The regional theatrical date, not the festival premiere")
        XCTAssertTrue(store.state.releases.allSatisfy { $0.release.confidence == .reported(source: "TMDB") })
        XCTAssertFalse(store.state.releases.contains { $0.title.name == "Streaming Only" }, "No theatrical listing, no theatrical claim")
        XCTAssertEqual(store.state.following, ["Followed Director"])
    }

    func testSavingAShowUpdatesTheCalendarNextTimeItIsOpened() async {
        let show = Title(id: .tmdb(.series, 7), name: "Saved Show", artwork: .generated(seed: "s"))
        var showDetails = details(show, theatrical: nil)
        showDetails.nextEpisode = Episode(season: 2, number: 3, name: "Next", overview: "", airDate: day(4), runtimeMinutes: nil, still: nil, rating: nil)
        let loads = LockedBox(0)
        let store = TestStore(initialState: UpcomingFeature.State()) {
            UpcomingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
            $0.catalogClient.list = { _, _ in loads.value += 1; return .empty }
            $0.catalogClient.details = { [showDetails] _ in showDetails }
        }
        store.exhaustivity = .off
        await store.send(.shown)
        await store.receive(\.loaded)
        XCTAssertTrue(store.state.episodes.isEmpty)

        await store.send(.shown)
        await store.finish()
        XCTAssertEqual(loads.value, 2, "Nothing changed: not loaded again")

        store.state.$watchlist.withLock { $0 = [SavedTitle(title: show, addedAt: now)] }
        await store.send(.shown)
        await store.receive(\.loaded)
        XCTAssertEqual(store.state.episodes.map(\.series.name), ["Saved Show"])
    }

    func testReleasesOnTheSameDayKeepTheirOrder() async {
        // Details arrive in any order; the calendar keeps the list's order within a day.
        let films = (0..<6).map { Title(id: .tmdb(.movie, $0 + 1), name: "Film \($0)", artwork: .generated(seed: "\($0)")) }
        let details = Dictionary(uniqueKeysWithValues: films.map { ($0.id, self.details($0, theatrical: day(3))) })
        let store = TestStore(initialState: UpcomingFeature.State()) {
            UpcomingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
            $0.catalogClient.list = { list, _ in
                if case .upcoming = list { return Page(items: films, page: 1, totalPages: 1, totalResults: 6) }
                return .empty
            }
            $0.catalogClient.details = { id in
                // The first in the list answers last.
                try await Task.sleep(for: .milliseconds(5 * (6 - films.firstIndex { $0.id == id }!)))
                return details[id]!
            }
        }
        store.exhaustivity = .off
        await store.send(.shown)
        await store.receive(\.loaded, timeout: .seconds(2))
        XCTAssertEqual(store.state.releases.map(\.title.name), films.map(\.name))
    }

    func testAFailedCalendarLoadsAgainWhenTheConnectionReturns() async {
        let store = TestStore(initialState: UpcomingFeature.State()) {
            UpcomingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
            $0.catalogClient.list = { _, _ in throw BackendError.offline }
        }
        store.exhaustivity = .off
        await store.send(.shown)
        await store.receive(\.failed)
        store.dependencies.catalogClient.list = { _, _ in .empty }
        await store.send(.connectionRestored)
        await store.receive(\.loaded)
        XCTAssertNil(store.state.errorMessage)
        await store.send(.connectionRestored)
        await store.finish()
    }

    func testAnOutOfDateCalendarReloadsWhenTheConnectionReturns() async {
        let lists = LockedBox(0)
        let store = TestStore(initialState: UpcomingFeature.State()) {
            UpcomingFeature()
        } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
            $0.catalogClient.list = { _, _ in lists.value += 1; SavedCopies.noteUse(); return .empty }
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.loaded)
        XCTAssertTrue(store.state.isSavedCopy)
        XCTAssertNil(store.state.errorMessage)

        store.dependencies.catalogClient.list = { _, _ in lists.value += 1; return .empty }
        await store.send(.connectionRestored)
        await store.receive(\.loaded)
        XCTAssertFalse(store.state.isSavedCopy)
        let loaded = lists.value
        await store.send(.connectionRestored)
        await store.finish()
        XCTAssertEqual(lists.value, loaded, "An up-to-date calendar is left alone")
    }

    func testNothingFollowedMeansNoClaimToWatchAnyone() {
        let state = UpcomingFeature.State()
        XCTAssertTrue(state.following.isEmpty)
    }
}
