import ComposableArchitecture
import SwiftUI
import XCTest

@testable import FRAME

/// The game as the tab runs it: the free hint, saving, midnight, profiles and the finale.
@MainActor
final class FrillionFeatureTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private static let library = CluePackLibrary(version: 1, packs: (1...21).map { FrillionGameTests.pack($0, "Film Number \($0)", director: ["Director \($0)"]) })

    /// A device: one clock, one date, one store that survives "relaunching".
    private final class World: @unchecked Sendable {
        let clock = TestClock()
        let seconds = LockIsolated(1_000.0)
        let date = LockIsolated(Date(timeIntervalSince1970: 1_797_868_800))   // 21 Dec 2026, 11:00 in New York
        let files = FileStorage.inMemory
        let defaults = UserDefaults.inMemory
    }

    private func launch(_ world: World, account: Account? = nil) -> TestStoreOf<FrillionFeature> {
        let calendar = calendar
        let library = Self.library
        let store = withDependencies {
            $0.defaultFileStorage = world.files
            $0.defaultAppStorage = world.defaults
        } operation: {
            @Shared(.currentAccount) var current: Account?
            $current.withLock { $0 = account }
            return TestStore(initialState: FrillionFeature.State()) { FrillionFeature() } withDependencies: {
                $0.defaultFileStorage = world.files
                $0.defaultAppStorage = world.defaults
                $0.continuousClock = world.clock
                $0.monotonicTime = MonotonicTime { world.seconds.value }
                $0.date = DateGenerator { world.date.value }
                $0.calendar = calendar
                $0.cluePacks = CluePackClient { library }
            }
        }
        store.exhaustivity = .off
        return store
    }

    private func pass(_ world: World, _ seconds: Double) async {
        world.seconds.withValue { $0 += seconds }
        await world.clock.advance(by: .seconds(seconds))
    }

    private func start(_ store: TestStoreOf<FrillionFeature>) async {
        await store.send(.activeChanged(true))
        if store.state.phase == .opening { await store.send(.openingFinished) }
        await store.send(.playTapped)
        XCTAssertEqual(store.state.phase, .playing)
    }

    private func answer(_ store: TestStoreOf<FrillionFeature>) -> String {
        "Film Number \(store.state.reel!.current!.movieID)"
    }

    private func solve(_ store: TestStoreOf<FrillionFeature>) async {
        await store.send(.draftChanged(answer(store)))
        await store.send(.submitTapped)
        await store.send(.continueTapped)
    }

    // MARK: The free hint

    func testNoHintAt29Point9ThenExactlyOneAt30() async {
        let world = World(), store = launch(world)
        await start(store)
        await pass(world, 25)
        await store.receive(\.hintNear)
        XCTAssertTrue(store.state.isHintNear, "Flick focuses first")
        await pass(world, 4.9)
        XCTAssertEqual(store.state.reel?.isHintShown, false)
        await pass(world, 0.1)
        await store.receive(\.hintDue)
        XCTAssertEqual(store.state.reel?.isHintShown, true)
        XCTAssertEqual(store.state.reel?.available, 100, "Free")
        XCTAssertEqual(store.state.reel?.current?.clue, 1, "The clue stays")
        await pass(world, 120)
        XCTAssertEqual(store.state.reel?.current?.hints, [1], "Only one")
        await store.send(.exitTapped)
    }

    func testPausingStopsTheHintClockAndResumingNeverDoublesIt() async {
        let world = World(), store = launch(world)
        await start(store)
        await pass(world, 20)
        await store.send(.sheetChanged(.pause))
        await pass(world, 300)
        XCTAssertEqual(store.state.reel?.isHintShown, false)
        await store.send(.sheetChanged(nil))
        await store.send(.activeChanged(false))
        await pass(world, 300)
        await store.send(.activeChanged(true))
        await store.send(.activeChanged(true))
        await pass(world, 9.9)
        XCTAssertEqual(store.state.reel?.isHintShown, false)
        await pass(world, 0.2)
        await store.receive(\.hintDue)
        XCTAssertEqual(store.state.reel?.current?.hints, [1])
        await store.send(.exitTapped)
    }

    func testAnAnswerInTheSameMomentBeatsTheHint() async {
        let world = World(), store = launch(world)
        await start(store)
        let stale = FrillionFeature.ClueID(reel: store.state.reel!.id, film: store.state.reel!.current!.movieID, clue: 1)
        await pass(world, 29.99)
        await store.send(.draftChanged("Something else"))
        await store.send(.submitTapped)
        await store.send(.hintDue(stale))
        XCTAssertEqual(store.state.reel?.current?.clue, 2)
        XCTAssertEqual(store.state.reel?.current?.hints, [], "The old clue's hint is dropped")
        await pass(world, 29.8)
        XCTAssertEqual(store.state.reel?.isHintShown, false, "The new clue starts from zero")
        await pass(world, 0.3)
        await store.receive(\.hintDue)
        XCTAssertEqual(store.state.reel?.current?.hints, [2])
        await store.send(.exitTapped)
    }

    func testAHintNeverTouchesWhatIsBeingTyped() async {
        let world = World(), store = launch(world)
        await start(store)
        await store.send(.draftChanged("film numb"))
        await pass(world, 30.1)
        await store.receive(\.hintDue)
        XCTAssertEqual(store.state.reel?.draft, "film numb")
        await store.send(.draftChanged(answer(store)))
        await store.send(.submitTapped)
        XCTAssertEqual(store.state.reel?.score, 100, "Still worth everything")
        await store.send(.exitTapped)
    }

    // MARK: Saving

    func testLeavingMidClueKeepsTheDraftTheClockAndTheClue() async {
        let world = World(), store = launch(world)
        await start(store)
        await solve(store)
        await store.send(.nextClueTapped)
        await store.send(.draftChanged("half a ti"))
        await pass(world, 18)
        await store.send(.activeChanged(false))
        let saved = store.state.reel

        let again = launch(world)
        await again.send(.activeChanged(true))
        XCTAssertEqual(again.state.phase, .landing, "The curtains don't play twice in a day")
        XCTAssertEqual(again.state.reel?.rounds, saved?.rounds)
        XCTAssertEqual(again.state.reel?.index, 1)
        XCTAssertEqual(again.state.reel?.draft, "half a ti")
        XCTAssertEqual(again.state.reel?.clueSeconds ?? 0, 18, accuracy: 0.01)
        await again.send(.playTapped)
        await pass(world, 12.1)
        await again.receive(\.hintDue)
        XCTAssertEqual(again.state.reel?.current?.hints, [2])
        await again.send(.exitTapped)
    }

    func testAnAwardIsSavedBeforeItsAnimation() async {
        let world = World(), store = launch(world)
        await start(store)
        await store.send(.draftChanged(answer(store)))
        await store.send(.submitTapped)
        await store.send(.submitTapped)
        let again = launch(world)
        await again.send(.activeChanged(true))
        XCTAssertEqual(again.state.reel?.score, 100)
        XCTAssertEqual(again.state.reel?.isRevealing, true, "Reopens on the answer")
        await store.send(.exitTapped)
    }

    func testAStartedReelIsFinishedAfterMidnightThenTodaysIsReady() async {
        let world = World(), store = launch(world)
        await start(store)
        await solve(store)
        let first = store.state.reel!.id
        await store.send(.activeChanged(false))
        world.date.withValue { $0 += 86_400 }
        await store.send(.activeChanged(true))
        XCTAssertEqual(store.state.reel?.id, first)
        for _ in 0..<6 { await solve(store) }
        XCTAssertEqual(store.state.phase, .finale)
        await store.send(.finaleFinished)
        XCTAssertEqual(store.state.phase, .report(first))
        XCTAssertTrue(FrillionCalendar.isReelAvailable(completedOn: store.state.completedOn, now: world.date.value, calendar: calendar), "The new day's reel is still waiting")
        await store.send(.reportClosed)
        XCTAssertNotEqual(store.state.reel?.id, first)
        XCTAssertEqual(store.state.reel?.hasStarted, false)
        XCTAssertTrue(Set(store.state.reel!.rounds.map(\.movieID)).isDisjoint(with: store.state.archive.reel(first)!.rounds.map(\.movieID)))
    }

    func testProfilesKeepSeparateReels() async {
        func account(_ id: String) -> Account { Account(id: id, provider: .local, email: nil, profile: UserProfile(displayName: id, username: id), onboardingCompleted: true, createdAt: Date(timeIntervalSince1970: 0)) }
        let world = World(), a = launch(world, account: account("a"))
        await start(a)
        await solve(a)
        await a.send(.exitTapped)
        let b = launch(world, account: account("b"))
        await b.send(.activeChanged(true))
        XCTAssertEqual(b.state.reel?.score, 0)
        XCTAssertEqual(b.state.reel?.profileID, "b")
        let back = launch(world, account: account("a"))
        await back.send(.activeChanged(true))
        XCTAssertEqual(back.state.reel?.score, 100)
    }

    // MARK: Finishing

    func testAPerfectReelPlaysItsFinaleOnceAndReopensWithoutScoringAgain() async {
        let world = World(), store = launch(world)
        await start(store)
        for _ in 0..<7 { await solve(store) }
        XCTAssertEqual(store.state.phase, .finale)
        XCTAssertEqual(store.state.archive.finales.count, 1, "Recorded even if skipped")
        await store.send(.finaleFinished)
        let day = store.state.dayID
        XCTAssertEqual(store.state.phase, .report(day))
        XCTAssertEqual(store.state.statistics.best, 700)
        XCTAssertEqual(store.state.statistics.currentStreak, 1)
        await store.send(.reportClosed)
        await store.send(.playTapped)
        XCTAssertEqual(store.state.phase, .report(day), "View results")
        await store.send(.continueTapped)
        XCTAssertEqual(store.state.archive.completed.count, 1)
        XCTAssertEqual(store.state.statistics.perfectReels, 1)
        XCTAssertFalse(FrillionCalendar.isReelAvailable(completedOn: store.state.completedOn, now: world.date.value, calendar: calendar))
    }

    func testSkippingAsksFirstAndTheGameHidesTheTabBar() async {
        let world = World(), store = launch(world)
        await start(store)
        XCTAssertTrue(store.state.isImmersive)
        await store.send(.skipFilmTapped)
        XCTAssertEqual(store.state.reel?.isRevealing, false)
        await store.send(.skipFilmCancelled)
        XCTAssertEqual(store.state.reel?.isRevealing, false)
        await store.send(.skipFilmTapped)
        await store.send(.skipFilmConfirmed)
        XCTAssertEqual(store.state.reel?.isRevealing, true)
        XCTAssertEqual(store.state.reel?.score, 0)
        await store.send(.exitTapped)
        XCTAssertFalse(store.state.isImmersive)
    }

    func testSavingAReviewedFilmLeavesTasteAlone() async {
        let world = World(), store = launch(world)
        await start(store)
        let taste = store.state.tasteProfile, pack = Self.library.packs[4]
        await store.send(.saveTapped(pack))
        XCTAssertTrue(store.state.isSaved(pack.id))
        await store.send(.movieTapped(pack))
        XCTAssertEqual(store.state.path.count, 1)
        await solve(store)
        XCTAssertEqual(store.state.tasteProfile, taste)
        XCTAssertTrue(store.state.favorites.isEmpty)
        await store.send(.saveTapped(pack))
        XCTAssertFalse(store.state.isSaved(pack.id))
    }

    // MARK: What ships

    func testEveryShippedFilmIsPlayable() {
        let library = CluePackLibrary.bundled
        XCTAssertGreaterThanOrEqual(library.packs.count, 49, "A week without repeats")
        XCTAssertEqual(CluePackValidator.duplicates(in: library), [])
        for pack in library.packs {
            XCTAssertEqual(CluePackValidator.problems(in: pack), [], pack.title)
            for name in [pack.title] + pack.aliases { XCTAssertEqual(AnswerMatcher.judge(name, pack: pack, known: library.packs), .correct, name) }
            for other in library.packs where other.id != pack.id { XCTAssertNotEqual(AnswerMatcher.judge(other.title, pack: pack, known: library.packs), .correct, "\(other.title) for \(pack.title)") }
        }
        XCTAssertTrue(Set(library.packs.map(\.language)).isSuperset(of: ["en", "te", "hi", "ko"]))
    }

    func testTheValidatorCatchesALeak() {
        var pack = CluePackLibrary.bundled.packs[0]
        pack.clues[2] = "Everyone at the premiere of \(pack.title) was astonished."
        XCTAssertFalse(CluePackValidator.problems(in: pack).isEmpty)
        pack = CluePackLibrary.bundled.packs[0]
        pack.hints[4] = pack.hints[0]
        XCTAssertFalse(CluePackValidator.problems(in: pack).isEmpty, "Repeated hint")
    }

    /// At the largest text setting every award's name still fits the narrowest phone.
    func testAwardNamesFitANarrowPhoneAtTheLargestTextSize() {
        for tier in PerformanceTier.allCases {
            let lettering = AwardLettering(tier: tier, time: 100)
                .fixedSize()
                .environment(StageModel())
                .environment(\.dynamicTypeSize, .accessibility5)
            let width = UIHostingController(rootView: lettering).sizeThatFits(in: CGSize(width: 5000, height: 5000)).width
            XCTAssertGreaterThan(width, 100, tier.title)
            // 375 points, less the screen's own margins.
            XCTAssertLessThanOrEqual(width, 375 - 48 - 16, tier.title)
        }
    }
}
