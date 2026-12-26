import XCTest
@testable import FRAME

/// The live Discover engine, run against a stub catalog.
final class DiscoverFeedBuilderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let image = RemoteImage(small: URL(string: "https://example.com/s.jpg")!, large: URL(string: "https://example.com/l.jpg")!)

    static func title(
        _ id: Int,
        _ name: String,
        kind: Title.Kind = .movie,
        genres: [Genre] = [.drama],
        language: String = "English",
        poster: Bool = true,
        rating: CommunityRating? = nil,
        released: Date? = nil
    ) -> Title {
        Title(
            id: .tmdb(kind, id),
            name: name,
            releaseDate: released,
            genres: genres,
            originalLanguage: language,
            rating: rating,
            artwork: .generated(seed: "\(id)", poster: poster ? image : nil, backdrop: id % 2 == 0 ? image : nil)
        )
    }

    /// A catalog whose every list holds distinct titles numbered from a per-query base.
    private func stubCatalog(
        failing: @escaping @Sendable (CatalogQuery) -> Error? = { _ in nil },
        extra: @escaping @Sendable (CatalogQuery) -> [Title] = { _ in [] }
    ) -> CatalogClient {
        var client = CatalogClient.unconfigured
        client.findTitle = { reference in
            Self.title(abs(reference.name.hashValue % 10_000) + 50_000, reference.name, kind: reference.kind, genres: [.scienceFiction])
        }
        client.findPerson = { name in
            PersonSummary(id: .tmdb(abs(name.hashValue % 1_000) + 1), name: name, department: "Directing")
        }
        client.list = { query, _ in
            if let error = failing(query) { throw error }
            // Each distinct query gets its own titles.
            let base = 100_000 + abs(String(describing: query).hashValue % 100_000) * 20
            let isSeries: Bool = {
                switch query {
                case .genres(_, .series), .popular(.series), .topRated(.series), .trendingToday(.series), .onTheAir,
                     .language(_, .series):
                    return true
                case let .recommendations(id), let .similar(id):
                    // TMDB recommends series for a series.
                    return id.kind == .series
                default:
                    return false
                }
            }()
            let titles = (0..<10).map { index in
                Self.title(
                    base + index,
                    "Title \(base + index)",
                    kind: isSeries ? .series : .movie,
                    genres: index.isMultiple(of: 2) ? [.scienceFiction, .thriller] : [.comedy],
                    language: query == .language(code: "ko", kind: .movie) ? "Korean" : "English",
                    rating: CommunityRating(average: 7.6, voteCount: 820, source: "TMDB")
                )
            }
            return Page(items: extra(query) + titles, page: 1, totalPages: 3, totalResults: 60)
        }
        return client
    }

    private var profile: TasteProfile {
        var profile = TasteProfile.sample
        profile.languages = ["English", "Korean"]
        return profile
    }

    func testBuildsRowsFromCatalogQueries() async throws {
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(), now: now).build(profile: profile, favorites: [])

        XCTAssertGreaterThanOrEqual(feed.sections.count, 8)
        for section in feed.sections {
            XCTAssertGreaterThanOrEqual(section.items.count, DiscoverFeedBuilder.minimumRowSize, section.id)
            XCTAssertLessThanOrEqual(section.items.count, DiscoverFeedBuilder.maximumRowSize, section.id)
            XCTAssertNotNil(section.query, "Every live row has a See all list: \(section.id)")
            XCTAssertFalse(section.reason.isEmpty)
        }
        let titles = feed.sections.map(\.title)
        XCTAssertEqual(titles.first, "Top 10 Today", "Discover leads with what everyone is watching")
        XCTAssertEqual(feed.sections.first?.style, .ranked)
        XCTAssertLessThanOrEqual(feed.sections.first?.items.count ?? 0, 10)
        for expected in ["Popular Movies", "Popular TV Shows", "New Releases", "Top Rated Movies", "Coming Soon",
                         "Popular in Action", "Popular in Comedy", "Popular in Science Fiction", "Popular in Animation",
                         "Hidden Gems", "Recommended for You", "Popular in Korean"] {
            XCTAssertTrue(titles.contains(expected), expected)
        }
        XCTAssertTrue(titles.contains { $0.hasPrefix("Because You Like") })
        XCTAssertTrue(feed.sections.contains { $0.style == .landscape })
        XCTAssertGreaterThan(feed.spotlight.count, 1, "The hero is a carousel")
        XCTAssertTrue(feed.spotlight.allSatisfy { $0.title.artwork.backdrop != nil })
    }

    func testTheTVFilterShowsOnlySeries() async throws {
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(), now: now).build(profile: profile, favorites: [], filter: .series)
        XCTAssertEqual(feed.sections.first?.title, "Top 10 Today")
        XCTAssertTrue(feed.sections.map(\.title).contains("Popular TV Shows"))
        XCTAssertTrue(feed.sections.map(\.title).contains("New Episodes This Week"))
        let kinds = Set(feed.sections.flatMap(\.items).map(\.title.kind))
        XCTAssertEqual(kinds, [.series])
    }

    func testRowsPageInMoreTitles() async throws {
        let builder = DiscoverFeedBuilder(catalog: stubCatalog(), now: now)
        let feed = try await builder.build(profile: profile, favorites: [])
        let popular = try XCTUnwrap(feed.sections.first { $0.title == "Popular Movies" })
        XCTAssertEqual(popular.nextPage, 2, "More pages exist behind the row")
        XCTAssertNil(feed.sections.first?.nextPage, "The top ten is complete")

        let more = try await builder.more(for: popular, profile: profile)
        let shown = Set(popular.items.map(\.id))
        XCTAssertTrue(more.items.allSatisfy { !shown.contains($0.id) }, "Pages never repeat a row's titles")
    }

    func testNoTitleIsRepeatedAcrossTheFeed() async throws {
        // Every row returns the same shared title too; it may appear only once.
        let shared = Self.title(77_777, "Everywhere")
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(extra: { _ in [shared] }), now: now)
            .build(profile: profile, favorites: [])
        // The top ten is a chart and may repeat; every other row is unique.
        let ids = feed.sections.filter { $0.style != .ranked }.flatMap(\.items).map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertEqual(ids.filter { $0 == shared.id }.count, 1)
    }

    func testFavoritesAreNeverRecommendedBack() async throws {
        let favorite = Self.title(88_888, "My Favorite")
        let named = Self.title(88_889, "Interstellar")
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(extra: { _ in [favorite, named] }), now: now)
            .build(profile: profile, favorites: [favorite])
        let ids = Set(([feed.featured] + feed.spotlight + feed.sections.flatMap(\.items)).map(\.id))
        XCTAssertFalse(ids.contains(favorite.id), "A saved favorite")
        XCTAssertFalse(ids.contains(named.id), "A favorite named in the taste profile")
    }

    /// TMDB lists a classic's return to theaters as an upcoming release under its original year. The
    /// release calendar shows the date it returns; a poster row can't, so it only holds new films.
    func testComingSoonLeavesOutReReleases() async throws {
        let classic = Self.title(77_001, "Back in Theaters", released: now.addingTimeInterval(-50 * 365 * 86_400))
        let openedAbroad = Self.title(77_002, "Opened Abroad", released: now.addingTimeInterval(-40 * 86_400))
        let catalog = stubCatalog(extra: { $0 == .upcoming ? [classic, openedAbroad] : [] })
        let builder = DiscoverFeedBuilder(catalog: catalog, now: now)

        let feed = try await builder.build(profile: profile, favorites: [])
        var row = try XCTUnwrap(feed.sections.first { $0.source == .upcoming })
        XCTAssertEqual(row.items.first?.id, openedAbroad.id)
        XCTAssertFalse(row.items.contains { $0.id == classic.id })

        row.items = []
        let more = try await builder.more(for: row, profile: profile)
        XCTAssertFalse(more.items.contains { $0.id == classic.id }, "Nor on the row's later pages")
    }

    func testTitlesWithoutPostersAreLeftOutOfRows() async throws {
        let bare = Self.title(66_666, "No Poster", poster: false)
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(extra: { _ in [bare] }), now: now)
            .build(profile: profile, favorites: [])
        XCTAssertFalse(feed.sections.flatMap(\.items).contains { $0.id == bare.id })
    }

    func testReasonsStateTheirSource() async throws {
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(), now: now).build(profile: profile, favorites: [])
        for item in feed.sections.flatMap(\.items) {
            XCTAssertFalse(item.reason.isEmpty)
        }
        let because = try XCTUnwrap(feed.sections.first { $0.title.hasPrefix("Because You Like ") })
        let favoriteName = because.title.replacingOccurrences(of: "Because You Like ", with: "")
        XCTAssertTrue(because.items.allSatisfy { $0.reason.contains(favoriteName) })

        let gems = try XCTUnwrap(feed.sections.first { $0.eyebrow == "Hidden gems" })
        XCTAssertTrue(gems.items.allSatisfy { $0.reason.contains("7.6/10") && $0.reason.contains("820") }, "Reasons quote the real numbers")
    }

    func testGenreOverlapAndFavoritePeopleComeFirst() {
        let builder = DiscoverFeedBuilder(catalog: .unconfigured, now: now)
        let match = Self.title(1, "A", genres: [.scienceFiction, .action, .mystery])
        let miss = Self.title(2, "B", genres: [.documentary])
        XCTAssertGreaterThan(
            builder.affinity(for: match, source: .trending, profile: profile),
            builder.affinity(for: miss, source: .trending, profile: profile)
        )
        let director = PersonSummary(id: .tmdb(1), name: "Someone")
        XCTAssertGreaterThan(
            builder.affinity(for: miss, source: .directedBy(director), profile: profile),
            builder.affinity(for: miss, source: .trending, profile: profile)
        )
        XCTAssertEqual(
            builder.reason(for: miss, source: .directedBy(director), profile: profile),
            "Directed by Someone, one of your favorite directors."
        )
        XCTAssertEqual(
            builder.reason(for: match, source: .trending, profile: profile),
            "Trending with TMDB's community this week. Science Fiction and Action, genres you love."
        )
    }

    /// TMDB doesn't publish viewing figures, and favorite genres are chosen, not measured.
    func testReasonsOnlyClaimWhatIsKnown() async throws {
        let builder = DiscoverFeedBuilder(catalog: .unconfigured, now: now)
        let film = Self.title(2, "B", genres: [.documentary])
        XCTAssertEqual(builder.reason(for: film, source: .topTen, profile: profile), "One of today's trending titles on TMDB.")
        XCTAssertEqual(builder.reason(for: film, source: .forYou, profile: profile), "Picked from your favorite genres.")
        let feed = try await DiscoverFeedBuilder(catalog: stubCatalog(), now: now).build(profile: profile, favorites: [])
        for text in feed.sections.map(\.reason) + feed.sections.flatMap(\.items).map(\.reason) {
            XCTAssertFalse(text.localizedCaseInsensitiveContains("watched") || text.contains("you watch most") || text.contains("is watching"), text)
        }
    }

    func testAFailingRowIsDroppedNotTheFeed() async throws {
        let catalog = stubCatalog(failing: { query in
            if case .nowPlaying = query { return BackendError.server(status: 502) }
            return nil
        })
        let feed = try await DiscoverFeedBuilder(catalog: catalog, now: now).build(profile: profile, favorites: [])
        XCTAssertFalse(feed.sections.contains { $0.title == "New Releases" })
        XCTAssertFalse(feed.sections.isEmpty)
    }

    func testAnUnreachableCatalogFailsTheFeedWithItsReason() async {
        let catalog = stubCatalog(failing: { _ in BackendError.catalogNotConnected })
        do {
            _ = try await DiscoverFeedBuilder(catalog: catalog, now: now).build(profile: profile, favorites: [])
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? BackendError, .catalogNotConnected)
        }
    }

    func testAnchorsRotateDaily() async throws {
        let builder1 = DiscoverFeedBuilder(catalog: stubCatalog(), now: now)
        let builder2 = DiscoverFeedBuilder(catalog: stubCatalog(), now: now.addingTimeInterval(86_400))
        let first = try await builder1.build(profile: profile, favorites: []).sections.first { $0.title.hasPrefix("Because You Like") }?.title
        let second = try await builder2.build(profile: profile, favorites: []).sections.first { $0.title.hasPrefix("Because You Like") }?.title
        XCTAssertNotEqual(first, second, "Discover changes from day to day")
    }
}
