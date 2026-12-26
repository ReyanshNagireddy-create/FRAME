import ComposableArchitecture
import XCTest

@testable import FRAME

/// FRAME Intelligence, the foundations: traits with provenance, similarity, the taste model and
/// storage. All data here is synthetic and lives only in these tests.
@MainActor
final class IntelligenceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func title(
        _ id: Int,
        _ name: String,
        genres: [Genre] = [.drama],
        directors: [String] = [],
        cast: [String] = [],
        year: Int? = nil,
        language: String? = "en",
        composer: String? = nil,
        synopsis: String = ""
    ) -> Title {
        Title(
            id: .tmdb(.movie, id), name: name, year: year, genres: genres, directors: directors,
            cast: cast, composer: composer, synopsis: synopsis, originalLanguageCode: language,
            artwork: .generated(seed: "\(id)")
        )
    }

    private func details(for title: Title, crew: [(String, String)], cast: [String], certification: String? = nil) -> TitleDetails {
        TitleDetails(
            title: title, tagline: nil, status: nil, certification: certification,
            cast: cast.enumerated().map { CastCredit(person: PersonSummary(id: .tmdb(100 + $0.offset), name: $0.element), character: nil, episodeCount: nil) },
            crew: crew.enumerated().map { CrewCredit(person: PersonSummary(id: .tmdb(500 + $0.offset), name: $0.element.0), job: $0.element.1) },
            creators: [], trailers: [], seasons: [], numberOfEpisodes: nil, lastAirDate: nil,
            nextEpisode: nil, similar: [], recommendations: [], countries: [], spokenLanguages: []
        )
    }

    private var arrival: Title {
        title(1, "Arrival", genres: [.scienceFiction, .drama], directors: ["Denis Villeneuve"], cast: ["Amy Adams"], year: 2016, composer: "Jóhann Jóhannsson",
              synopsis: "A linguist must find a way to communicate with visitors before tension between nations leads to war.")
    }

    private var dune: Title {
        title(2, "Dune", genres: [.scienceFiction, .adventure], directors: ["Denis Villeneuve"], cast: ["Timothée Chalamet"], year: 2021,
              synopsis: "A noble family's son must survive on a desert planet and protect his family's future.")
    }

    private var romcom: Title {
        title(3, "Weekend Plans", genres: [.comedy, .romance], directors: ["Someone Else"], cast: ["Another Actor"], year: 1999,
              synopsis: "Two friends fall in love over a chaotic weekend.")
    }

    private var horror: Title {
        title(4, "The Cellar", genres: [.horror], directors: ["Night Director"], year: 2020, synopsis: "A family moves into a house with a secret.")
    }

    // MARK: Traits

    func testVerifiedMetadataComesFromTheTitleAndItsDetails() {
        let film = title(10, "Fixture", genres: [.thriller], directors: ["A Director"], cast: ["Summary Actor"], year: 2010, language: "ko")
        let enriched = details(
            for: film,
            crew: [("A Writer", "Screenplay"), ("Story Person", "Story"), ("Sound Composer", "Original Music Composer"), ("Camera Person", "Director of Photography"), ("Editor Person", "Editor")],
            cast: ["One", "Two", "Three", "Four", "Five", "Six"],
            certification: "R"
        )
        let traits = MovieTraitService.traits(for: film, details: enriched, now: now)
        XCTAssertEqual(traits.genres, [.thriller])
        XCTAssertEqual(traits.directors, ["A Director"])
        XCTAssertEqual(traits.cast, ["One", "Two", "Three", "Four", "Five"], "Top five billed")
        XCTAssertEqual(traits.writers, ["A Writer", "Story Person"])
        XCTAssertEqual(traits.composer, "Sound Composer")
        XCTAssertEqual(traits.cinematographer, "Camera Person")
        XCTAssertEqual(traits.certification, "R")
        XCTAssertEqual(traits.languageCode, "ko")
        XCTAssertEqual(traits.year, 2010)
        XCTAssertTrue(traits.hasDetails)
        XCTAssertEqual(traits.algorithm, "traits-1")
        XCTAssertEqual(traits.createdAt, now)

        let summaryOnly = MovieTraitService.traits(for: film, now: now)
        XCTAssertEqual(summaryOnly.cast, ["Summary Actor"])
        XCTAssertEqual(summaryOnly.writers, [], "No details, no invented writers")
        XCTAssertFalse(summaryOnly.hasDetails)
    }

    func testDimensionsAreLowConfidenceGenreEstimatesWithTheirEvidence() throws {
        let traits = MovieTraitService.traits(for: title(11, "Fixture", genres: [.thriller]), now: now)
        let suspense = try XCTUnwrap(traits.dimensions[.suspense])
        XCTAssertGreaterThan(suspense.value, 0.6)
        XCTAssertEqual(suspense.source, .algorithmicEstimate)
        XCTAssertLessThanOrEqual(suspense.confidence, 0.5, "A genre alone is weak evidence")
        XCTAssertTrue(suspense.evidence.contains { $0.contains("Thriller") })
        XCTAssertEqual(suspense.algorithm, "traits-1")
        XCTAssertEqual(suspense.createdAt, now)
        XCTAssertNil(traits.dimensions[.humor], "Thrillers say nothing about humor: unknown, not zero")
    }

    func testATitleWithNoGenresHasNoEstimates() {
        let traits = MovieTraitService.traits(for: title(12, "Unknown", genres: []), now: now)
        XCTAssertTrue(traits.dimensions.isEmpty)
        XCTAssertTrue(traits.themes.isEmpty)
    }

    func testYourCorrectionReplacesTheEstimate() throws {
        let traits = MovieTraitService.traits(for: title(13, "Fixture", genres: [.thriller]), corrections: [.suspense: 0.2, .humor: 0.7], now: now)
        let suspense = try XCTUnwrap(traits.dimensions[.suspense])
        XCTAssertEqual(suspense.value, 0.2, accuracy: 0.0001)
        XCTAssertEqual(suspense.source, .userFeedback)
        XCTAssertGreaterThanOrEqual(suspense.confidence, 0.9)
        XCTAssertEqual(traits.dimensions[.humor]?.source, .userFeedback)
    }

    func testThemesComeFromSynopsisWordsAndQuoteThem() throws {
        let themes = MovieTraitService.themes(
            synopsis: "A stranded astronaut survives alone on Mars and races against time to signal Earth.",
            keywords: [], now: now
        )
        let survival = try XCTUnwrap(themes[.survival])
        XCTAssertEqual(survival.source, .algorithmicEstimate)
        XCTAssertTrue(survival.evidence.joined().contains("stranded"))
        XCTAssertTrue(survival.evidence.joined().contains("survives"), "Matched through the lemma “survive”")
        XCTAssertNotNil(themes[.isolation])
        XCTAssertNotNil(themes[.urgency], "Phrases match too")
        XCTAssertNil(themes[.heist])

        let rivals = MovieTraitService.themes(synopsis: "Two rivals compete for a championship.", keywords: [], now: now)
        XCTAssertNotNil(rivals[.competition])
    }

    func testThemesNotMentionedStayUnknown() {
        let themes = MovieTraitService.themes(synopsis: "A quiet afternoon.", keywords: [], now: now)
        XCTAssertTrue(themes.isEmpty)
        XCTAssertTrue(MovieTraitService.themes(synopsis: "", keywords: [], now: now).isEmpty)
    }

    func testKeywordsAreStrongerEvidenceThanTheSynopsis() throws {
        let fromSynopsis = try XCTUnwrap(MovieTraitService.themes(synopsis: "They must survive.", keywords: [], now: now)[.survival])
        let fromKeyword = try XCTUnwrap(MovieTraitService.themes(synopsis: "", keywords: ["survival"], now: now)[.survival])
        XCTAssertGreaterThan(fromKeyword.confidence, fromSynopsis.confidence)
        XCTAssertTrue(fromKeyword.evidence.contains { $0.contains("TMDB keyword") })
    }

    func testTraitsSurviveAJSONRoundTrip() throws {
        let traits = MovieTraitService.traits(for: arrival, corrections: [.emotion: 0.9], now: now)
        let decoded = try JSONDecoder().decode(MovieTraits.self, from: JSONEncoder().encode(traits))
        XCTAssertEqual(decoded, traits)
    }

    // MARK: Similarity

    func testSharedDirectorAndGenresMakeTitlesSimilar() {
        let a = MovieTraitService.traits(for: arrival, now: now)
        let b = MovieTraitService.traits(for: dune, now: now)
        let c = MovieTraitService.traits(for: romcom, now: now)
        let ab = SimilarityEngine.compare(a, b).score
        let ac = SimilarityEngine.compare(a, c).score
        XCTAssertGreaterThan(ab, ac)
        XCTAssertGreaterThan(ab, 0.3)
        XCTAssertEqual(SimilarityEngine.compare(a, a).score, 1, accuracy: 0.0001)
        XCTAssertEqual(SimilarityEngine.cosine(SimilarityEngine.vector(for: a), .empty), 0)
    }

    func testSharedFeaturesExplainTheSimilarity() throws {
        let a = MovieTraitService.traits(for: arrival, now: now)
        let b = MovieTraitService.traits(for: dune, now: now)
        let similarity = SimilarityEngine.compare(a, b)
        let first = try XCTUnwrap(similarity.shared.first)
        XCTAssertEqual(first.key, "director:Denis Villeneuve")
        XCTAssertEqual(first.explanation, "Both directed by Denis Villeneuve")
        XCTAssertTrue(similarity.shared.contains { $0.explanation == "Both science fiction" })
        XCTAssertEqual(similarity.shared.map(\.contribution), similarity.shared.map(\.contribution).sorted(by: >))
    }

    func testManyGenresDoNotOutweighOneDirector() {
        let crowded = MovieTraitService.traits(for: title(20, "Crowded", genres: [.action, .adventure, .comedy, .fantasy]), now: now)
        let vector = SimilarityEngine.vector(for: crowded)
        let genreWeights = vector.weights.filter { FeatureKey.family(of: $0.key) == "genre" }.values
        XCTAssertEqual(genreWeights.count, 4)
        XCTAssertEqual(genreWeights.reduce(0) { $0 + $1 * $1 }, 1, accuracy: 0.001, "A family's weight is shared by its members")
    }

    func testOnlyNonEnglishLanguagesAreTasteFeatures() {
        // Nearly every title is in English, so it says nothing about taste (the existing match
        // score treats languages the same way).
        let english = SimilarityEngine.vector(for: MovieTraitService.traits(for: title(40, "E", language: "en"), now: now))
        let korean = SimilarityEngine.vector(for: MovieTraitService.traits(for: title(41, "K", language: "ko"), now: now))
        XCTAssertNil(english.weights["language:en"])
        XCTAssertNotNil(korean.weights["language:ko"])
    }

    func testFeatureLabelsReadNaturally() {
        XCTAssertEqual(FeatureKey.label(for: "genre:scienceFiction"), "Science Fiction")
        XCTAssertEqual(FeatureKey.label(for: "director:Denis Villeneuve"), "Denis Villeneuve")
        XCTAssertEqual(FeatureKey.label(for: "theme:survival"), "Survival")
        XCTAssertEqual(FeatureKey.label(for: "decade:1990"), "1990s")
        XCTAssertEqual(FeatureKey.label(for: "language:ko"), "Korean")
    }

    // MARK: Taste model

    private func signal(_ kind: TasteSignal.Kind, _ film: Title, daysAgo: Double = 1) -> TasteSignal {
        TasteSignal(kind: kind, vector: SimilarityEngine.vector(for: MovieTraitService.traits(for: film, now: now)), label: film.name, date: now.addingTimeInterval(-daysAgo * day))
    }

    func testAnEmptyProfileHasNoPreferences() {
        let taste = UserTasteModel.build(signals: [], now: now)
        XCTAssertTrue(taste.isEmpty)
        XCTAssertEqual(taste.signalCount, 0)
        let affinity = UserTasteModel.affinity(of: MovieTraitService.traits(for: arrival, now: now), in: taste)
        XCTAssertEqual(affinity.score, 0)
        XCTAssertTrue(affinity.contributions.isEmpty)
    }

    func testFavoritesBuildPositivePreferencesWithEvidence() throws {
        let taste = UserTasteModel.build(signals: [signal(.favorite, arrival), signal(.favorite, dune)], now: now)
        let director = try XCTUnwrap(taste.preferences["director:Denis Villeneuve"])
        XCTAssertGreaterThan(director.weight, 0)
        XCTAssertEqual(director.support, 2)
        XCTAssertEqual(Set(director.evidence), ["Arrival", "Dune"])
        XCTAssertLessThan(director.uncertainty, try XCTUnwrap(taste.preferences["cast:Amy Adams"]).uncertainty, "More support, less uncertainty")
        XCTAssertEqual(taste.strongest(1).first?.key, "director:Denis Villeneuve")
    }

    func testLowRatingsAndLessLikeThisAreDislikes() throws {
        let rated = UserTasteModel.build(signals: [signal(.rating(2), horror)], now: now)
        XCTAssertLessThan(try XCTUnwrap(rated.preferences["genre:horror"]).weight, 0)
        let less = UserTasteModel.build(signals: [signal(.lessLikeThis, horror)], now: now)
        XCTAssertLessThan(try XCTUnwrap(less.preferences["genre:horror"]).weight, 0)
        XCTAssertTrue(less.strongest(3, positive: false).map(\.key).contains("genre:horror"))
        XCTAssertTrue(less.strongest(3).isEmpty, "Nothing positive from a dislike")
    }

    func testNotTonightFadesWithinDaysButLessLikeThisLasts() throws {
        let fading = UserTasteModel.build(signals: [signal(.notTonight, horror, daysAgo: 14)], now: now)
        XCTAssertLessThan(abs(fading.preferences["genre:horror"]?.weight ?? 0), 0.05)
        let lasting = UserTasteModel.build(signals: [signal(.lessLikeThis, horror, daysAgo: 14)], now: now)
        XCTAssertLessThan(try XCTUnwrap(lasting.preferences["genre:horror"]).weight, -0.3)
    }

    func testASkipIsNotADislike() {
        let taste = UserTasteModel.build(signals: [signal(.skipped, horror, daysAgo: 0)], now: now)
        XCTAssertLessThan(abs(taste.preferences["genre:horror"]?.weight ?? 0), 0.06)
    }

    func testOlderSignalsCountForLess() {
        XCTAssertEqual(UserTasteModel.decay(of: .favorite, age: 365 * day), 0.5, accuracy: 0.001)
        XCTAssertEqual(UserTasteModel.decay(of: .notTonight, age: 3 * day), 0.5, accuracy: 0.001)
        XCTAssertEqual(UserTasteModel.decay(of: .profilePick, age: 2_000 * day), 1, "What you told FRAME directly doesn't fade")
        XCTAssertEqual(UserTasteModel.decay(of: .favorite, age: 0), 1)
    }

    func testRatingsAreReadAgainstYourOwnAverage() {
        XCTAssertGreaterThan(UserTasteModel.strength(of: .rating(9)), 0)
        XCTAssertLessThan(UserTasteModel.strength(of: .rating(3)), 0)
        XCTAssertGreaterThan(UserTasteModel.strength(of: .rating(6)), 0, "On the plain scale a 6 is mildly positive")
        XCTAssertLessThan(UserTasteModel.strength(of: .rating(6), ratingMean: 8, ratingSpread: 0.8), 0, "For someone who rates everything 8, a 6 is a letdown")
        XCTAssertLessThanOrEqual(UserTasteModel.strength(of: .rating(10), ratingMean: 3, ratingSpread: 0.1), 1)
    }

    func testExclusionsAlwaysWin() {
        let taste = UserTasteModel.build(signals: [signal(.favorite, horror), signal(.rating(10), horror)], exclusions: ["genre:horror"], now: now)
        let affinity = UserTasteModel.affinity(of: MovieTraitService.traits(for: horror, now: now), in: taste)
        XCTAssertTrue(affinity.isExcluded)
        XCTAssertLessThanOrEqual(affinity.score, 0)
    }

    func testAffinityFavorsSupportedFeaturesAndShrinksThinEvidence() {
        let candidate = MovieTraitService.traits(for: title(30, "Sicario", genres: [.thriller, .crime], directors: ["Denis Villeneuve"]), now: now)
        let one = UserTasteModel.build(signals: [signal(.favorite, arrival)], now: now)
        let many = UserTasteModel.build(signals: [signal(.favorite, arrival), signal(.favorite, dune), signal(.rating(9), arrival), signal(.moreLikeThis, dune)], now: now)
        let thin = UserTasteModel.affinity(of: candidate, in: one)
        let strong = UserTasteModel.affinity(of: candidate, in: many)
        XCTAssertGreaterThan(thin.score, 0)
        XCTAssertGreaterThan(strong.score, thin.score)
        XCTAssertEqual(strong.contributions.first?.key, "director:Denis Villeneuve")
        let unrelated = UserTasteModel.affinity(of: MovieTraitService.traits(for: romcom, now: now), in: many)
        XCTAssertLessThan(unrelated.score, strong.score)
    }

    func testSignalsComeFromTheLibraryWithoutCountingRatedTitlesTwice() {
        var profile = TasteProfile.empty
        profile.favoriteGenres = [.mystery]
        let feedback = [
            FeedbackEvent(id: UUID(), titleID: horror.id, kind: .lessLikeThis, createdAt: now),
            FeedbackEvent(id: UUID(), titleID: .tmdb(.movie, 999), kind: .moreLikeThis, createdAt: now),
            FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "genre:western"), createdAt: now),
        ]
        let known = [horror.id: MovieTraitService.traits(for: horror, now: now)]
        let signals = UserTasteModel.signals(
            favorites: [SavedTitle(title: arrival, addedAt: now)],
            ratings: [PersonalRating(title: dune, value: 8, ratedAt: now)],
            history: [ViewingEvent(id: UUID(), title: dune, watchedAt: now), ViewingEvent(id: UUID(), title: romcom, watchedAt: now)],
            watchlist: [SavedTitle(title: horror, addedAt: now)],
            profile: profile,
            feedback: feedback,
            traits: { known[$0] },
            now: now
        )
        XCTAssertEqual(signals.filter { $0.kind == .favorite }.map(\.label), ["Arrival"])
        XCTAssertEqual(signals.filter { $0.kind == .rating(8) }.map(\.label), ["Dune"])
        XCTAssertEqual(signals.filter { $0.kind == .watched }.map(\.label), ["Weekend Plans"], "Dune counts once, as its rating")
        XCTAssertEqual(signals.filter { $0.kind == .watchlisted }.map(\.label), ["The Cellar"])
        XCTAssertEqual(signals.filter { $0.kind == .lessLikeThis }.map(\.label), ["The Cellar"])
        XCTAssertFalse(signals.contains { $0.kind == .moreLikeThis }, "Feedback on a title FRAME can't describe is left out, not guessed")
        let pick = signals.first { $0.kind == .profilePick }
        XCTAssertEqual(pick?.label, "Your profile")
        XCTAssertEqual(pick?.vector.weights.keys.first, "genre:mystery")
        XCTAssertEqual(UserTasteModel.exclusions(from: feedback), ["genre:western"])
    }

    func testTheLatestExclusionDecisionWins() {
        let feedback = [
            FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "genre:horror"), createdAt: now.addingTimeInterval(-2 * day)),
            FeedbackEvent(id: UUID(), titleID: nil, kind: .include(feature: "genre:horror"), createdAt: now.addingTimeInterval(-day)),
            FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "cast:Someone"), createdAt: now),
        ]
        XCTAssertEqual(UserTasteModel.exclusions(from: feedback), ["cast:Someone"])
    }

    // MARK: Local storage

    private func temporaryRoot() -> URL {
        URL.temporaryDirectory.appending(component: "IntelligenceTests-\(UUID().uuidString)")
    }

    func testFeedbackIsKeptPerProfileAndSurvivesRelaunch() async throws {
        let root = temporaryRoot()
        let alice = IntelligenceProfile(id: "alice"), bob = IntelligenceProfile(id: "bob")
        let event = FeedbackEvent(id: UUID(), titleID: arrival.id, kind: .moreLikeThis, createdAt: now)
        try await IntelligenceStore(root: root).record(event, alice)
        let relaunched = IntelligenceStore(root: root)
        let aliceEvents = await relaunched.events(alice)
        let bobEvents = await relaunched.events(bob)
        XCTAssertEqual(aliceEvents, [event])
        XCTAssertEqual(bobEvents, [])
    }

    func testTheFeedbackLogIsBounded() async throws {
        let store = IntelligenceStore(root: temporaryRoot(), maxEvents: 3)
        let profile = IntelligenceProfile(id: "p")
        for index in 0..<5 {
            try await store.record(FeedbackEvent(id: UUID(), titleID: .tmdb(.movie, index), kind: .skipped, createdAt: now.addingTimeInterval(Double(index))), profile)
        }
        let events = await store.events(profile)
        XCTAssertEqual(events.map(\.titleID), [.tmdb(.movie, 2), .tmdb(.movie, 3), .tmdb(.movie, 4)], "Oldest dropped first")
    }

    func testCachedTraitsExpireAfterThirtyDaysAndTheCacheIsBounded() async throws {
        let store = IntelligenceStore(root: temporaryRoot(), maxTraits: 2)
        let profile = IntelligenceProfile(id: "p")
        let old = MovieTraitService.traits(for: arrival, now: now.addingTimeInterval(-31 * day))
        let fresh = MovieTraitService.traits(for: dune, now: now)
        try await store.storeTraits([old, fresh], profile)
        let cached = await store.traits(profile, now: now)
        XCTAssertEqual(Array(cached.keys), [dune.id])

        try await store.storeTraits([MovieTraitService.traits(for: romcom, now: now.addingTimeInterval(1)), MovieTraitService.traits(for: horror, now: now.addingTimeInterval(2))], profile)
        let bounded = await store.traits(profile, now: now)
        XCTAssertEqual(Set(bounded.keys), [romcom.id, horror.id], "Only the newest entries are kept")
    }

    func testResetDeletesOnlyThatProfile() async throws {
        let store = IntelligenceStore(root: temporaryRoot())
        let alice = IntelligenceProfile(id: "alice"), bob = IntelligenceProfile(id: "bob")
        for profile in [alice, bob] {
            try await store.record(FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "genre:horror"), createdAt: now), profile)
            try await store.storeTraits([MovieTraitService.traits(for: arrival, now: now)], profile)
        }
        try await store.reset(alice)
        let aliceEvents = await store.events(alice)
        let aliceTraits = await store.traits(alice, now: now)
        let bobEvents = await store.events(bob)
        XCTAssertTrue(aliceEvents.isEmpty)
        XCTAssertTrue(aliceTraits.isEmpty)
        XCTAssertEqual(bobEvents.count, 1)
    }

    func testEveryFeedbackKindRoundTrips() throws {
        let kinds: [FeedbackEvent.Kind] = [
            .moreLikeThis, .lessLikeThis, .notTonight, .skipped, .understoodTaste,
            .wrongReason(feature: "genre:drama"), .exclude(feature: "genre:horror"),
            .include(feature: "genre:horror"), .correctTrait(.pacing, 0.3),
        ]
        let events = kinds.map { FeedbackEvent(id: UUID(), titleID: arrival.id, kind: $0, createdAt: now) }
        XCTAssertEqual(try JSONDecoder().decode([FeedbackEvent].self, from: JSONEncoder().encode(events)), events)
    }

    func testProfilesComeFromTheAccount() {
        XCTAssertEqual(IntelligenceProfile(account: nil), .guest)
        let account = Account(id: "local-123", provider: .local, email: nil, profile: UserProfile(displayName: "A", username: "a"), onboardingCompleted: true, createdAt: now)
        XCTAssertEqual(IntelligenceProfile(account: account).id, "local-123")
    }

    // MARK: Hub

    func testTheHubShowsWhatFRAMELearnedFromYourLibrary() async {
        let root = temporaryRoot()
        let client = IntelligenceClient.store(IntelligenceStore(root: root))
        let store = TestStore(initialState: IntelligenceHubFeature.State()) {
            IntelligenceHubFeature()
        } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
        }
        store.exhaustivity = .off
        @Shared(.favorites) var favorites
        $favorites.withLock { $0 = [SavedTitle(title: arrival, addedAt: now), SavedTitle(title: dune, addedAt: now)] }
        try? await client.record(FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "genre:horror"), createdAt: now), .guest)

        await store.send(.task)
        await store.receive(\.loaded)
        XCTAssertTrue(store.state.isLoaded)
        XCTAssertEqual(store.state.feedbackCount, 1)
        XCTAssertEqual(store.state.taste.strongest(1).first?.key, "director:Denis Villeneuve")
        XCTAssertEqual(store.state.taste.excluded, ["genre:horror"])
    }

    func testPreferenceEvidenceReadsAsASentence() {
        let many = Preference(key: "genre:comedy", weight: 0.8, support: 7, uncertainty: 0.35, evidence: ["Ted Lasso", "Toy Story 3", Preference.profileLabel, "Toy Story", "Bluey"])
        XCTAssertEqual(many.evidenceText, "From Ted Lasso, Toy Story 3, Toy Story and 3 more · your profile")
        let two = Preference(key: "genre:comedy", weight: 0.4, support: 2, uncertainty: 0.58, evidence: ["Arrival", "Dune"])
        XCTAssertEqual(two.evidenceText, "From Arrival, Dune")
        let picked = Preference(key: "genre:mystery", weight: 0.66, support: 1, uncertainty: 0.7, evidence: [Preference.profileLabel])
        XCTAssertEqual(picked.evidenceText, "You picked this")
    }

    func testFRAMEIntelligenceOpensFromProfile() async {
        let store = TestStore(initialState: ProfileFeature.State()) { ProfileFeature() }
        store.exhaustivity = .off
        await store.send(.intelligenceTapped)
        XCTAssertNotNil(store.state.path.last?.intelligence)
    }

    func testPreferenceStrengthIsDescribedNotScored() {
        let early = Preference(key: "genre:drama", weight: 0.2, support: 1, uncertainty: 0.7, evidence: ["A"])
        let growing = Preference(key: "genre:drama", weight: 0.4, support: 2, uncertainty: 0.58, evidence: ["A", "B"])
        let strong = Preference(key: "genre:drama", weight: 0.7, support: 4, uncertainty: 0.45, evidence: ["A", "B", "C", "D"])
        XCTAssertEqual(early.strengthLabel, "Early hint · 1 title")
        XCTAssertEqual(growing.strengthLabel, "Growing · 2 titles")
        XCTAssertEqual(strong.strengthLabel, "Strong · 4 titles")
        XCTAssertEqual(Preference(key: "genre:drama", weight: 0.8, support: 1, uncertainty: 0.7, evidence: ["Your profile"]).strengthLabel, "From your profile")
        XCTAssertEqual(FeatureKey.kindLabel(for: "theme:survival"), "Theme · estimated")
        XCTAssertEqual(FeatureKey.kindLabel(for: "director:X"), "Director")
        XCTAssertEqual(FeatureKey.kindLabel(for: "cast:X"), "Actor")
    }

    func testAnEmptyLibraryHasNothingLearned() async {
        let store = TestStore(initialState: IntelligenceHubFeature.State()) {
            IntelligenceHubFeature()
        } withDependencies: {
            $0.intelligenceClient = .store(IntelligenceStore(root: temporaryRoot()))
            $0.date.now = now
        }
        store.exhaustivity = .off
        await store.send(.task)
        await store.receive(\.loaded)
        XCTAssertTrue(store.state.isLoaded)
        XCTAssertTrue(store.state.taste.isEmpty)
    }

    func testResetAsksFirstThenClearsOnlyIntelligenceData() async throws {
        let root = temporaryRoot()
        let client = IntelligenceClient.store(IntelligenceStore(root: root))
        try await client.record(FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "genre:horror"), createdAt: now), .guest)
        @Shared(.favorites) var favorites
        $favorites.withLock { $0 = [SavedTitle(title: arrival, addedAt: now)] }
        let store = TestStore(initialState: IntelligenceHubFeature.State()) {
            IntelligenceHubFeature()
        } withDependencies: {
            $0.intelligenceClient = client
            $0.date.now = now
        }
        store.exhaustivity = .off

        await store.send(.resetTapped)
        XCTAssertNotNil(store.state.alert)
        let untouched = await client.events(.guest)
        XCTAssertEqual(untouched.count, 1, "Nothing deleted before confirming")

        await store.send(\.alert.confirmReset)
        await store.receive(\.resetFinished)
        let cleared = await client.events(.guest)
        XCTAssertTrue(cleared.isEmpty)
        XCTAssertEqual(favorites.count, 1, "Your library stays")
        await store.receive(\.loaded)
        XCTAssertEqual(store.state.feedbackCount, 0)
    }
}
