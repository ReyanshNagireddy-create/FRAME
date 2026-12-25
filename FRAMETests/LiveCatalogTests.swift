import Supabase
import XCTest
@testable import FRAME

/// End-to-end catalog checks against FRAME's real backend and TMDB.
///
/// These prove the catalog is dynamic: each query goes over the network to the provider, and the
/// assertions are about facts of real films that no built-in list contains. They skip (rather than
/// fail) when the backend has no provider credential yet, and when the network is unreachable.
final class LiveCatalogTests: XCTestCase {
    private var catalog: CatalogClient!

    override func setUp() async throws {
        guard let config = BackendConfig.main else { throw XCTSkip("No backend set in Config/Local.xcconfig") }
        let supabase = FRAMESupabase.makeClient(config: config, session: URLSession(configuration: .ephemeral), storage: InMemoryAuthStorage())
        let client = TMDBCatalog.client(transport: .supabase(supabase), region: "US")
        do {
            _ = try await client.list(.trending(nil), 1)
        } catch BackendError.catalogNotConnected {
            throw XCTSkip("The backend has no valid TMDB_ACCESS_TOKEN secret yet")
        } catch BackendError.offline {
            throw XCTSkip("Offline")
        }
        catalog = client
    }

    private func films(_ text: String, year: Int? = nil) async throws -> [Title] {
        try await catalog.search(SearchQuery(text: text, scope: .movies, year: year), 1).items.compactMap {
            if case let .title(title) = $0 { return title }
            return nil
        }
    }

    private func firstFilm(_ text: String, year: Int) async throws -> Title {
        let results = try await films(text, year: year)
        return try XCTUnwrap(results.first { $0.year == year }, "No \(year) film for \(text): \(results.map { "\($0.name) (\($0.year ?? 0))" })")
    }

    // 1. A famous recent film.
    func testFamousRecentFilm() async throws {
        let film = try await firstFilm("Dune: Part Two", year: 2024)
        let details = try await catalog.details(film.id)
        XCTAssertEqual(details.title.directors, ["Denis Villeneuve"])
        XCTAssertNotNil(details.title.runtimeMinutes)
        XCTAssertFalse(details.cast.isEmpty)
        XCTAssertNotNil(details.title.artwork.poster)
        XCTAssertFalse(details.trailers.isEmpty)
    }

    // 2. A 1990s film.
    func testNinetiesFilm() async throws {
        let film = try await firstFilm("Pulp Fiction", year: 1994)
        let details = try await catalog.details(film.id)
        XCTAssertEqual(details.title.directors, ["Quentin Tarantino"])
    }

    // 3. A 1970s film.
    func testSeventiesFilm() async throws {
        let film = try await firstFilm("The Godfather", year: 1972)
        let details = try await catalog.details(film.id)
        XCTAssertEqual(details.title.directors, ["Francis Ford Coppola"])
        XCTAssertTrue(details.cast.contains { $0.person.name == "Marlon Brando" })
    }

    // 4. An independent film.
    func testIndependentFilm() async throws {
        let film = try await firstFilm("Primer", year: 2004)
        let details = try await catalog.details(film.id)
        XCTAssertEqual(details.title.directors, ["Shane Carruth"])
    }

    // 5. International films, searched by original and translated titles.
    func testInternationalFilmByOriginalTitle() async throws {
        let film = try await firstFilm("기생충", year: 2019)
        XCTAssertEqual(film.originalLanguage, "Korean")
        XCTAssertEqual(film.name, "Parasite", "Shown under its English title")
    }

    func testInternationalFilmWithDiacritics() async throws {
        let film = try await firstFilm("Amélie", year: 2001)
        XCTAssertEqual(film.originalLanguage, "French")
    }

    // 6. A TV series, with seasons and episodes.
    func testTelevisionSeries() async throws {
        let page = try await catalog.search(SearchQuery(text: "Breaking Bad", scope: .series, year: nil), 1)
        guard case let .title(series)? = page.items.first else { return XCTFail("No series found") }
        XCTAssertTrue(series.isSeries)
        XCTAssertEqual(series.year, 2008)
        let details = try await catalog.details(series.id)
        XCTAssertEqual(details.creators.map(\.name), ["Vince Gilligan"])
        XCTAssertEqual(details.seasons.filter { !$0.isSpecials }.count, 5)
        let season = try await catalog.season(series.id, 1)
        XCTAssertEqual(season.episodes.count, 7)
    }

    // 7. An obscure film.
    func testObscureFilm() async throws {
        let film = try await firstFilm("The Man from Earth", year: 2007)
        let details = try await catalog.details(film.id)
        XCTAssertEqual(details.title.directors, ["Richard Schenkman"])
    }

    // 8. A title with several matches.
    func testTitleWithSeveralMatches() async throws {
        let results = try await films("Dune")
        let duneYears = Set(results.filter { $0.name == "Dune" }.compactMap(\.year))
        XCTAssertTrue(duneYears.isSuperset(of: [1984, 2021]), "Both films named Dune: \(duneYears.sorted())")

        // Adding the year picks one.
        let yearPage = try await catalog.search(SearchQuery.parse("dune 1984", scope: .all, currentYear: 2026), 1)
        guard case let .title(first)? = yearPage.items.first else { return XCTFail("No result") }
        XCTAssertEqual(first.year, 1984)
    }

    // People: actors and directors.
    func testDirectorAndActorSearch() async throws {
        let people = try await catalog.search(SearchQuery(text: "Denis Villeneuve", scope: .people, year: nil), 1)
        guard case let .person(director)? = people.items.first else { return XCTFail("No person found") }
        XCTAssertEqual(director.department, "Directing")
        let filmography = try await catalog.list(.directedBy(director.id), 1)
        XCTAssertTrue(filmography.items.contains { $0.name == "Arrival" })

        let partial = try await catalog.search(SearchQuery(text: "gyllenh", scope: .people, year: nil), 1)
        XCTAssertTrue(partial.items.contains { if case let .person(p) = $0 { return p.name == "Jake Gyllenhaal" }; return false }, "Partial names match")
    }

    // Breadth: lists beyond any fixed set, with pagination.
    func testListsPageThroughTheCatalog() async throws {
        let first = try await catalog.list(.genres([.documentary], .movie), 1)
        let second = try await catalog.list(.genres([.documentary], .movie), 2)
        // Genre rows skip titles with under 100 TMDB votes, so this counts established
        // documentaries only: still hundreds, across many pages.
        XCTAssertGreaterThan(first.totalResults, 500)
        XCTAssertGreaterThan(first.totalPages, 10)
        // TMDB's popularity order shifts between requests, so a title near the page edge can land
        // on both pages; every list in the app drops repeats when it appends a page. Page 2 still
        // brings new titles.
        let shown = Set(first.items.map(\.id))
        let new = second.items.filter { !shown.contains($0.id) }
        XCTAssertGreaterThanOrEqual(new.count, second.items.count - 3)
    }

    // Personal recommendations from the live catalog.
    func testDiscoverFeedFromTheLiveCatalog() async throws {
        let feed = try await DiscoverFeedBuilder(catalog: catalog, now: Date(), region: "US").build(profile: .sample, favorites: [])
        XCTAssertGreaterThanOrEqual(feed.sections.count, 6)
        XCTAssertTrue(feed.sections.allSatisfy { $0.items.allSatisfy { $0.title.id.provider == .tmdb } })
    }
}
