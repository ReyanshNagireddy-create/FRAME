import Foundation

/// `CatalogClient` backed by TMDB (through FRAME's catalog proxy).
///
/// This adapter is the only code that knows TMDB's paths, parameters and response shapes.
enum TMDBCatalog {
    static let language = "en-US"

    static func client(transport: CatalogTransport, region: String, now: @escaping @Sendable () -> Date = { Date() }) -> CatalogClient {
        let api = API(transport: transport, region: region, now: now)
        return CatalogClient(
            search: { query, page in try await api.search(query, page: page) },
            list: { query, page in try await api.list(query, page: page) },
            details: { id in try await api.details(id) },
            season: { series, number in try await api.season(series, number: number) },
            person: { id in try await api.person(id) },
            findTitle: { reference in try await api.findTitle(reference) },
            findPerson: { name in try await api.findPerson(name) }
        )
    }

    struct API: Sendable {
        let transport: CatalogTransport
        let region: String
        let now: @Sendable () -> Date

        // MARK: Search

        func search(_ query: SearchQuery, page: Int) async throws -> Page<SearchHit> {
            let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return .empty }

            // The words exactly as typed, so titles containing a year ("Wonder Woman 1984",
            // "2001: A Space Odyssey") still match.
            let typed = [text, query.year.map(String.init)].compactMap { $0 }.joined(separator: " ")
            let path: String
            let defaultKind: Title.Kind?
            switch query.scope {
            case .all: (path, defaultKind) = ("/search/multi", nil)
            case .movies: (path, defaultKind) = ("/search/movie", .movie)
            case .series: (path, defaultKind) = ("/search/tv", .series)
            case .people: (path, defaultKind) = ("/search/person", nil)
            }

            async let typedPage: TMDBPage<TMDBListItem> = get(path, ["query": typed, "page": "\(page)"])

            // On the first page, titles from the typed year lead.
            var yearHits: [SearchHit] = []
            if page == 1, let year = query.year, query.scope != .people {
                async let movies: [SearchHit] = query.scope == .series ? [] : yearMatches(text, year: year, kind: .movie)
                async let series: [SearchHit] = query.scope == .movies ? [] : yearMatches(text, year: year, kind: .series)
                yearHits = try await mergeByRelevance(text, movies, series)
            }

            let response = try await typedPage
            let typedHits = response.results.compactMap {
                query.scope == .people ? TMDBMapper.person($0).map(SearchHit.person) : TMDBMapper.searchHit($0, defaultKind: defaultKind)
            }
            var seen = Set<String>()
            let hits = (yearHits + typedHits).filter { seen.insert($0.id).inserted }
            return TMDBMapper.page(response, items: hits)
        }

        private func yearMatches(_ text: String, year: Int, kind: Title.Kind) async throws -> [SearchHit] {
            let response: TMDBPage<TMDBListItem> = kind == .movie
                ? try await get("/search/movie", ["query": text, "primary_release_year": "\(year)"])
                : try await get("/search/tv", ["query": text, "first_air_date_year": "\(year)"])
            return TMDBMapper.titles(response.results, kind: kind).map(SearchHit.title)
        }

        /// Year matches in relevance order: titles named exactly as typed first (the most popular
        /// of those leading), then the rest in TMDB's own relevance order, films and series
        /// alternating. Sorting by popularity alone let a bigger film from the same year
        /// ("50 First Dates") jump ahead of the title that was typed ("Primer").
        private func mergeByRelevance(_ text: String, _ lhs: [SearchHit], _ rhs: [SearchHit]) -> [SearchHit] {
            let typed = Self.matchKey(text)
            var alternating: [SearchHit] = []
            for index in 0..<max(lhs.count, rhs.count) {
                if index < lhs.count { alternating.append(lhs[index]) }
                if index < rhs.count { alternating.append(rhs[index]) }
            }
            let exact = alternating.filter { isNamed($0, typed) }.sorted { popularity($0) > popularity($1) }
            return exact + alternating.filter { !isNamed($0, typed) }
        }

        private func isNamed(_ hit: SearchHit, _ key: String) -> Bool {
            guard case let .title(title) = hit, !key.isEmpty else { return false }
            return Self.matchKey(title.name) == key || title.originalName.map(Self.matchKey) == key
        }

        /// A title reduced for comparison: case, accents and punctuation ignored.
        static func matchKey(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }

        private func popularity(_ hit: SearchHit) -> Double {
            if case let .title(title) = hit { return title.popularity ?? 0 }
            return 0
        }

        // MARK: Lists

        func list(_ query: CatalogQuery, page: Int) async throws -> Page<Title> {
            let pageParam = ["page": "\(page)"]
            switch query {
            case let .trending(kind):
                let segment = kind.map(segment(for:)) ?? "all"
                return try await titles("/trending/\(segment)/week", pageParam, kind: kind)

            case let .trendingToday(kind):
                let segment = kind.map(segment(for:)) ?? "all"
                return try await titles("/trending/\(segment)/day", pageParam, kind: kind)

            case .onTheAir:
                return try await titles("/tv/on_the_air", pageParam, kind: .series)

            case let .popular(kind):
                return try await titles("/\(segment(for: kind))/popular", pageParam.merging(regionParam(kind)) { $1 }, kind: kind)

            case let .topRated(kind):
                return try await titles("/\(segment(for: kind))/top_rated", pageParam.merging(regionParam(kind)) { $1 }, kind: kind)

            case .nowPlaying:
                return try await titles("/movie/now_playing", pageParam.merging(["region": region]) { $1 }, kind: .movie)

            case .upcoming:
                // Regional theatrical/limited releases from today through six months out.
                let today = Self.day(now())
                let later = Self.day(Calendar.current.date(byAdding: .month, value: 6, to: now()) ?? now())
                return try await titles("/discover/movie", pageParam.merging([
                    "region": region,
                    "release_date.gte": today,
                    "release_date.lte": later,
                    "with_release_type": "2|3",
                    "sort_by": "popularity.desc",
                ]) { $1 }, kind: .movie)

            case .seriesPremieres:
                let today = Self.day(now())
                let later = Self.day(Calendar.current.date(byAdding: .month, value: 6, to: now()) ?? now())
                return try await titles("/discover/tv", pageParam.merging([
                    "first_air_date.gte": today,
                    "first_air_date.lte": later,
                    "sort_by": "popularity.desc",
                ]) { $1 }, kind: .series)

            case let .genres(genres, kind):
                let ids = genres.compactMap { TMDBGenres.id(for: $0, kind: kind) }
                var params = pageParam.merging(["sort_by": "popularity.desc", "vote_count.gte": kind == .movie ? "100" : "50"]) { $1 }
                if !ids.isEmpty { params["with_genres"] = Self.unique(ids).map(String.init).joined(separator: "|") }
                return try await titles("/discover/\(segment(for: kind))", params, kind: kind)

            case let .hiddenGems(genres):
                let ids = genres.compactMap { TMDBGenres.id(for: $0, kind: .movie) }
                var params = pageParam.merging([
                    "sort_by": "vote_average.desc",
                    "vote_average.gte": "7.2",
                    "vote_count.gte": "150",
                    "vote_count.lte": "2500",
                ]) { $1 }
                if !ids.isEmpty { params["with_genres"] = Self.unique(ids).map(String.init).joined(separator: "|") }
                return try await titles("/discover/movie", params, kind: .movie)

            case let .language(code, kind):
                return try await titles("/discover/\(segment(for: kind))", pageParam.merging([
                    "with_original_language": code,
                    "sort_by": "popularity.desc",
                    "vote_count.gte": kind == .movie ? "150" : "50",
                ]) { $1 }, kind: kind)

            case let .recommendations(id):
                guard let numeric = tmdbID(id) else { return .empty }
                return try await titles("/\(segment(for: id.kind))/\(numeric)/recommendations", pageParam, kind: id.kind)

            case let .similar(id):
                guard let numeric = tmdbID(id) else { return .empty }
                return try await titles("/\(segment(for: id.kind))/\(numeric)/similar", pageParam, kind: id.kind)

            case let .directedBy(person):
                guard let numeric = Int(person.value), person.provider == .tmdb else { return .empty }
                let credits: TMDBPersonCredits = try await get("/person/\(numeric)/movie_credits", [:])
                let directed = TMDBMapper.titles(credits.crew.filter { $0.job == "Director" }, kind: .movie)
                    .sorted { ($0.releaseDate ?? .distantFuture) > ($1.releaseDate ?? .distantFuture) }
                return Page(items: directed, page: 1, totalPages: 1, totalResults: directed.count)

            case let .starring(person):
                guard let numeric = Int(person.value), person.provider == .tmdb else { return .empty }
                return try await titles("/discover/movie", pageParam.merging([
                    "with_cast": "\(numeric)",
                    "sort_by": "popularity.desc",
                ]) { $1 }, kind: .movie)
            }
        }

        private func titles(_ path: String, _ params: [String: String], kind: Title.Kind?) async throws -> Page<Title> {
            let response: TMDBPage<TMDBListItem> = try await get(path, params)
            return TMDBMapper.page(response, items: TMDBMapper.titles(response.results, kind: kind))
        }

        private func regionParam(_ kind: Title.Kind) -> [String: String] {
            kind == .movie ? ["region": region] : [:]
        }

        // MARK: Details

        func details(_ id: MediaID) async throws -> TitleDetails {
            guard let numeric = tmdbID(id) else { throw BackendError.notFound }
            switch id.kind {
            case .movie:
                let movie: TMDBMovieDetails = try await get("/movie/\(numeric)", [
                    "append_to_response": "credits,videos,similar,recommendations,release_dates,external_ids",
                ])
                return TMDBMapper.movieDetails(movie, region: region)
            case .series:
                let series: TMDBTVDetails = try await get("/tv/\(numeric)", [
                    "append_to_response": "aggregate_credits,videos,similar,recommendations,content_ratings",
                ])
                return TMDBMapper.seriesDetails(series, region: region)
            }
        }

        func season(_ series: MediaID, number: Int) async throws -> SeasonDetails {
            guard let numeric = tmdbID(series), series.kind == .series else { throw BackendError.notFound }
            let season: TMDBSeasonDetails = try await get("/tv/\(numeric)/season/\(number)", [:])
            return TMDBMapper.season(season, seriesID: series)
        }

        func person(_ id: PersonID) async throws -> PersonDetails {
            guard id.provider == .tmdb, let numeric = Int(id.value) else { throw BackendError.notFound }
            let person: TMDBPersonDetails = try await get("/person/\(numeric)", ["append_to_response": "combined_credits"])
            return TMDBMapper.person(person)
        }

        // MARK: Resolution

        func findTitle(_ reference: TitleReference) async throws -> Title? {
            if let id = reference.mediaID, id.provider == .tmdb {
                return try await details(id).title
            }
            var params = ["query": reference.name]
            let path: String
            switch reference.kind {
            case .movie:
                path = "/search/movie"
                if let year = reference.year { params["primary_release_year"] = "\(year)" }
            case .series:
                path = "/search/tv"
                if let year = reference.year { params["first_air_date_year"] = "\(year)" }
            }
            let response: TMDBPage<TMDBListItem> = try await get(path, params)
            return TMDBMapper.titles(response.results, kind: reference.kind).first
        }

        func findPerson(_ name: String) async throws -> PersonSummary? {
            let response: TMDBPage<TMDBListItem> = try await get("/search/person", ["query": name])
            let people = response.results.compactMap(TMDBMapper.person)
            // Prefer an exact name match over a more popular partial one.
            return people.first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                ?? people.first
        }

        // MARK: Plumbing

        private func get<Response: Decodable & SendableMetatype>(_ path: String, _ params: [String: String]) async throws -> Response {
            var items = params.map { URLQueryItem(name: $0.key, value: $0.value) }
            items.append(URLQueryItem(name: "language", value: TMDBCatalog.language))
            let data = try await transport.get(path, items) { data in
                (try? JSONDecoder.tmdb.decode(Response.self, from: data)) != nil
            }
            do {
                return try JSONDecoder.tmdb.decode(Response.self, from: data)
            } catch {
                throw BackendError.invalidResponse
            }
        }

        private func segment(for kind: Title.Kind) -> String {
            kind == .movie ? "movie" : "tv"
        }

        private func tmdbID(_ id: MediaID) -> Int? {
            id.provider == .tmdb ? Int(id.value) : nil
        }

        static func day(_ date: Date) -> String {
            let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
        }

        static func unique(_ values: [Int]) -> [Int] {
            var seen = Set<Int>()
            return values.filter { seen.insert($0).inserted }
        }
    }
}
