import ComposableArchitecture
import XCTest

@testable import FRAME

/// FRAME Intelligence, the screens of its tools: Aftertaste, Prediction Lab, Blind Premiere and where they
/// connect. All data here is synthetic and exists only in these tests.
@MainActor
final class IntelligenceLabFeatureTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func temporaryClient() -> IntelligenceClient {
        .store(IntelligenceStore(root: URL.temporaryDirectory.appending(component: "IntelligenceLabFeatures-\(UUID().uuidString)")))
    }

    private func title(_ id: Int, _ name: String, genres: [Genre] = [.drama], synopsis: String? = nil) -> Title {
        Title(
            id: .tmdb(.movie, id), name: name, year: 2016, runtimeMinutes: 116, genres: genres,
            directors: ["Director \(id % 4)"],
            synopsis: synopsis ?? "A determined linguist must find a way to talk with visitors before the world turns on itself.",
            originalLanguageCode: "en",
            artwork: .generated(seed: "\(id)", poster: RemoteImage(small: URL(string: "https://image.tmdb.org/t/p/w342/\(id).jpg")!, large: URL(string: "https://image.tmdb.org/t/p/w780/\(id).jpg")!))
        )
    }

    private func details(_ film: Title, certification: String? = "PG-13") -> TitleDetails {
        TitleDetails(
            title: film, tagline: nil, status: nil, certification: certification, cast: [], crew: [], creators: [],
            trailers: [], seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil, similar: [],
            recommendations: [], countries: [], spokenLanguages: []
        )
    }

    private struct Scheduled: Equatable, Sendable {
        var id: String
        var date: Date
    }

    // MARK: Aftertaste questions

    private func aftertasteStore(
        _ state: AftertasteFeature.State,
        client: IntelligenceClient,
        permission: Bool = true,
        asked: LockedBox<Int> = LockedBox(0),
        scheduled: LockedBox<[Scheduled]> = LockedBox([]),
        cancelled: LockedBox<[String]> = LockedBox([])
    ) -> TestStoreOf<AftertasteFeature> {
        let store = TestStore(initialState: state) { AftertasteFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.notificationClient.requestAuthorization = {
                asked.value += 1
                return permission
            }
            $0.notificationClient.schedule = { id, _, _, date in scheduled.value.append(Scheduled(id: id, date: date)) }
            $0.notificationClient.cancel = { cancelled.value += $0 }
            $0.date.now = now
            $0.calendar = utc
            $0.dismiss = DismissEffect {}
        }
        store.exhaustivity = .off
        return store
    }

    func testAnsweringAfterWatchingSavesOnlyWhatYouAnswered() async throws {
        let client = temporaryClient()
        let scheduled = LockedBox<[Scheduled]>([])
        let film = title(1, "Arrival")
        let store = aftertasteStore(AftertasteFeature.State(mode: .initial(film, watchedAt: now)), client: client, scheduled: scheduled)

        await store.send(.binding(.set(\.entertaining, 5)))
        await store.send(.binding(.set(\.watchAgain, .yes)))
        await store.send(.saveTapped)
        await store.receive(\.saved)

        let saved = await client.aftertaste(.guest)
        let record = try XCTUnwrap(saved.first)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(record.initial.entertaining, 5)
        XCTAssertEqual(record.initial.watchAgain, .yes)
        XCTAssertNil(record.initial.invested, "Unanswered stays unanswered")
        XCTAssertNil(record.initial.satisfying)
        XCTAssertTrue(record.reminderScheduled)
        XCTAssertEqual(scheduled.value, [Scheduled(id: AftertasteService.reminderID(for: film.id), date: record.followUpDue)])
    }

    func testWithoutPermissionThereIsNoReminder() async throws {
        let client = temporaryClient()
        let scheduled = LockedBox<[Scheduled]>([])
        let store = aftertasteStore(AftertasteFeature.State(mode: .initial(title(1, "A"), watchedAt: now)), client: client, permission: false, scheduled: scheduled)
        await store.send(.binding(.set(\.satisfying, 3)))
        await store.send(.saveTapped)
        await store.receive(\.saved)
        let saved = await client.aftertaste(.guest)
        XCTAssertEqual(saved.first?.reminderScheduled, false)
        XCTAssertTrue(scheduled.value.isEmpty)
    }

    func testTurningTheReminderOffNeverAsks() async {
        let asked = LockedBox(0)
        let store = aftertasteStore(AftertasteFeature.State(mode: .initial(title(1, "A"), watchedAt: now)), client: temporaryClient(), asked: asked)
        await store.send(.binding(.set(\.invested, 4)))
        await store.send(.binding(.set(\.remindMe, false)))
        await store.send(.saveTapped)
        await store.receive(\.saved)
        XCTAssertEqual(asked.value, 0, "No permission prompt unless you want a reminder")
    }

    func testNotNowAndNoAnswersSaveNothing() async {
        let client = temporaryClient()
        let store = aftertasteStore(AftertasteFeature.State(mode: .initial(title(1, "A"), watchedAt: now)), client: client)
        await store.send(.saveTapped)
        await store.send(.notNowTapped)
        await store.finish()
        let saved = await client.aftertaste(.guest)
        XCTAssertTrue(saved.isEmpty)
    }

    func testTheReminderChoiceStartsFromYourSetting() async throws {
        let client = temporaryClient()
        try await client.saveSettings(IntelligenceSettings(aftertasteReminders: false), .guest)
        let store = aftertasteStore(AftertasteFeature.State(mode: .initial(title(1, "A"), watchedAt: now)), client: client)
        await store.send(.task)
        await store.receive(\.settingsLoaded)
        XCTAssertFalse(store.state.remindMe)
    }

    private func savedRecord(_ film: Title, client: IntelligenceClient, watched: Date, reminder: Bool = true) async throws -> AftertasteRecord {
        var record = AftertasteService.record(for: film, watchedAt: watched, initial: AftertasteInitial(entertaining: 4, answeredAt: watched), calendar: utc)
        record.reminderScheduled = reminder
        try await client.saveAftertaste(record, .guest)
        return record
    }

    func testAnsweringTheFollowUpCompletesTheRecord() async throws {
        let client = temporaryClient()
        let cancelled = LockedBox<[String]>([])
        let record = try await savedRecord(title(2, "Dune"), client: client, watched: now.addingTimeInterval(-8 * day))
        let store = aftertasteStore(AftertasteFeature.State(mode: .followUp(record)), client: client, cancelled: cancelled)
        await store.send(.binding(.set(\.thoughtAbout, .often)))
        await store.send(.binding(.set(\.memorable, 5)))
        await store.send(.saveTapped)
        await store.receive(\.saved)
        let saved = await client.aftertaste(.guest)
        XCTAssertEqual(saved.first?.followUp?.thoughtAbout, .often)
        XCTAssertEqual(saved.first?.followUp?.memorable, 5)
        XCTAssertNil(saved.first?.followUp?.opinion)
        XCTAssertEqual(saved.first?.initial.entertaining, 4, "The first answers stay")
        XCTAssertEqual(cancelled.value, [AftertasteService.reminderID(for: record.id)])
    }

    // MARK: Aftertaste history

    func testHistoryShowsReadyAndUpcomingFollowUps() async throws {
        let client = temporaryClient()
        _ = try await savedRecord(title(1, "Ready"), client: client, watched: now.addingTimeInterval(-9 * day))
        _ = try await savedRecord(title(2, "Later"), client: client, watched: now.addingTimeInterval(-2 * day))
        let store = TestStore(initialState: AftertasteHistoryFeature.State()) { AftertasteHistoryFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.loaded)
        XCTAssertEqual(store.state.ready.map(\.title.name), ["Ready"])
        XCTAssertEqual(store.state.upcoming.map(\.title.name), ["Later"])

        await store.send(.followUpTapped(.tmdb(.movie, 1)))
        XCTAssertEqual(store.state.followUp?.isFollowUp, true)
        XCTAssertEqual(store.state.followUp?.titleName, "Ready")
    }

    func testTurningRemindersOffCancelsThePendingOnes() async throws {
        let client = temporaryClient()
        let cancelled = LockedBox<[String]>([])
        let pending = try await savedRecord(title(1, "Pending"), client: client, watched: now.addingTimeInterval(-2 * day))
        let store = TestStore(initialState: AftertasteHistoryFeature.State()) { AftertasteHistoryFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.notificationClient.cancel = { cancelled.value += $0 }
            $0.date.now = now
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.loaded)
        await store.send(.remindersToggled(false))
        await store.finish()
        XCTAssertEqual(cancelled.value, [AftertasteService.reminderID(for: pending.id)])
        let settings = await client.settings(.guest)
        let saved = await client.aftertaste(.guest)
        XCTAssertFalse(settings.aftertasteReminders)
        XCTAssertEqual(saved.first?.reminderScheduled, false)
        XCTAssertFalse(store.state.settings.aftertasteReminders)
    }

    func testSkippingAFollowUp() async throws {
        let client = temporaryClient()
        let record = try await savedRecord(title(1, "Skip"), client: client, watched: now.addingTimeInterval(-9 * day))
        let store = TestStore(initialState: AftertasteHistoryFeature.State()) { AftertasteHistoryFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.loaded)
        await store.send(.skipFollowUpTapped(record.id))
        await store.finish()
        XCTAssertTrue(store.state.ready.isEmpty)
        let saved = await client.aftertaste(.guest)
        XCTAssertEqual(saved.first?.followUpDismissed, true)
    }

    // MARK: Prediction Lab

    private func prediction(_ film: Title, created: Date, taste: Double) -> PredictionRecord {
        PredictionRecord(title: TitleSnapshot(film), createdAt: created, primary: .taste, estimates: [.average: 6, .taste: taste], uncertainty: 1.1, evidence: [PredictionEvidence(key: "genre:drama", points: 0.8)], trainingCount: 4, actual: nil, ratedAt: nil)
    }

    func testTheLabScoresPredictionsOnlyAgainstLaterRatings() async throws {
        let client = temporaryClient()
        let rated = title(1, "Rated"), sealed = title(2, "Sealed")
        try await client.savePrediction(prediction(rated, created: now.addingTimeInterval(-3 * day), taste: 7), .guest)
        try await client.savePrediction(prediction(sealed, created: now.addingTimeInterval(-day), taste: 8), .guest)
        @Shared(.ratings) var ratings
        $ratings.withLock { $0 = [PersonalRating(title: rated, value: 9, ratedAt: now), PersonalRating(title: title(3, "Other"), value: 5, ratedAt: now), PersonalRating(title: title(4, "Another"), value: 6, ratedAt: now)] }

        let store = TestStore(initialState: PredictionLabFeature.State()) { PredictionLabFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.loaded)
        XCTAssertTrue(store.state.isLoaded)
        XCTAssertEqual(store.state.report.evaluated.map(\.title.name), ["Rated"])
        XCTAssertEqual(store.state.report.pending.map(\.title.name), ["Sealed"])
        XCTAssertEqual(store.state.report.byModel[.taste]?.mae ?? 0, 2, accuracy: 0.0001)
        XCTAssertEqual(store.state.ratingsNeeded, 0)
    }

    func testNewViewersAreToldHowManyRatingsAreNeeded() {
        let state = PredictionLabFeature.State()
        XCTAssertEqual(state.ratingsNeeded, 3)
    }

    func testSayingAFeatureWasNotAFactorRecordsACorrection() async {
        let client = temporaryClient()
        let store = TestStore(initialState: PredictionLabFeature.State()) { PredictionLabFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
            $0.uuid = .incrementing
        }
        store.exhaustivity = .off
        await store.send(.notAFactorTapped("genre:horror"))
        await store.finish()
        XCTAssertTrue(store.state.corrected.contains("genre:horror"))
        let events = await client.events(.guest)
        XCTAssertEqual(events.map(\.kind), [.wrongReason(feature: "genre:horror")])
    }

    // MARK: Blind Premiere

    private func blindStore(client: IntelligenceClient, catalog: [Title], failing: Bool = false, hasCinema: Bool = true, trailers: [Trailer] = [], synced: LockedBox<[LibraryChange]> = LockedBox([])) -> TestStoreOf<BlindPremiereFeature> {
        var catalogClient = CatalogClient.unconfigured
        catalogClient.list = { _, _ in
            if failing { throw BackendError.notConfigured }
            return Page(items: catalog, page: 1, totalPages: 1, totalResults: catalog.count)
        }
        catalogClient.details = { id in
            guard let film = catalog.first(where: { $0.id == id }) else { throw BackendError.notConfigured }
            return TitleDetails(
                title: film, tagline: nil, status: nil, certification: "R", cast: [], crew: [], creators: [],
                trailers: trailers, seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil, similar: [],
                recommendations: [], countries: [], spokenLanguages: []
            )
        }
        let store = TestStore(initialState: BlindPremiereFeature.State()) { BlindPremiereFeature() } withDependencies: {
            $0.catalogClient = catalogClient
            $0.intelligenceClient = client
            $0.librarySync.record = { synced.value.append($0) }
            $0.cinemaCheck.isAvailable = { _ in hasCinema }
            $0.withRandomNumberGenerator = WithRandomNumberGenerator(SplitMix64(seed: 3))
            $0.date.now = now
            $0.uuid = .incrementing
            $0.dismiss = DismissEffect {}
        }
        store.exhaustivity = .off
        return store
    }

    func testABlindSessionRevealsOnlyAfterYouChooseAndKeepsBothAnswers() async throws {
        let client = temporaryClient()
        let catalog = (1...8).map { title($0, "Mystery \($0)", genres: $0.isMultiple(of: 2) ? [.horror] : [.drama]) }
        @Shared(.favorites) var favorites
        $favorites.withLock { $0 = [SavedTitle(title: catalog[0], addedAt: now)] }
        let store = blindStore(client: client, catalog: catalog)

        await store.send(.task)
        await store.receive(\.cardsLoaded)
        XCTAssertEqual(store.state.phase, .choosing)
        XCTAssertFalse(store.state.cards.isEmpty)
        XCTAssertLessThanOrEqual(store.state.cards.count, BlindPremiereFeature.sessionLength)
        XCTAssertFalse(store.state.cards.contains { $0.id == catalog[0].id }, "Never a title you already know")
        XCTAssertEqual(store.state.current?.contentRating, "Rated R (US)")

        await store.send(.cinemaTapped)
        XCTAssertNil(store.state.cinema, "No peeking: the cinema opens after the reveal")

        await store.send(.interestChosen(.curious))
        XCTAssertEqual(store.state.phase, .revealed)
        await store.receive(\.cinemaChecked)
        await store.send(.afterChosen(.wouldWatch))
        let revealed = try XCTUnwrap(store.state.current)
        await store.send(.cinemaTapped)
        XCTAssertEqual(store.state.cinema?.film.id, revealed.id)
        await store.send(.cinema(.dismiss))

        await store.send(.nextTapped)
        await store.finish()
        XCTAssertEqual(store.state.index, 1)
        XCTAssertEqual(store.state.phase, .choosing)
        let responses = await client.blindResponses(.guest)
        XCTAssertEqual(responses.count, 1)
        XCTAssertEqual(responses.first?.title.id, revealed.id)
        XCTAssertEqual(responses.first?.before, .curious)
        XCTAssertEqual(responses.first?.after, .wouldWatch)
    }

    func testABlindPremiereTrailerThatWouldNotPlayTakesTheCinemaAway() async {
        let store = blindStore(client: temporaryClient(), catalog: [title(1, "One")])
        await store.send(.task)
        await store.receive(\.cardsLoaded)
        await store.send(.interestChosen(.wouldWatch))
        await store.receive(\.cinemaChecked)
        await store.send(.cinemaTapped)
        await store.send(\.cinema.resolveFailed, .noMetadata)
        await store.send(\.cinema.dismiss)
        XCTAssertNil(store.state.cinema)
        XCTAssertFalse(store.state.isCinemaAvailable)
        await store.finish()
    }

    func testTheRevealOffersTheCinemaOnlyForAVerifiedTrailerAndTheTrailerOtherwise() async {
        let trailer = Trailer(id: "t", name: "Official Trailer", kind: "Trailer", url: URL(string: "https://www.youtube.com/watch?v=zyv19bg0scg")!, thumbnailURL: nil, isOfficial: true, youtubeKey: "zyv19bg0scg")
        let store = blindStore(client: temporaryClient(), catalog: [title(1, "One")], hasCinema: false, trailers: [trailer])
        await store.send(.task)
        await store.receive(\.cardsLoaded)
        await store.send(.trailerTapped)
        XCTAssertNil(store.state.trailerPlayer, "No peeking at the trailer either")
        await store.send(.interestChosen(.wouldWatch))
        await store.receive(\.cinemaChecked)
        XCTAssertFalse(store.state.isCinemaAvailable)
        await store.send(.cinemaTapped)
        XCTAssertNil(store.state.cinema)
        await store.send(.trailerTapped)
        XCTAssertEqual(store.state.trailerPlayer?.selected, trailer)
    }

    func testSavingAfterTheRevealAddsToYourWatchlist() async {
        let synced = LockedBox<[LibraryChange]>([])
        let store = blindStore(client: temporaryClient(), catalog: [title(1, "One")], synced: synced)
        await store.send(.task)
        await store.receive(\.cardsLoaded)
        await store.send(.watchlistTapped)
        XCTAssertTrue(store.state.watchlist.isEmpty, "Hidden titles can't be saved yet")
        await store.send(.interestChosen(.wouldWatch))
        await store.send(.watchlistTapped)
        await store.finish()
        XCTAssertEqual(store.state.watchlist.map(\.id), [.tmdb(.movie, 1)])
        XCTAssertEqual(synced.value, [.watchlist(.tmdb(.movie, 1), added: true, at: now)])
    }

    func testFinishingShowsPatternsOnceThereAreEnoughAnswers() async throws {
        let client = temporaryClient()
        for index in 0..<4 {
            try await client.saveBlindResponse(BlindPremiereResponse(id: UUID(), title: TitleSnapshot(title(50 + index, "Old \(index)", genres: [.horror])), before: .wouldWatch, after: .curious, createdAt: now), .guest)
        }
        let store = blindStore(client: client, catalog: [title(1, "Only")])
        await store.send(.task)
        await store.receive(\.cardsLoaded)
        await store.send(.interestChosen(.notForMe))
        await store.send(.nextTapped)
        await store.receive(\.insightsLoaded)
        XCTAssertEqual(store.state.phase, .finished)
        XCTAssertEqual(store.state.totalAnswers, 5)
        XCTAssertEqual(store.state.insights?.changedMind, 4)
    }

    func testACatalogFailureExplainsAndCanRetry() async {
        let store = blindStore(client: temporaryClient(), catalog: [], failing: true)
        await store.send(.task)
        await store.receive(\.loadFailed)
        guard case .failed = store.state.phase else { return XCTFail("Expected a failure message") }
    }

    func testBlindPremiereOpensFromDiscover() async {
        let store = TestStore(initialState: DiscoverFeature.State()) { DiscoverFeature() }
        store.exhaustivity = .off
        await store.send(.blindPremiereTapped)
        XCTAssertNotNil(store.state.blindPremiere)
    }

    // MARK: Movie page

    private func ratedLibrary(count: Int, ratedAt: Date) -> [PersonalRating] {
        (0..<count).map { PersonalRating(title: title(900 + $0, "Seen \($0)", genres: $0.isMultiple(of: 2) ? [.drama] : [.comedy]), value: $0.isMultiple(of: 2) ? 9 : 4, ratedAt: ratedAt) }
    }

    func testAPredictionIsMadeBeforeYouRateAndStaysSealedUntilYouDo() async throws {
        let client = temporaryClient()
        let film = title(10, "Upcoming Drama")
        @Shared(.ratings) var ratings
        $ratings.withLock { $0 = IdentifiedArray(uniqueElements: ratedLibrary(count: 4, ratedAt: now.addingTimeInterval(-30 * day))) }
        let store = TestStore(initialState: TitleDetailFeature.State(title: film)) { TitleDetailFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
            $0.calendar = utc
        }
        store.exhaustivity = .off

        await store.send(.detailsLoaded(details(film)))
        await store.receive(\.predictionLoaded)
        XCTAssertTrue(store.state.isPredictionSealed)
        XCTAssertNil(store.state.revealedPrediction, "Hidden until you rate, so it can't sway you")
        let saved = await client.predictions(.guest)
        XCTAssertEqual(saved.map(\.id), [film.id])

        await store.send(.ratingSelected(8))
        XCTAssertFalse(store.state.isPredictionSealed)
        XCTAssertEqual(store.state.revealedPrediction?.actual, 8)
        await store.finish()
    }

    func testNoNewPredictionForATitleYouAlreadyRated() async {
        let client = temporaryClient()
        let film = title(11, "Seen It")
        @Shared(.ratings) var ratings
        $ratings.withLock {
            $0 = IdentifiedArray(uniqueElements: ratedLibrary(count: 4, ratedAt: now.addingTimeInterval(-30 * day)) + [PersonalRating(title: film, value: 7, ratedAt: now.addingTimeInterval(-day))])
        }
        let store = TestStore(initialState: TitleDetailFeature.State(title: film)) { TitleDetailFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
            $0.calendar = utc
        }
        store.exhaustivity = .off
        await store.send(.detailsLoaded(details(film)))
        await store.finish()
        XCTAssertNil(store.state.prediction)
        let saved = await client.predictions(.guest)
        XCTAssertTrue(saved.isEmpty, "A prediction after the fact would be cheating")
    }

    func testNoPredictionsBeforeThreeRatings() async {
        let client = temporaryClient()
        @Shared(.ratings) var ratings
        $ratings.withLock { $0 = IdentifiedArray(uniqueElements: ratedLibrary(count: 2, ratedAt: now.addingTimeInterval(-day))) }
        let film = title(12, "Too Soon")
        let store = TestStore(initialState: TitleDetailFeature.State(title: film)) { TitleDetailFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
            $0.calendar = utc
        }
        store.exhaustivity = .off
        await store.send(.detailsLoaded(details(film)))
        await store.finish()
        let saved = await client.predictions(.guest)
        XCTAssertTrue(saved.isEmpty)
    }

    func testSeriesDontOpenAftertaste() async {
        let show = Title(id: .tmdb(.series, 5), name: "Show", artwork: .generated(seed: "5"))
        let store = TestStore(initialState: TitleDetailFeature.State(title: show)) { TitleDetailFeature() } withDependencies: {
            $0.date.now = now
            $0.uuid = .incrementing
        }
        store.exhaustivity = .off
        await store.send(.markWatchedButtonTapped)
        XCTAssertNil(store.state.aftertaste)
    }

    // MARK: Hub

    func testTheHubSummarizesEachFeature() async throws {
        let client = temporaryClient()
        _ = try await savedRecord(title(1, "Ready"), client: client, watched: now.addingTimeInterval(-9 * day))
        try await client.savePrediction(prediction(title(2, "Sealed"), created: now, taste: 7), .guest)
        try await client.saveBlindResponse(BlindPremiereResponse(id: UUID(), title: TitleSnapshot(title(3, "Blind")), before: .curious, after: .curious, createdAt: now), .guest)
        let store = TestStore(initialState: IntelligenceHubFeature.State()) { IntelligenceHubFeature() } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.summaryLoaded)
        XCTAssertEqual(store.state.summary, IntelligenceHubFeature.FeatureSummary(aftertasteCount: 1, readyFollowUps: 1, predictionsEvaluated: 0, predictionsSealed: 1, blindAnswers: 1))

        await store.send(.blindPremiereTapped)
        XCTAssertNotNil(store.state.blindPremiere)
    }
}
