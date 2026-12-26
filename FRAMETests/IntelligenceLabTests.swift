import ComposableArchitecture
import XCTest

@testable import FRAME

/// FRAME Intelligence, the logic behind its tools: Aftertaste, Prediction Lab and Blind Premiere. All data here
/// is synthetic and exists only in these tests.
final class IntelligenceLabTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ dayOfMonth: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: hour, minute: minute))!
    }

    private var now: Date { date(2026, 12, 19) }

    private func title(
        _ id: Int,
        _ name: String,
        genres: [Genre] = [.drama],
        directors: [String] = [],
        year: Int? = 2015,
        runtime: Int? = 118,
        synopsis: String = "A determined engineer must find a way home after a storm strands the crew far from the coast."
    ) -> Title {
        Title(
            id: .tmdb(.movie, id), name: name, year: year, runtimeMinutes: runtime, genres: genres,
            directors: directors, synopsis: synopsis, originalLanguageCode: "en",
            artwork: .generated(seed: "\(id)", poster: RemoteImage(small: URL(string: "https://image.tmdb.org/t/p/w342/\(id).jpg")!, large: URL(string: "https://image.tmdb.org/t/p/w780/\(id).jpg")!))
        )
    }

    // MARK: Aftertaste

    func testTheFollowUpOpensAWeekLaterInTheEvening() {
        XCTAssertEqual(AftertasteService.followUpDue(after: date(2026, 12, 19, 22, 30), calendar: calendar), date(2026, 12, 26, 19))
        XCTAssertEqual(AftertasteService.followUpDue(after: date(2026, 12, 19, 9, 5), calendar: calendar), date(2026, 12, 26, 19))
    }

    private func record(
        _ film: Title,
        entertaining: Int? = nil, invested: Int? = nil, satisfying: Int? = nil,
        watchAgain: Answer3? = nil, recommend: Answer3? = nil,
        followUp: AftertasteFollowUp? = nil
    ) -> AftertasteRecord {
        var record = AftertasteService.record(
            for: film, watchedAt: now,
            initial: AftertasteInitial(entertaining: entertaining, invested: invested, satisfying: satisfying, watchAgain: watchAgain, recommend: recommend, answeredAt: now),
            calendar: calendar
        )
        record.followUp = followUp
        return record
    }

    func testTheFollowUpIsReadyOnlyWhenDueAndUnanswered() {
        var record = record(title(1, "Fixture"), entertaining: 4)
        XCTAssertEqual(record.followUpDue, date(2026, 12, 26, 19))
        XCTAssertFalse(AftertasteService.isFollowUpReady(record, now: date(2026, 12, 26, 18)))
        XCTAssertTrue(AftertasteService.isFollowUpReady(record, now: date(2026, 12, 26, 19)))
        record.followUpDismissed = true
        XCTAssertFalse(AftertasteService.isFollowUpReady(record, now: date(2027, 1, 5)))
        record.followUpDismissed = false
        record.followUp = AftertasteFollowUp(thoughtAbout: .often, answeredAt: date(2026, 12, 27))
        XCTAssertFalse(AftertasteService.isFollowUpReady(record, now: date(2027, 1, 5)), "Answered once")
    }

    func testMeasuresComeOnlyFromAnswers() throws {
        let early = AftertasteService.measures(record(title(1, "F"), entertaining: 5, satisfying: 3, watchAgain: .maybe))
        XCTAssertEqual(try XCTUnwrap(early.initialEnjoyment), 0.75, accuracy: 0.0001)
        XCTAssertNil(early.emotionalImpact, "Not answered, not guessed")
        XCTAssertNil(early.lastingImpact, "Needs the follow-up")
        XCTAssertNil(early.memorability)
        XCTAssertEqual(try XCTUnwrap(early.rewatchInterest), 0.5, accuracy: 0.0001)

        let later = AftertasteService.measures(record(
            title(1, "F"), invested: 4, watchAgain: .yes,
            followUp: AftertasteFollowUp(thoughtAbout: .often, opinion: .improved, recommendNow: .yes, watchAgainNow: .no, memorable: 4, answeredAt: now)
        ))
        XCTAssertEqual(try XCTUnwrap(later.emotionalImpact), 0.75, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(later.lastingImpact), 1, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(later.memorability), 0.75, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(later.rewatchInterest), 0, accuracy: 0.0001, "The latest answer wins")
    }

    func testCollectionsComeFromYourAnswers() {
        let stayed = record(title(1, "Stayed"), entertaining: 3, followUp: AftertasteFollowUp(thoughtAbout: .often, opinion: .same, recommendNow: .yes, answeredAt: now))
        let grew = record(title(2, "Grew"), recommend: .no, followUp: AftertasteFollowUp(opinion: .improved, answeredAt: now))
        let memorable = record(title(3, "Memorable"), followUp: AftertasteFollowUp(memorable: 5, answeredAt: now))
        let rewatch = record(title(4, "Rewatch"), entertaining: 4, watchAgain: .yes)
        let unexpected = record(title(5, "Unexpected", genres: [.horror]), entertaining: 5, satisfying: 5)
        let plain = record(title(6, "Plain"), entertaining: 2)
        let collections = AftertasteService.collections([stayed, grew, memorable, rewatch, unexpected, plain], favoriteGenres: [.drama, .comedy])
        func names(_ kind: AftertasteCollection.Kind) -> [String] {
            collections.first { $0.kind == kind }?.records.map(\.title.name) ?? []
        }
        XCTAssertEqual(names(.stayedWithYou), ["Stayed"])
        XCTAssertEqual(names(.appreciatedMore), ["Grew"])
        XCTAssertEqual(names(.mostMemorable), ["Memorable"])
        XCTAssertEqual(names(.mostRewatchable), ["Rewatch"])
        XCTAssertEqual(names(.unexpectedFavorites), ["Unexpected"])
        XCTAssertFalse(collections.contains { $0.records.contains { $0.title.name == "Plain" } })
    }

    func testNoAnswersNoCollections() {
        XCTAssertTrue(AftertasteService.collections([], favoriteGenres: []).isEmpty)
        let unanswered = record(title(1, "F"))
        XCTAssertTrue(AftertasteService.collections([unanswered], favoriteGenres: []).isEmpty)
    }

    func testReminderIDsAreStablePerTitle() {
        XCTAssertEqual(AftertasteService.reminderID(for: .tmdb(.movie, 42)), "aftertaste.tmdb:movie:42")
    }

    // MARK: Prediction Lab

    private func example(_ film: Title, _ rating: Double, daysAgo: Double = 10) -> RatedExample {
        RatedExample(titleID: film.id, vector: SimilarityEngine.vector(for: MovieTraitService.traits(for: film, now: now)), rating: rating, date: now.addingTimeInterval(-daysAgo * day))
    }

    private func signals(for examples: [(Title, Int)]) -> [TasteSignal] {
        examples.map { film, rating in
            TasteSignal(kind: .rating(rating), vector: SimilarityEngine.vector(for: MovieTraitService.traits(for: film, now: now)), label: film.name, date: now.addingTimeInterval(-10 * day), titleID: film.id)
        }
    }

    private var sciFi: [Title] { (0..<8).map { title(100 + $0, "Space \($0)", genres: [.scienceFiction, .adventure], directors: ["Director \($0 % 3)"]) } }
    private var comedies: [Title] { (0..<8).map { title(200 + $0, "Laugh \($0)", genres: [.comedy, .romance], directors: ["Funny \($0 % 3)"]) } }

    func testNoPredictionUntilThreeRatings() {
        let rated = [(sciFi[0], 9), (comedies[0], 4)]
        XCTAssertNil(PredictionEngine.predict(target: MovieTraitService.traits(for: sciFi[5], now: now), examples: rated.map { example($0.0, Double($0.1)) }, signals: signals(for: rated), now: now))
    }

    func testThePredictionStartsWithYourAverageAndTaste() throws {
        let rated = [(sciFi[0], 9), (sciFi[1], 9), (sciFi[2], 8), (comedies[0], 4), (comedies[1], 3)]
        let examples = rated.map { example($0.0, Double($0.1)) }
        let liked = try XCTUnwrap(PredictionEngine.predict(target: MovieTraitService.traits(for: sciFi[6], now: now), examples: examples, signals: signals(for: rated), now: now))
        let disliked = try XCTUnwrap(PredictionEngine.predict(target: MovieTraitService.traits(for: comedies[6], now: now), examples: examples, signals: signals(for: rated), now: now))
        XCTAssertEqual(liked.primary, .taste)
        XCTAssertEqual(try XCTUnwrap(liked.estimates[.average]), 6.6, accuracy: 0.0001)
        XCTAssertGreaterThan(liked.predicted, 6.6)
        XCTAssertLessThan(disliked.predicted, 6.6)
        XCTAssertTrue((1...10).contains(liked.predicted))
        XCTAssertGreaterThan(liked.uncertainty, 0)
        XCTAssertFalse(liked.evidence.isEmpty)
        XCTAssertEqual(liked.trainingCount, 5)
        XCTAssertEqual(liked.createdAt, now)
        XCTAssertNil(liked.actual)
        XCTAssertNil(liked.estimates[.ridge], "Too few ratings for regression")
    }

    func testRegressionTakesOverWithEnoughRatings() throws {
        let rated = sciFi.prefix(7).map { ($0, 9) } + comedies.prefix(7).map { ($0, 3) }
        let examples = rated.map { example($0.0, Double($0.1)) }
        let prediction = try XCTUnwrap(PredictionEngine.predict(target: MovieTraitService.traits(for: sciFi[7], now: now), examples: examples, signals: signals(for: rated), now: now))
        XCTAssertEqual(prediction.primary, .ridge)
        XCTAssertEqual(Set(prediction.estimates.keys), [.average, .taste, .ridge])
        XCTAssertGreaterThan(try XCTUnwrap(prediction.estimates[.ridge]), 7)
        XCTAssertTrue(prediction.evidence.contains { $0.key == "genre:scienceFiction" && $0.points > 0 })
    }

    func testRidgeSolvesAKnownSystem() throws {
        let exact = try XCTUnwrap(PredictionEngine.ridge(rows: [[1, 0], [0, 1], [1, 1]], targets: [1, 2, 3], lambda: 0))
        XCTAssertEqual(exact[0], 1, accuracy: 0.0001)
        XCTAssertEqual(exact[1], 2, accuracy: 0.0001)
        let shrunk = try XCTUnwrap(PredictionEngine.ridge(rows: [[1, 0], [0, 1], [1, 1]], targets: [1, 2, 3], lambda: 5))
        XCTAssertLessThan(abs(shrunk[1]), 2, "Regularization pulls toward zero")
        XCTAssertNil(PredictionEngine.ridge(rows: [], targets: [], lambda: 1))
    }

    func testPredictionsIgnoreRatingsFromTheFuture() throws {
        let rated = [(sciFi[0], 9), (sciFi[1], 8), (comedies[0], 3)]
        var examples = rated.map { example($0.0, Double($0.1)) }
        examples.append(example(comedies[1], 2, daysAgo: -3))
        let prediction = try XCTUnwrap(PredictionEngine.predict(target: MovieTraitService.traits(for: sciFi[4], now: now), examples: examples, signals: signals(for: rated), now: now))
        XCTAssertEqual(prediction.trainingCount, 3)
    }

    private func prediction(_ film: Title, created: Date, estimates: [PredictionModel: Double], primary: PredictionModel = .taste, evidence: [PredictionEvidence] = [], actual: Int? = nil) -> PredictionRecord {
        PredictionRecord(title: TitleSnapshot(film), createdAt: created, primary: primary, estimates: estimates, uncertainty: 1.2, evidence: evidence, trainingCount: 5, actual: actual, ratedAt: nil)
    }

    func testOnlyRatingsGivenAfterThePredictionCount() {
        let film = sciFi[0]
        let made = prediction(film, created: now, estimates: [.average: 6, .taste: 7])
        let before = PredictionEvaluator.reconcile([made], ratings: [PersonalRating(title: film, value: 9, ratedAt: now.addingTimeInterval(-60))])
        XCTAssertNil(before[0].actual, "A rating from before the prediction can't evaluate it")
        let after = PredictionEvaluator.reconcile([made], ratings: [PersonalRating(title: film, value: 9, ratedAt: now.addingTimeInterval(60))])
        XCTAssertEqual(after[0].actual, 9)
        XCTAssertEqual(after[0].ratedAt, now.addingTimeInterval(60))
        XCTAssertNil(PredictionEvaluator.reconcile(after, ratings: [])[0].actual, "Removed ratings drop out")
    }

    func testTheReportComparesModelsHonestly() throws {
        let records = [
            prediction(sciFi[0], created: now, estimates: [.average: 6, .taste: 8], actual: 9),
            prediction(sciFi[1], created: now.addingTimeInterval(day), estimates: [.average: 6, .taste: 7], actual: 7),
            prediction(comedies[0], created: now.addingTimeInterval(2 * day), estimates: [.average: 6, .taste: 5], actual: 2),
            prediction(comedies[1], created: now.addingTimeInterval(3 * day), estimates: [.average: 6, .taste: 4]),
        ]
        let report = PredictionEvaluator.report(records)
        XCTAssertEqual(report.evaluated.count, 3)
        XCTAssertEqual(report.pending.map(\.title.name), ["Laugh 1"])
        let taste = try XCTUnwrap(report.byModel[.taste])
        XCTAssertEqual(taste.count, 3)
        XCTAssertEqual(taste.mae, (1 + 0 + 3) / 3, accuracy: 0.0001)
        XCTAssertEqual(taste.rmse, ((1 + 0 + 9) / 3.0).squareRoot(), accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(report.byModel[.average]).mae, (3 + 1 + 4) / 3, accuracy: 0.0001)
        XCTAssertEqual(report.largestMistakes.first?.title.name, "Laugh 0")
        let nearMiss = PredictionEvaluator.report([prediction(sciFi[2], created: now, estimates: [.average: 6, .taste: 6.96], actual: 7)])
        XCTAssertTrue(nearMiss.largestMistakes.isEmpty, "Under a point off isn't a mistake worth listing")
        XCTAssertEqual(report.byVersion.map(\.label), ["taste-affinity-1"])
        XCTAssertEqual(report.byGenre.first { $0.label == "Science Fiction" }?.count, 2)
        XCTAssertNil(report.byGenre.first { $0.label == "Comedy" }, "One prediction isn't a pattern")
        XCTAssertEqual(report.timeline.map(\.absoluteError), [1, 0, 3])
        XCTAssertEqual(report.timeline.last?.runningMAE ?? 0, 4.0 / 3, accuracy: 0.0001)
    }

    func testAnEmptyLabHasNothingToScore() {
        let report = PredictionEvaluator.report([])
        XCTAssertTrue(report.evaluated.isEmpty)
        XCTAssertTrue(report.byModel.isEmpty)
        XCTAssertNil(report.shown)
    }

    func testMissesAreExplainedOnlyWhenTheEvidenceExplainsThem() {
        let pulledDown = prediction(sciFi[0], created: now, estimates: [.average: 6, .taste: 4], evidence: [PredictionEvidence(key: "genre:horror", points: -1.5), PredictionEvidence(key: "genre:drama", points: 0.4)], actual: 9)
        XCTAssertEqual(PredictionEvaluator.explanation(for: pulledDown), "You liked it more than FRAME expected. It had marked it down for Horror (−1.5).")
        let pushedUp = prediction(sciFi[0], created: now, estimates: [.average: 6, .taste: 8.5], evidence: [PredictionEvidence(key: "director:Someone", points: 1.2)], actual: 4)
        XCTAssertEqual(PredictionEvaluator.explanation(for: pushedUp), "You liked it less than FRAME expected. It had counted on Someone (+1.2).")
        let close = prediction(sciFi[0], created: now, estimates: [.taste: 7], evidence: [PredictionEvidence(key: "genre:drama", points: 1)], actual: 7)
        XCTAssertNil(PredictionEvaluator.explanation(for: close), "Close enough: nothing to explain")
        let unexplained = prediction(sciFi[0], created: now, estimates: [.taste: 4], evidence: [PredictionEvidence(key: "genre:drama", points: 0.5)], actual: 9)
        XCTAssertNil(PredictionEvaluator.explanation(for: unexplained), "The evidence doesn't account for the miss")
    }

    func testSayingAFeatureWasTheWrongReasonWeakensIt() throws {
        let favorites = sciFi.prefix(3).map {
            TasteSignal(kind: .favorite, vector: SimilarityEngine.vector(for: MovieTraitService.traits(for: $0, now: now)), label: $0.name, date: now, titleID: $0.id)
        }
        let plain = UserTasteModel.build(signals: favorites, now: now)
        let corrected = UserTasteModel.build(signals: favorites, dampened: ["genre:scienceFiction": 1], now: now)
        let before = try XCTUnwrap(plain.preferences["genre:scienceFiction"]).weight
        XCTAssertEqual(try XCTUnwrap(corrected.preferences["genre:scienceFiction"]).weight, before / 2, accuracy: 0.0001)
        let feedback = [
            FeedbackEvent(id: UUID(), titleID: nil, kind: .wrongReason(feature: "genre:scienceFiction"), createdAt: now),
            FeedbackEvent(id: UUID(), titleID: nil, kind: .wrongReason(feature: "genre:scienceFiction"), createdAt: now),
            FeedbackEvent(id: UUID(), titleID: nil, kind: .moreLikeThis, createdAt: now),
        ]
        XCTAssertEqual(UserTasteModel.dampening(from: feedback), ["genre:scienceFiction": 2])
    }

    // MARK: Blind Premiere

    func testALongOneWordTitleIsHiddenHoweverItIsWritten() {
        XCTAssertEqual(
            BlindPremiereService.conceal(["Interstellar"], in: "They cross the distances of interstellar space."),
            "They cross the distances of this story space."
        )
        XCTAssertEqual(
            BlindPremiereService.conceal(["Alien"], in: "They find an alien ship."), "They find an alien ship.",
            "A short everyday word doesn't give a film away"
        )
    }

    func testTheTitleStaysHiddenAndTheStoryReadsNormally() {
        XCTAssertEqual(
            BlindPremiereService.conceal(["Jurassic Park"], in: "When Ellie Sattler visits Paris, she uncovers a plot. Jurassic Park will never be the same."),
            "When Ellie Sattler visits Paris, she uncovers a plot. This story will never be the same.",
            "Only the title is hidden; no blacked-out names"
        )
        XCTAssertEqual(
            BlindPremiereService.conceal(["Harbor Lights: The Last Ferry"], in: "The keepers of Harbor Lights face the last ferry."),
            "The keepers of this story face this story.",
            "Each half of a two-part title gives the film away"
        )
        XCTAssertEqual(BlindPremiereService.conceal(["Up"], in: "He grows up fast, then goes Up."), "He grows up fast, then goes this story.", "A short title only matches as written")
        XCTAssertEqual(BlindPremiereService.conceal(["Her"], in: "He met her where others were."), "He met her where others were.")
        XCTAssertEqual(
            BlindPremiereService.conceal(["The Paper Games: Sunrise"], in: "The morning of the 50th Paper Games."),
            "The morning of the 50th this story.",
            "A title is given away without its article too"
        )
    }

    func testStoriesThatNameTheirFilmAreOnlyUsedWhenThereAreNoOthers() {
        let telling = (0..<8).map { title(600 + $0, "The Paper Games: Part \($0)", synopsis: "She enters the 50th Paper Games to save her brother from the capital.") }
        let quiet = (0..<3).map { title(700 + $0, "Quiet \($0)", synopsis: "A lighthouse keeper finds a letter that was never meant for her.") }
        for seed in 1...5 {
            var generator = SplitMix64(seed: UInt64(seed))
            let picks = BlindPremiereService.pick(from: [telling + quiet], excluding: [], count: 3, using: &generator)
            XCTAssertEqual(Set(picks.map(\.id)), Set(quiet.map(\.id)))
            let more = BlindPremiereService.pick(from: [telling + quiet], excluding: [], count: 5, using: &generator)
            XCTAssertEqual(more.count, 5, "A short list still fills the session")
        }
    }

    func testCardsShowTheStoryAndContentRatingButNotTheIdentity() {
        let film = title(7, "Northbound", genres: [.thriller], directors: ["Hidden Director"], runtime: 131,
                         synopsis: "Northbound follows Maya Chen, a pilot who must survive alone after a crash in the Arctic.")
        var details = TitleDetails(
            title: film, tagline: nil, status: nil, certification: "R", cast: [], crew: [], creators: [], trailers: [],
            seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil, similar: [], recommendations: [],
            countries: [], spokenLanguages: []
        )
        let card = BlindPremiereService.card(for: film, details: details, now: now)
        XCTAssertEqual(card.story, "This story follows Maya Chen, a pilot who must survive alone after a crash in the Arctic.")
        XCTAssertEqual(card.runtimeText, "2h 11m")
        XCTAssertEqual(card.contentRating, "Rated R (US)")
        XCTAssertTrue(card.hasContentRating)
        XCTAssertTrue(card.experience.contains("Suspense"))
        XCTAssertTrue(card.themes.contains("Survival"))

        details.certification = nil
        let unrated = BlindPremiereService.card(for: film, details: details, now: now)
        XCTAssertFalse(unrated.hasContentRating)
        XCTAssertEqual(unrated.contentRating, "No US content rating listed. Check before watching.")
    }

    func testPickingMixesPoolsAndSkipsWhatYouKnow() {
        let familiar = (0..<6).map { title(300 + $0, "Familiar \($0)", genres: [.drama]) }
        let different = (0..<6).map { title(400 + $0, "Different \($0)", genres: [.horror]) }
        let noStory = title(500, "No Story", synopsis: "")
        var generator = SplitMix64(seed: 7)
        let picks = BlindPremiereService.pick(from: [familiar + [noStory], different], excluding: [familiar[0].id], count: 4, using: &generator)
        XCTAssertEqual(picks.count, 4)
        XCTAssertEqual(Set(picks.map(\.id)).count, 4, "No repeats")
        XCTAssertFalse(picks.contains { $0.id == familiar[0].id }, "Already in your library")
        XCTAssertFalse(picks.contains { $0.id == noStory.id }, "Needs a story to show")
        XCTAssertEqual(picks.filter { $0.genres == [.horror] }.count, 2, "Half from outside your usual territory")
    }

    func testInsightsNeedEnoughAnswersAndOnlyCount() throws {
        func response(_ film: Title, _ before: BlindInterest, _ after: BlindInterest) -> BlindPremiereResponse {
            BlindPremiereResponse(id: UUID(), title: TitleSnapshot(film), before: before, after: after, createdAt: now)
        }
        let few = [response(title(1, "A"), .wouldWatch, .wouldWatch)]
        XCTAssertNil(BlindPremiereService.insights(few, favoriteGenres: [.drama]))

        let answers = [
            response(title(1, "A", genres: [.horror]), .wouldWatch, .wouldWatch),
            response(title(2, "B", genres: [.horror, .thriller]), .wouldWatch, .curious),
            response(title(3, "C", genres: [.drama]), .notForMe, .wouldWatch),
            response(title(4, "D", genres: [.documentary]), .curious, .curious),
            response(title(5, "E", genres: [.thriller]), .notForMe, .notForMe),
        ]
        let insights = try XCTUnwrap(BlindPremiereService.insights(answers, favoriteGenres: [.drama, .comedy]))
        XCTAssertEqual(insights.total, 5)
        XCTAssertEqual(insights.changedMind, 2)
        XCTAssertEqual(insights.warmedUp, 1)
        XCTAssertEqual(insights.cooledOff, 1)
        XCTAssertEqual(insights.unexpectedGenres.first, BlindInsights.GenreCount(genre: .horror, count: 2))
        XCTAssertEqual(insights.favoriteGenresNotChosen, [.drama, .comedy], "None of the titles you'd watch blind were drama or comedy")
    }

    // MARK: Storage

    func testRecordsArePerProfileAndUpdateInPlace() async throws {
        let store = IntelligenceStore(root: URL.temporaryDirectory.appending(component: "IntelligenceLab-\(UUID().uuidString)"))
        let alice = IntelligenceProfile(id: "alice"), bob = IntelligenceProfile(id: "bob")
        var made = prediction(sciFi[0], created: now, estimates: [.average: 6, .taste: 7])
        try await store.savePrediction(made, alice)
        made.uncertainty = 0.9
        try await store.savePrediction(made, alice)
        let alicePredictions = await store.predictions(alice)
        XCTAssertEqual(alicePredictions, [made], "Same title updates in place")
        let bobPredictions = await store.predictions(bob)
        XCTAssertTrue(bobPredictions.isEmpty)

        let after = record(title(1, "F"), entertaining: 4)
        try await store.saveAftertaste(after, alice)
        let blind = BlindPremiereResponse(id: UUID(), title: TitleSnapshot(title(2, "G")), before: .curious, after: .wouldWatch, createdAt: now)
        try await store.saveBlindResponse(blind, alice)
        try await store.saveSettings(IntelligenceSettings(aftertasteReminders: false), alice)

        let relaunched = IntelligenceStore(root: store.root)
        let aftertaste = await relaunched.aftertaste(alice)
        let responses = await relaunched.blindResponses(alice)
        let settings = await relaunched.settings(alice)
        let bobSettings = await relaunched.settings(bob)
        XCTAssertEqual(aftertaste, [after])
        XCTAssertEqual(responses, [blind])
        XCTAssertFalse(settings.aftertasteReminders)
        XCTAssertTrue(bobSettings.aftertasteReminders)

        try await relaunched.reset(alice)
        let cleared = await relaunched.aftertaste(alice)
        let clearedPredictions = await relaunched.predictions(alice)
        XCTAssertTrue(cleared.isEmpty)
        XCTAssertTrue(clearedPredictions.isEmpty)
    }
}

/// A small seeded generator, so picks are repeatable in tests.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
