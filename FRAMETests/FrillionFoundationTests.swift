import ComposableArchitecture
import UIKit
import XCTest

@testable import FRAME

@MainActor
final class FrillionFoundationTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    // MARK: Navigation

    func testFrillionTakesWatchlistsPlaceInTheTabBar() {
        XCTAssertEqual(AppTab.allCases, [.discover, .upcoming, .search, .frillion, .profile])
        XCTAssertEqual(AppTab.frillion.title, "Frillion")
    }

    func testTheWatchlistOpensFromMyLibraryInProfile() async {
        let store = TestStore(initialState: ProfileFeature.State()) { ProfileFeature() }
        store.exhaustivity = .off
        await store.send(.watchlistTapped)
        XCTAssertNotNil(store.state.path.last?.watchlist)
    }

    func testViewAfterSavingOpensTheWatchlist() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
        store.exhaustivity = .off
        await store.send(.viewWatchlistTapped)
        XCTAssertEqual(store.state.selectedTab, .profile)
        XCTAssertNotNil(store.state.profile.path.last?.watchlist)
    }

    func testOnlyASingleNewSaveIsConfirmed() {
        XCTAssertTrue(SaveConfirmation.shouldConfirm(previous: 3, current: 4))
        XCTAssertFalse(SaveConfirmation.shouldConfirm(previous: 4, current: 3), "Removing isn't saving")
        XCTAssertFalse(SaveConfirmation.shouldConfirm(previous: 0, current: 12), "A restored library isn't a save")
        XCTAssertFalse(SaveConfirmation.shouldConfirm(previous: 4, current: 4))
    }

    func testTheGameHidesTheTabBar() {
        var state = AppFeature.State()
        state.selectedTab = .frillion
        XCTAssertFalse(state.isTabBarHidden, "The landing keeps the tab bar")
        state.frillion.phase = .playing
        XCTAssertTrue(state.isTabBarHidden)
    }

    // MARK: Daily rhythm

    func testReelNumbersCountDaysFromLaunch() {
        XCTAssertEqual(FrillionCalendar.reelNumber(on: date(2026, 12, 19), calendar: calendar), 1)
        XCTAssertEqual(FrillionCalendar.reelNumber(on: date(2026, 12, 20, 0), calendar: calendar), 2)
        XCTAssertEqual(FrillionCalendar.reelNumber(on: date(2027, 1, 1), calendar: calendar), 14)
        XCTAssertEqual(FrillionCalendar.reelNumber(on: date(2026, 1, 1), calendar: calendar), 1, "Never below one")
    }

    func testTheOpeningPlaysOncePerDay() {
        XCTAssertTrue(FrillionCalendar.shouldPlayOpening(lastShown: nil, now: date(2026, 12, 19), calendar: calendar))
        XCTAssertFalse(FrillionCalendar.shouldPlayOpening(lastShown: date(2026, 12, 19, 8), now: date(2026, 12, 19, 22), calendar: calendar))
        XCTAssertTrue(FrillionCalendar.shouldPlayOpening(lastShown: date(2026, 12, 19, 22), now: date(2026, 12, 20, 7), calendar: calendar))
    }

    func testTheReelIndicatorShowsUntilTodaysReelIsDone() {
        XCTAssertTrue(FrillionCalendar.isReelAvailable(completedOn: nil, now: date(2026, 12, 19), calendar: calendar))
        XCTAssertFalse(FrillionCalendar.isReelAvailable(completedOn: date(2026, 12, 19, 9), now: date(2026, 12, 19, 20), calendar: calendar))
        XCTAssertTrue(FrillionCalendar.isReelAvailable(completedOn: date(2026, 12, 18), now: date(2026, 12, 19), calendar: calendar))
    }

    func testTheDateReadsLikeAFilmSlate() {
        XCTAssertEqual(FrillionCalendar.dateLabel(date(2026, 12, 19), calendar: calendar), "SAT 19 DEC 2026")
    }

    func testFirstVisitPlaysTheOpeningThenLands() async {
        let now = date(2026, 12, 19)
        let store = TestStore(initialState: FrillionFeature.State()) { FrillionFeature() } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
        }
        store.exhaustivity = .off
        await store.send(.activeChanged(true))
        XCTAssertEqual(store.state.phase, .opening)
        XCTAssertEqual(store.state.reelNumber, 1)
        await store.send(.openingFinished)
        XCTAssertEqual(store.state.phase, .landing)
        XCTAssertEqual(store.state.lastOpening, now)
    }

    func testReturningTheSameDaySkipsStraightToTheLanding() async {
        let now = date(2026, 12, 19, 20)
        let state = FrillionFeature.State()
        state.$lastOpening.withLock { $0 = self.date(2026, 12, 19, 9) }
        let store = TestStore(initialState: state) { FrillionFeature() } withDependencies: {
            $0.date.now = now
            $0.calendar = calendar
        }
        store.exhaustivity = .off
        await store.send(.activeChanged(true))
        XCTAssertEqual(store.state.phase, .landing)
    }

    func testTheOpeningCanBeSkipped() async {
        let store = TestStore(initialState: FrillionFeature.State()) { FrillionFeature() } withDependencies: {
            $0.date.now = self.date(2026, 12, 19)
            $0.calendar = calendar
        }
        store.exhaustivity = .off
        await store.send(.activeChanged(true))
        await store.send(.skipOpeningTapped)
        XCTAssertEqual(store.state.phase, .landing)
        XCTAssertNotNil(store.state.lastOpening)
    }

    // MARK: Design system

    func testShareTechMonoIsBundledAndRegistered() {
        XCTAssertNotNil(UIFont(name: FrillionTypography.postScriptName, size: 16), "Share Tech Mono should register from Info.plist UIAppFonts")
        XCTAssertTrue(FrillionTypography.isFontAvailable)
    }

    func testTiersFollowTheScoringLadder() {
        XCTAssertEqual(PerformanceTier.allCases.map(\.frames), [0, 20, 40, 65, 85, 100])
        XCTAssertEqual(PerformanceTier.forClue(1), .oneInAFrillion)
        XCTAssertEqual(PerformanceTier.forClue(5), .shortFilm)
        XCTAssertEqual(PerformanceTier.forClue(nil), .unexposed)
        for tier in PerformanceTier.allCases { XCTAssertEqual(tier.stops.count, 3) }
    }

    func testGraphicsModesScaleTheWork() {
        XCTAssertGreaterThan(FrillionGraphicsMode.full.particleScale, FrillionGraphicsMode.balanced.particleScale)
        XCTAssertGreaterThan(FrillionGraphicsMode.balanced.particleScale, FrillionGraphicsMode.minimal.particleScale)
        XCTAssertEqual(FrillionGraphicsMode.resolved(.full, lowPower: true), .balanced, "Low Power Mode eases off")
        XCTAssertEqual(FrillionGraphicsMode.resolved(.minimal, lowPower: false), .minimal)
    }
}
