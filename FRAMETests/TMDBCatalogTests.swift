import XCTest
@testable import FRAME

/// The TMDB adapter, exercised against a recording transport.
///
/// Fixtures below are synthetic: they follow the shape of TMDB's documented v3 responses but the
/// titles, people and numbers are made up for the test. They never ship in the app.
final class TMDBCatalogTests: XCTestCase {
    // MARK: Recording transport

    final class Recorder: @unchecked Sendable {
        struct Request: Equatable {
            let path: String
            let query: [String: String]
        }

        private let lock = NSLock()
        private var stored: [Request] = []
        let respond: @Sendable (Request) throws -> String

        init(respond: @escaping @Sendable (Request) throws -> String) {
            self.respond = respond
        }

        var requests: [Request] { lock.withLock { stored } }

        var transport: CatalogTransport {
            CatalogTransport { path, items in
                let request = Request(path: path, query: Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") }))
                self.lock.withLock { self.stored.append(request) }
                return Data(try self.respond(request).utf8)
            }
        }
    }

    private func client(_ recorder: Recorder, region: String = "US") -> CatalogClient {
        TMDBCatalog.client(transport: recorder.transport, region: region, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    }

    func testAnAnswerInAnUnexpectedShapeIsReportedAndNotKept() async throws {
        let answer = LockedBox(#"{"success": false}"#)
        let catalog = TMDBCatalog.client(
            transport: .cached(by: ResponseCache()) { _, _ in Data(answer.value.utf8) },
            region: "US", now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        do {
            _ = try await catalog.list(.trending(.movie), 1)
            XCTFail("There's no list in that answer")
        } catch { XCTAssertEqual(error as? BackendError, .invalidResponse) }
        answer.value = Fixtures.singleMovieSearch
        let page = try await catalog.list(.trending(.movie), 1)
        XCTAssertEqual(page.items.count, 1, "The next try asks again")
    }

    // MARK: Search requests

    func testSearchSendsTheTypedTextToTheProvider() async throws {
        let recorder = Recorder { _ in Fixtures.multiSearch }
        let page = try await client(recorder).search(SearchQuery(text: "heat", scope: .all, year: nil), 1)

        XCTAssertEqual(recorder.requests, [
            .init(path: "/search/multi", query: ["query": "heat", "page": "1", "language": "en-US"]),
        ])
        XCTAssertEqual(page.items.count, 3)
        XCTAssertEqual(page.totalPages, 4)
        XCTAssertTrue(page.hasMore)
    }

    func testResultsComeFromTheProviderResponseNotABuiltInList() async throws {
        // Same query, two different provider answers → two different result sets.
        let answers = LockedBox([Fixtures.multiSearch, Fixtures.singleMovieSearch])
        let recorder = Recorder { _ in
            let next = answers.value.removeFirst()
            return next
        }
        let catalog = client(recorder)
        let query = SearchQuery(text: "anything", scope: .all, year: nil)
        let first = try await catalog.search(query, 1).items.map(\.id)
        let second = try await catalog.search(query, 1).items.map(\.id)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(second, ["t|tmdb:movie:900001"])
        XCTAssertFalse(second.contains { id in PlaceholderCatalog.all.contains { "t|\($0.id)" == id } })
    }

    func testScopesUseTheMatchingEndpoint() async throws {
        let recorder = Recorder { request in
            request.path == "/search/person" ? Fixtures.personSearch : Fixtures.singleMovieSearch
        }
        let catalog = client(recorder)
        _ = try await catalog.search(SearchQuery(text: "a", scope: .movies, year: nil), 1)
        _ = try await catalog.search(SearchQuery(text: "a", scope: .series, year: nil), 2)
        let people = try await catalog.search(SearchQuery(text: "a", scope: .people, year: nil), 1)

        XCTAssertEqual(recorder.requests.map(\.path), ["/search/movie", "/search/tv", "/search/person"])
        XCTAssertEqual(recorder.requests[1].query["page"], "2")
        guard case let .person(person) = people.items.first else { return XCTFail("Expected a person") }
        XCTAssertEqual(person.name, "Fixture Director")
        XCTAssertEqual(person.roleLabel, "Director")
        XCTAssertEqual(person.knownFor, ["Fixture Feature"])
    }

    func testYearQueriesLeadWithThatYearAndKeepTheTypedText() async throws {
        let recorder = Recorder { request in
            switch request.path {
            case "/search/movie": Fixtures.singleMovieSearch
            case "/search/tv": Fixtures.emptyPage
            default: Fixtures.multiSearch
            }
        }
        let page = try await client(recorder).search(SearchQuery(text: "dune", scope: .all, year: 1984), 1)

        let byPath = Dictionary(grouping: recorder.requests, by: \.path)
        XCTAssertEqual(byPath["/search/multi"]?.first?.query["query"], "dune 1984", "Titles that contain a year still match")
        XCTAssertEqual(byPath["/search/movie"]?.first?.query["primary_release_year"], "1984")
        XCTAssertEqual(byPath["/search/movie"]?.first?.query["query"], "dune")
        XCTAssertEqual(byPath["/search/tv"]?.first?.query["first_air_date_year"], "1984")
        XCTAssertEqual(page.items.first?.id, "t|tmdb:movie:900001", "The year match leads")
        XCTAssertEqual(page.items.count, Set(page.items.map(\.id)).count, "No duplicates across merged results")
    }

    func testTheTypedTitleLeadsBiggerFilmsFromTheSameYear() async throws {
        // A small film and a much more popular one from the same year; only the first is named as typed.
        let yearResults = #"""
        {"page":1,"total_pages":1,"total_results":2,"results":[
          {"id":900010,"title":"Big Fixture Comedy","release_date":"2004-02-13","poster_path":"/big.jpg","genre_ids":[35],"original_language":"en","vote_count":8000,"popularity":90},
          {"id":900011,"title":"Fixture: Primer","original_title":"Fixture: Primer","release_date":"2004-10-08","poster_path":"/small.jpg","genre_ids":[878],"original_language":"en","vote_count":2600,"popularity":12}
        ]}
        """#
        let recorder = Recorder { request in request.path == "/search/movie" ? yearResults : Fixtures.emptyPage }
        let page = try await client(recorder).search(SearchQuery(text: "fixture primer", scope: .movies, year: 2004), 1)

        XCTAssertEqual(page.items.first?.id, "t|tmdb:movie:900011", "The exact title leads, whatever its popularity")
        XCTAssertEqual(page.items.dropFirst().first?.id, "t|tmdb:movie:900010")
    }

    func testYearFilterOnlyAppliesToTheFirstPage() async throws {
        let recorder = Recorder { _ in Fixtures.multiSearch }
        _ = try await client(recorder).search(SearchQuery(text: "dune", scope: .all, year: 1984), 2)
        XCTAssertEqual(recorder.requests.map(\.path), ["/search/multi"])
    }

    // MARK: Search mapping

    func testMultiSearchMapsEachMediaType() async throws {
        let recorder = Recorder { _ in Fixtures.multiSearch }
        let hits = try await client(recorder).search(SearchQuery(text: "x", scope: .all, year: nil), 1).items

        guard case let .title(movie) = hits[0], case let .title(series) = hits[1], case let .person(person) = hits[2] else {
            return XCTFail("Unexpected hits \(hits)")
        }
        XCTAssertEqual(movie.id, .tmdb(.movie, 900001))
        XCTAssertEqual(movie.name, "Fixture Feature")
        XCTAssertEqual(movie.distinctOriginalName, "Fixture Original")
        XCTAssertEqual(movie.year, 1995)
        XCTAssertEqual(movie.genres, [.crime, .drama])
        XCTAssertEqual(movie.originalLanguage, "French")
        XCTAssertEqual(movie.rating?.voteCount, 1234)
        XCTAssertEqual(movie.artwork.poster?.small.absoluteString, "https://image.tmdb.org/t/p/w342/poster.jpg")
        XCTAssertEqual(movie.artwork.poster?.large.absoluteString, "https://image.tmdb.org/t/p/w780/poster.jpg")

        XCTAssertEqual(series.id, .tmdb(.series, 900002))
        XCTAssertTrue(series.isSeries)
        XCTAssertEqual(series.genres, [.scienceFiction, .fantasy])
        XCTAssertNil(series.year, "Missing first air date stays missing")
        XCTAssertNil(series.artwork.poster, "Missing poster stays missing")
        XCTAssertEqual(series.synopsis, "")
        XCTAssertNil(series.rating, "No votes, no rating")

        XCTAssertEqual(person.id, .tmdb(900003))
        XCTAssertEqual(person.profile?.small.absoluteString, "https://image.tmdb.org/t/p/w185/face.jpg")
    }

    // MARK: Lists

    func testListsMapToProviderEndpoints() async throws {
        let recorder = Recorder { _ in Fixtures.singleMovieSearch }
        let catalog = client(recorder, region: "GB")
        _ = try await catalog.list(.trending(nil), 1)
        _ = try await catalog.list(.popular(.series), 3)
        _ = try await catalog.list(.nowPlaying, 1)
        _ = try await catalog.list(.genres([.scienceFiction, .fantasy], .series), 1)
        _ = try await catalog.list(.hiddenGems([.mystery]), 1)
        _ = try await catalog.list(.language(code: "ko", kind: .movie), 1)
        _ = try await catalog.list(.recommendations(.tmdb(.movie, 42)), 1)
        _ = try await catalog.list(.similar(.tmdb(.series, 7)), 1)
        _ = try await catalog.list(.starring(.tmdb(99)), 1)
        _ = try await catalog.list(.upcoming, 1)

        let requests = recorder.requests
        XCTAssertEqual(requests.map(\.path), [
            "/trending/all/week", "/tv/popular", "/movie/now_playing", "/discover/tv", "/discover/movie",
            "/discover/movie", "/movie/42/recommendations", "/tv/7/similar", "/discover/movie", "/discover/movie",
        ])
        XCTAssertEqual(requests[1].query["page"], "3")
        XCTAssertNil(requests[1].query["region"], "Series lists aren't regional")
        XCTAssertEqual(requests[2].query["region"], "GB")
        XCTAssertEqual(requests[3].query["with_genres"], "10765", "Sci-fi and fantasy share one series genre")
        XCTAssertEqual(requests[4].query["with_genres"], "9648")
        XCTAssertEqual(requests[4].query["vote_count.lte"], "2500")
        XCTAssertEqual(requests[5].query["with_original_language"], "ko")
        XCTAssertEqual(requests[8].query["with_cast"], "99")
        XCTAssertEqual(requests[9].query["release_date.gte"], "2027-01-15")
        XCTAssertEqual(requests[9].query["with_release_type"], "2|3")
    }

    func testSampleIDsNeverReachTheProvider() async throws {
        let recorder = Recorder { _ in Fixtures.singleMovieSearch }
        let page = try await client(recorder).list(.recommendations(PlaceholderCatalog.title("arrival").id), 1)
        XCTAssertTrue(page.items.isEmpty)
        XCTAssertTrue(recorder.requests.isEmpty)
    }

    func testDirectorListUsesOnlyDirectingCredits() async throws {
        let recorder = Recorder { _ in Fixtures.personMovieCredits }
        let page = try await client(recorder).list(.directedBy(.tmdb(5)), 1)
        XCTAssertEqual(recorder.requests.first?.path, "/person/5/movie_credits")
        XCTAssertEqual(page.items.map(\.name), ["Directed Later", "Directed Earlier"], "Newest first, writing credit excluded")
    }

    // MARK: Details

    func testMovieDetailsMapping() async throws {
        let recorder = Recorder { _ in Fixtures.movieDetails }
        let details = try await client(recorder).details(.tmdb(.movie, 900001))

        XCTAssertEqual(recorder.requests.first?.path, "/movie/900001")
        XCTAssertEqual(recorder.requests.first?.query["append_to_response"], "credits,videos,similar,recommendations,release_dates,external_ids")
        XCTAssertEqual(details.title.runtimeMinutes, 128)
        XCTAssertEqual(details.title.directors, ["Fixture Director"])
        XCTAssertEqual(details.title.cinematographer, "Fixture DP")
        XCTAssertEqual(details.cast.map(\.person.name), ["Lead Actor", "Second Actor"], "Billing order")
        XCTAssertEqual(details.cast.first?.character, "The Lead")
        XCTAssertEqual(details.crew.first?.job, "Director")
        XCTAssertEqual(details.certification, "R")
        XCTAssertEqual(details.tagline, "A fixture tagline.")
        XCTAssertEqual(details.trailers.map(\.name), ["Official Trailer", "Teaser"], "YouTube only, official trailer first")
        XCTAssertEqual(details.trailers.first?.url.absoluteString, "https://www.youtube.com/watch?v=abc123DEF45")
        XCTAssertEqual(details.theatricalRelease?.kind, .theatrical)
        XCTAssertEqual(details.regionalReleases.count, 2)
        XCTAssertEqual(details.similar.map(\.id), [.tmdb(.movie, 900010)], "The title itself is never 'similar' to itself")
        XCTAssertEqual(details.countries, ["France"])
    }

    func testMovieWithMissingDataStaysHonest() async throws {
        let recorder = Recorder { _ in Fixtures.sparseMovieDetails }
        let details = try await client(recorder).details(.tmdb(.movie, 900099))
        XCTAssertNil(details.title.runtimeMinutes, "A runtime of 0 means unknown")
        XCTAssertNil(details.title.releaseDate)
        XCTAssertNil(details.certification)
        XCTAssertNil(details.tagline)
        XCTAssertTrue(details.title.directors.isEmpty)
        XCTAssertTrue(details.cast.isEmpty)
        XCTAssertTrue(details.trailers.isEmpty)
        XCTAssertNil(details.theatricalRelease)
        XCTAssertEqual(details.title.synopsis, "")
    }

    func testSeriesDetailsMapping() async throws {
        let recorder = Recorder { _ in Fixtures.seriesDetails }
        let details = try await client(recorder).details(.tmdb(.series, 900002))

        XCTAssertEqual(recorder.requests.first?.path, "/tv/900002")
        XCTAssertEqual(details.creators.map(\.name), ["Fixture Creator"])
        XCTAssertEqual(details.title.directors, ["Fixture Creator"], "Series credit creators")
        XCTAssertEqual(details.seasons.map(\.number), [1, 2, 0], "Specials last")
        XCTAssertEqual(details.numberOfEpisodes, 18)
        XCTAssertEqual(details.certification, "TV-MA")
        XCTAssertEqual(details.cast.first?.episodeCount, 18)
        XCTAssertEqual(details.cast.first?.character, "Detective")
        XCTAssertEqual(details.nextEpisode?.codeText, "S2 · E9")
        XCTAssertNil(details.nextEpisode?.name, "Unannounced episode titles stay unannounced")
        XCTAssertEqual(details.title.runtimeMinutes, 52)
    }

    func testSeasonMapping() async throws {
        let recorder = Recorder { _ in Fixtures.season }
        let season = try await client(recorder).season(.tmdb(.series, 900002), 1)
        XCTAssertEqual(recorder.requests.first?.path, "/tv/900002/season/1")
        XCTAssertEqual(season.episodes.map(\.number), [1, 2])
        XCTAssertNil(season.episodes[1].airDate)
        XCTAssertNil(season.episodes[1].runtimeMinutes)
    }

    func testPersonMapping() async throws {
        let recorder = Recorder { _ in Fixtures.person }
        let person = try await client(recorder).person(.tmdb(900003))
        XCTAssertEqual(recorder.requests.first?.query["append_to_response"], "combined_credits")
        XCTAssertEqual(person.summary.name, "Fixture Director")
        XCTAssertEqual(person.credits(in: .directing).map(\.title.name), ["Fixture Feature"])
        XCTAssertEqual(person.credits(in: .acting).map(\.title.name), ["Cameo Film"], "Talk-show appearances as self are left out")
        XCTAssertNotNil(person.birthday)
        XCTAssertNil(person.deathday)
    }

    func testFindPersonPrefersExactNames() async throws {
        let recorder = Recorder { _ in Fixtures.personSearchTwo }
        let person = try await client(recorder).findPerson("Exact Name")
        XCTAssertEqual(person?.id, .tmdb(2))
    }

    func testFindTitleUsesTheYear() async throws {
        let recorder = Recorder { _ in Fixtures.singleMovieSearch }
        let title = try await client(recorder).findTitle(TitleReference(name: "Fixture Feature", year: 1995, kind: .movie))
        XCTAssertEqual(recorder.requests.first?.query["primary_release_year"], "1995")
        XCTAssertEqual(title?.id, .tmdb(.movie, 900001))
    }

    // MARK: Pieces

    func testGenresMapBothWays() {
        XCTAssertEqual(TMDBGenres.genres(forIDs: [10759, 28]), [.action, .adventure], "Deduplicated")
        XCTAssertEqual(TMDBGenres.genres(forIDs: [99999]), [])
        XCTAssertEqual(TMDBGenres.id(for: .scienceFiction, kind: .movie), 878)
        XCTAssertEqual(TMDBGenres.id(for: .scienceFiction, kind: .series), 10765)
        XCTAssertNil(TMDBGenres.id(for: .horror, kind: .series), "No series horror genre at TMDB")
        for genre in Genre.allCases where genre != .kids && genre != .news && genre != .reality && genre != .soap && genre != .talk {
            XCTAssertNotNil(TMDBGenres.id(for: genre, kind: .movie), "\(genre)")
        }
    }

    func testLanguages() {
        XCTAssertEqual(TMDBLanguages.name(for: "ko"), "Korean")
        XCTAssertEqual(TMDBLanguages.name(for: "cn"), "Cantonese")
        XCTAssertNil(TMDBLanguages.name(for: "xx"))
        XCTAssertNil(TMDBLanguages.name(for: ""))
        XCTAssertEqual(TMDBLanguages.code(forName: "Korean"), "ko")
        XCTAssertEqual(TMDBLanguages.code(forName: "French"), "fr")
        XCTAssertEqual(TMDBLanguages.code(forName: "Cantonese"), "cn")
    }

    func testDatesAreCalendarDays() {
        let date = try? XCTUnwrap(TMDBMapper.date("2024-02-27"))
        let parts = date.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
        XCTAssertEqual(parts?.year, 2024)
        XCTAssertEqual(parts?.month, 2)
        XCTAssertEqual(parts?.day, 27)
        XCTAssertNil(TMDBMapper.date(""))
        XCTAssertNil(TMDBMapper.date("2024"))
        XCTAssertNil(TMDBMapper.date(nil))
    }

    func testBackendErrorsAreClassified() {
        XCTAssertEqual(CatalogTransport.classify(status: 503, body: Data(#"{"error":"catalog_not_configured"}"#.utf8)), .catalogNotConnected)
        XCTAssertEqual(CatalogTransport.classify(status: 503, body: Data(#"{"error":"rate_limited"}"#.utf8)), .rateLimited)
        XCTAssertEqual(CatalogTransport.classify(status: 404, body: Data()), .notFound)
        XCTAssertEqual(CatalogTransport.classify(status: 401, body: Data()), .unauthorized)
        XCTAssertEqual(CatalogTransport.classify(status: 502, body: Data()), .server(status: 502))
        XCTAssertTrue(BackendError.server(status: 504).isTransient)
        XCTAssertFalse(BackendError.notFound.isTransient)
    }

    func testMalformedResponsesBecomeAReadableError() async {
        let recorder = Recorder { _ in "{ not json" }
        do {
            _ = try await client(recorder).details(.tmdb(.movie, 1))
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? BackendError, .invalidResponse)
        }
    }

    func testTheAppIsConfiguredForTheBackend() throws {
        // Config/Local.xcconfig names the backend; no provider credential is in the app.
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertFalse(info.keys.contains { $0.localizedCaseInsensitiveContains("tmdb") })
        guard let config = BackendConfig.main else { throw XCTSkip("No backend set in Config/Local.xcconfig") }
        XCTAssertEqual(config.baseURL.host()?.hasSuffix(".supabase.co"), true)
        XCTAssertTrue(config.publishableKey.hasPrefix("sb_publishable_"), "Only the public key ships")
    }
}

// MARK: - Fixtures

enum Fixtures {
    static let emptyPage = #"{"page":1,"results":[],"total_pages":1,"total_results":0}"#

    static let multiSearch = #"""
    {"page":1,"total_pages":4,"total_results":61,"results":[
      {"id":900001,"media_type":"movie","title":"Fixture Feature","original_title":"Fixture Original",
       "release_date":"1995-12-15","overview":"A synthetic synopsis.","poster_path":"/poster.jpg",
       "backdrop_path":"/backdrop.jpg","genre_ids":[80,18],"original_language":"fr",
       "vote_average":7.9,"vote_count":1234,"popularity":40.5},
      {"id":900002,"media_type":"tv","name":"Fixture Series","original_name":"Fixture Series",
       "first_air_date":"","overview":"","poster_path":null,"genre_ids":[10765],
       "original_language":"en","vote_average":0,"vote_count":0},
      {"id":900003,"media_type":"person","name":"Fixture Director","known_for_department":"Directing",
       "profile_path":"/face.jpg","known_for":[{"id":900001,"media_type":"movie","title":"Fixture Feature"}]}
    ]}
    """#

    static let singleMovieSearch = #"""
    {"page":1,"total_pages":1,"total_results":1,"results":[
      {"id":900001,"media_type":"movie","title":"Fixture Feature","release_date":"1995-12-15","poster_path":"/poster.jpg",
       "genre_ids":[80],"original_language":"en","vote_average":7.9,"vote_count":1234,"popularity":99}
    ]}
    """#

    static let personSearch = #"""
    {"page":1,"total_pages":1,"total_results":1,"results":[
      {"id":900003,"name":"Fixture Director","known_for_department":"Directing","profile_path":null,
       "known_for":[{"id":900001,"media_type":"movie","title":"Fixture Feature"}]}
    ]}
    """#

    static let personSearchTwo = #"""
    {"page":1,"total_pages":1,"total_results":2,"results":[
      {"id":1,"name":"Exact Name Junior","known_for_department":"Acting"},
      {"id":2,"name":"Exact Name","known_for_department":"Directing"}
    ]}
    """#

    static let personMovieCredits = #"""
    {"cast":[],"crew":[
      {"id":11,"title":"Directed Earlier","release_date":"2001-05-01","job":"Director","department":"Directing"},
      {"id":12,"title":"Written Only","release_date":"2010-05-01","job":"Screenplay","department":"Writing"},
      {"id":13,"title":"Directed Later","release_date":"2015-05-01","job":"Director","department":"Directing"}
    ]}
    """#

    static let movieDetails = #"""
    {"id":900001,"title":"Fixture Feature","original_title":"Fixture Feature","overview":"A synthetic synopsis.",
     "tagline":"A fixture tagline.","release_date":"1995-12-15","runtime":128,"status":"Released",
     "genres":[{"id":80,"name":"Crime"}],"original_language":"en","poster_path":"/p.jpg","backdrop_path":"/b.jpg",
     "vote_average":7.9,"vote_count":1234,"popularity":10,
     "production_countries":[{"iso_3166_1":"FR","name":"France"}],
     "spoken_languages":[{"english_name":"English","name":"English"}],
     "credits":{
       "cast":[{"id":2,"name":"Second Actor","character":"Partner","order":1},
               {"id":1,"name":"Lead Actor","character":"The Lead","order":0}],
       "crew":[{"id":3,"name":"Fixture DP","job":"Director of Photography","department":"Camera"},
               {"id":4,"name":"Fixture Director","job":"Director","department":"Directing"},
               {"id":5,"name":"Grip","job":"Key Grip","department":"Crew"}]},
     "videos":{"results":[
       {"id":"v1","key":"teaserKey01","site":"YouTube","type":"Teaser","name":"Teaser","official":true,"published_at":"1995-01-01"},
       {"id":"v2","key":"vimeo","site":"Vimeo","type":"Trailer","name":"Vimeo Trailer","official":true},
       {"id":"v3","key":"abc123DEF45","site":"YouTube","type":"Trailer","name":"Official Trailer","official":true,"published_at":"1995-06-01"},
       {"id":"v4","key":"bts","site":"YouTube","type":"Featurette","name":"Behind the Scenes","official":true}]},
     "similar":{"page":1,"total_pages":1,"total_results":2,"results":[
       {"id":900001,"title":"Fixture Feature"},{"id":900010,"title":"Neighbor Film"}]},
     "recommendations":{"page":1,"total_pages":1,"total_results":0,"results":[]},
     "release_dates":{"results":[{"iso_3166_1":"US","release_dates":[
       {"certification":"","release_date":"1995-09-10T00:00:00.000Z","type":1},
       {"certification":"R","release_date":"1995-12-15T00:00:00.000Z","type":3}]}]}}
    """#

    static let sparseMovieDetails = #"""
    {"id":900099,"title":"Sparse Film","overview":null,"tagline":"","release_date":"","runtime":0,
     "credits":{"cast":[],"crew":[]},"videos":{"results":[]},"release_dates":{"results":[]}}
    """#

    static let seriesDetails = #"""
    {"id":900002,"name":"Fixture Series","original_name":"Fixture Series","overview":"Synthetic.",
     "first_air_date":"2020-03-01","last_air_date":"2024-02-01","status":"Returning Series",
     "episode_run_time":[52],"genres":[{"id":18,"name":"Drama"}],"original_language":"en",
     "created_by":[{"id":7,"name":"Fixture Creator","profile_path":null}],
     "number_of_seasons":2,"number_of_episodes":18,
     "seasons":[{"season_number":0,"name":"Specials","episode_count":2},
                {"season_number":2,"name":"Season 2","episode_count":10,"air_date":"2024-01-01"},
                {"season_number":1,"name":"Season 1","episode_count":8,"air_date":"2020-03-01"}],
     "next_episode_to_air":{"episode_number":9,"season_number":2,"name":"","air_date":"2027-02-01"},
     "aggregate_credits":{"cast":[{"id":8,"name":"Series Lead","roles":[{"character":"Detective","episode_count":18}],
                                   "total_episode_count":18,"order":0}],
                          "crew":[{"id":9,"name":"Composer","jobs":[{"job":"Original Music Composer","episode_count":18}]}]},
     "videos":{"results":[]},
     "content_ratings":{"results":[{"iso_3166_1":"DE","rating":"16"},{"iso_3166_1":"US","rating":"TV-MA"}]}}
    """#

    static let season = #"""
    {"season_number":1,"name":"Season 1","overview":"","air_date":"2020-03-01","episodes":[
      {"episode_number":1,"season_number":1,"name":"Pilot","overview":"Synthetic.","air_date":"2020-03-01","runtime":55},
      {"episode_number":2,"season_number":1,"name":"Second","overview":"","air_date":null,"runtime":null}
    ]}
    """#

    static let person = #"""
    {"id":900003,"name":"Fixture Director","biography":"Synthetic biography.","birthday":"1970-01-02",
     "deathday":null,"place_of_birth":"Somewhere","known_for_department":"Directing","profile_path":"/face.jpg",
     "combined_credits":{
       "cast":[{"id":31,"media_type":"movie","title":"Cameo Film","release_date":"2005-01-01","character":"Bartender"},
               {"id":32,"media_type":"tv","name":"Late Show","first_air_date":"1990-01-01","character":"Self"}],
       "crew":[{"id":900001,"media_type":"movie","title":"Fixture Feature","release_date":"1995-12-15","job":"Director","department":"Directing"}]}}
    """#
}
