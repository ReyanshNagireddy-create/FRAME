import Foundation

/// Builds the Discover feed from the live catalog.
///
/// Discover leads with what everyone is watching — today's top ten, popular films and series, new
/// releases and the big genres — and weaves rows built from the viewer's taste in between, so the
/// page celebrates every kind of film rather than one corner of cinema.
///
/// The engine is rule-based and transparent (TMDB's terms bar using its data with machine
/// learning). Each row comes from a real catalog query. Each item's match score is personal
/// compatibility — overlap with favorite genres and languages, a boost when it comes from a
/// favorite film, director or actor, and a small lift for well-rated, widely seen titles — never a
/// quality verdict. Every reason states only facts the score was built from.
struct DiscoverFeedBuilder: Sendable {
    let catalog: CatalogClient
    let now: Date
    var region: String = CatalogRegion.current

    /// Minimum items for a row to be worth showing.
    static let minimumRowSize = 4
    /// Items a row starts with; more pages load as it scrolls.
    static let maximumRowSize = 20
    /// Titles in the hero carousel.
    static let spotlightSize = 6

    typealias Source = DiscoverSource

    struct Plan: Sendable {
        let source: Source
        let query: CatalogQuery
    }

    func build(profile: TasteProfile, favorites pinned: [Title], filter: DiscoverFilter = .all) async throws -> DiscoverFeed {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0

        // What the personal rows are built around: favorite titles, a director and an actor,
        // rotating daily so Discover changes over time.
        let favoriteReferences = rotate(profile.favoriteTitles.filter { filter.includes($0.kind) }, by: day)
        let pinnedInFilter = pinned.filter { filter.includes($0.kind) }
        async let resolvedFavorites = resolveTitles(Array(favoriteReferences.prefix(max(0, 2 - pinnedInFilter.count))))
        async let director = filter == .series ? nil : resolvePerson(rotate(profile.favoriteDirectors, by: day).first, in: profile)
        async let actor = filter == .series ? nil : resolvePerson(rotate(profile.favoriteActors, by: day).first, in: profile)

        let anchors = Array((rotate(pinnedInFilter, by: day) + (await resolvedFavorites)).prefix(2))
        let plans = self.plans(
            filter: filter,
            profile: profile,
            day: day,
            anchors: anchors,
            director: await director,
            actor: await actor
        )
        let spotlightQuery = CatalogQuery.trendingToday(filter.kind)

        // Load every row at once; a failed row is left out rather than failing the feed.
        let outcomes = await withTaskGroup(of: (Int, Result<Page<Title>, Error>).self) { group in
            for (index, plan) in plans.enumerated() {
                group.addTask {
                    do { return (index, .success(try await catalog.list(plan.query, 1))) }
                    catch { return (index, .failure(error)) }
                }
            }
            var results: [Int: Result<Page<Title>, Error>] = [:]
            for await (index, result) in group { results[index] = result }
            return results
        }

        let excluded = Set(pinned.map(\.id)).union(anchors.map(\.id))
        var used = Set<MediaID>()
        var sections: [DiscoverSection] = []
        var spotlightTitles: [Title] = []
        var firstError: Error?

        for (index, plan) in plans.enumerated() {
            switch outcomes[index] {
            case let .success(page)?:
                if plan.query == spotlightQuery {
                    spotlightTitles = page.items.filter {
                        $0.artwork.backdrop != nil && $0.artwork.poster != nil && !excluded.contains($0.id) && !isFavorite($0, profile)
                    }
                }
                let candidates = page.items.filter { title in
                    !excluded.contains(title.id)
                        && !isFavorite(title, profile)
                        && title.artwork.poster != nil
                        && belongs(title, in: plan.source)
                        // The top ten is a chart: its titles may appear in other rows too.
                        && (plan.source == .topTen || !used.contains(title.id))
                }
                var items = candidates.map { recommendation(for: $0, source: plan.source, profile: profile) }
                if !keepsProviderOrder(plan.source) {
                    items.sort { $0.affinity > $1.affinity }
                }
                items = Array(items.prefix(plan.source == .topTen ? 10 : Self.maximumRowSize))
                guard items.count >= Self.minimumRowSize else { continue }
                if plan.source != .topTen { used.formUnion(items.map(\.title.id)) }
                var section = section(for: plan, items: items, index: index)
                if plan.source != .topTen, page.page < page.totalPages { section.nextPage = page.page + 1 }
                sections.append(section)
            case let .failure(error)?:
                if firstError == nil, !(error is CancellationError) { firstError = error }
            case nil:
                continue
            }
        }

        let spotlight = Array(spotlightTitles.prefix(Self.spotlightSize))
            .map { recommendation(for: $0, source: .trending, profile: profile) }
        guard let featured = spotlight.first ?? featuredPick(from: sections) else {
            throw firstError ?? BackendError.invalidResponse
        }
        return DiscoverFeed(featured: featured, sections: sections, spotlight: spotlight)
    }

    /// The next page of a row, scored the same way and without titles the row already shows.
    func more(for section: DiscoverSection, profile: TasteProfile) async throws -> (items: [Recommendation], nextPage: Int?) {
        guard let query = section.query, let source = section.source, let pageNumber = section.nextPage else {
            return ([], nil)
        }
        let page = try await catalog.list(query, pageNumber)
        let shown = Set(section.items.map(\.id))
        let items = page.items
            .filter { !shown.contains($0.id) && $0.artwork.poster != nil && !isFavorite($0, profile) && belongs($0, in: source) }
            .map { recommendation(for: $0, source: source, profile: profile) }
        return (items, page.page < page.totalPages ? page.page + 1 : nil)
    }

    // MARK: Plans

    /// Orders rows for the viewer's discovery preference: "Hidden gems" brings lesser-known and
    /// international rows up to just after the Top 10; "Crowd favorites" moves them to the end;
    /// "Balanced" leaves the order alone.
    static func ordered(_ plans: [Plan], for discovery: DiscoveryPreference) -> [Plan] {
        func isDiscoveryRow(_ plan: Plan) -> Bool {
            switch plan.source {
            case .hiddenGems, .international: true
            default: false
            }
        }
        let discoveryRows = plans.filter(isDiscoveryRow)
        guard !discoveryRows.isEmpty else { return plans }
        let others = plans.filter { !isDiscoveryRow($0) }
        switch discovery {
        case .balanced:
            return plans
        case .familiar:
            return others + discoveryRows
        case .adventurous:
            let leading = Array(others.prefix { if case .topTen = $0.source { true } else { false } })
            return leading + discoveryRows + Array(others.dropFirst(leading.count))
        }
    }

    private func plans(
        filter: DiscoverFilter,
        profile: TasteProfile,
        day: Int,
        anchors: [Title],
        director: PersonSummary?,
        actor: PersonSummary?
    ) -> [Plan] {
        var plans: [Plan] = []
        let favoriteGenres = profile.favoriteGenres
        let language = rotate(profile.languages.filter { $0 != "English" }, by: day).first
            .flatMap { name in TMDBLanguages.code(forName: name).map { (name, $0) } }

        func becauseYouLove(_ index: Int) {
            guard anchors.indices.contains(index) else { return }
            plans.append(Plan(source: .becauseYouLove(anchors[index]), query: .recommendations(anchors[index].id)))
        }

        switch filter {
        case .all:
            plans.append(Plan(source: .topTen, query: .trendingToday(nil)))
            plans.append(Plan(source: .popular, query: .popular(.movie)))
            becauseYouLove(0)
            plans.append(Plan(source: .popularSeries, query: .popular(.series)))
            plans.append(Plan(source: .nowPlaying, query: .nowPlaying))
            plans.append(Plan(source: .genre(.action), query: .genres([.action], .movie)))
            if !favoriteGenres.isEmpty { plans.append(Plan(source: .forYou, query: .genres(favoriteGenres, .movie))) }
            plans.append(Plan(source: .genre(.comedy), query: .genres([.comedy], .movie)))
            plans.append(Plan(source: .topRated, query: .topRated(.movie)))
            plans.append(Plan(source: .genre(.scienceFiction), query: .genres([.scienceFiction], .movie)))
            plans.append(Plan(source: .upcoming, query: .upcoming))
            plans.append(Plan(source: .genre(.animation), query: .genres([.animation], .movie)))
            becauseYouLove(1)
            if let director { plans.append(Plan(source: .directedBy(director), query: .directedBy(director.id))) }
            plans.append(Plan(source: .hiddenGems, query: .hiddenGems(favoriteGenres)))
            if let actor { plans.append(Plan(source: .starring(actor), query: .starring(actor.id))) }
            plans.append(Plan(source: .genre(.horror), query: .genres([.horror], .movie)))
            if case let (name, code)? = language {
                plans.append(Plan(source: .international(language: name), query: .language(code: code, kind: .movie)))
            }
            plans.append(Plan(source: .genre(.family), query: .genres([.family], .movie)))

        case .movies:
            plans.append(Plan(source: .topTen, query: .trendingToday(.movie)))
            plans.append(Plan(source: .popular, query: .popular(.movie)))
            becauseYouLove(0)
            plans.append(Plan(source: .nowPlaying, query: .nowPlaying))
            plans.append(Plan(source: .genre(.action), query: .genres([.action], .movie)))
            plans.append(Plan(source: .genre(.comedy), query: .genres([.comedy], .movie)))
            if !favoriteGenres.isEmpty { plans.append(Plan(source: .forYou, query: .genres(favoriteGenres, .movie))) }
            plans.append(Plan(source: .genre(.scienceFiction), query: .genres([.scienceFiction], .movie)))
            plans.append(Plan(source: .topRated, query: .topRated(.movie)))
            plans.append(Plan(source: .genre(.animation), query: .genres([.animation], .movie)))
            plans.append(Plan(source: .upcoming, query: .upcoming))
            becauseYouLove(1)
            plans.append(Plan(source: .genre(.thriller), query: .genres([.thriller], .movie)))
            if let director { plans.append(Plan(source: .directedBy(director), query: .directedBy(director.id))) }
            plans.append(Plan(source: .genre(.romance), query: .genres([.romance], .movie)))
            plans.append(Plan(source: .genre(.horror), query: .genres([.horror], .movie)))
            plans.append(Plan(source: .hiddenGems, query: .hiddenGems(favoriteGenres)))
            plans.append(Plan(source: .genre(.documentary), query: .genres([.documentary], .movie)))
            if case let (name, code)? = language {
                plans.append(Plan(source: .international(language: name), query: .language(code: code, kind: .movie)))
            }

        case .series:
            plans.append(Plan(source: .topTen, query: .trendingToday(.series)))
            plans.append(Plan(source: .popularSeries, query: .popular(.series)))
            becauseYouLove(0)
            plans.append(Plan(source: .onTheAir, query: .onTheAir))
            plans.append(Plan(source: .seriesGenre(.comedy), query: .genres([.comedy], .series)))
            plans.append(Plan(source: .seriesGenre(.drama), query: .genres([.drama], .series)))
            plans.append(Plan(source: .topRatedSeries, query: .topRated(.series)))
            plans.append(Plan(source: .seriesGenre(.crime), query: .genres([.crime], .series)))
            plans.append(Plan(source: .seriesGenre(.scienceFiction), query: .genres([.scienceFiction], .series)))
            plans.append(Plan(source: .seriesGenre(.animation), query: .genres([.animation], .series)))
            becauseYouLove(1)
            plans.append(Plan(source: .seriesGenre(.documentary), query: .genres([.documentary], .series)))
            plans.append(Plan(source: .seriesGenre(.reality), query: .genres([.reality], .series)))
            if case let (name, code)? = language {
                plans.append(Plan(source: .international(language: name), query: .language(code: code, kind: .series)))
            }
        }

        plans = Self.ordered(plans, for: profile.discovery)

        // The hero carousel's list, when no row already loads it.
        let spotlightQuery = CatalogQuery.trendingToday(filter.kind)
        if !plans.contains(where: { $0.query == spotlightQuery }) {
            plans.append(Plan(source: .trending, query: spotlightQuery))
        }
        return plans
    }

    // MARK: Ordering

    func affinity(for title: Title, source: Source, profile: TasteProfile) -> Int {
        var score = 50
        let overlap = Set(title.genres).intersection(profile.favoriteGenres).count
        score += min(overlap, 3) * 8
        switch source {
        case .directedBy: score += 16
        case .starring: score += 12
        case .becauseYouLove: score += 10
        case .forYou: score += 4
        default: break
        }
        if let language = title.originalLanguage, language != "English", profile.languages.contains(language) {
            score += 6
        }
        // A small lift for titles audiences rate well, once enough people have rated them.
        if let rating = title.rating, rating.voteCount >= 200 {
            score += Int((min(max(rating.average - 6.5, -1.5), 2) * 3).rounded())
        }
        return min(max(score, 40), 99)
    }

    func recommendation(for title: Title, source: Source, profile: TasteProfile) -> Recommendation {
        Recommendation(
            title: title,
            affinity: affinity(for: title, source: source, profile: profile),
            reason: reason(for: title, source: source, profile: profile)
        )
    }

    func reason(for title: Title, source: Source, profile: TasteProfile) -> String {
        let lead: String
        switch source {
        case .topTen:
            lead = "One of today's trending titles on TMDB."
        case let .becauseYouLove(favorite):
            lead = "Recommended for fans of \(favorite.name), one of your favorites."
        case let .directedBy(person):
            lead = "Directed by \(person.name), one of your favorite directors."
        case let .starring(person):
            lead = "Stars \(person.name), one of your favorite actors."
        case .trending:
            lead = "Trending with TMDB's community this week."
        case .popular:
            lead = "One of the most popular films on TMDB right now."
        case .popularSeries:
            lead = "One of the most popular series on TMDB right now."
        case let .genre(genre), let .seriesGenre(genre):
            lead = "Popular in \(genre.displayName.lowercased()) on TMDB."
        case .nowPlaying:
            lead = "Listed by TMDB as now playing in theaters."
        case .onTheAir:
            lead = "New episodes air this week."
        case .hiddenGems:
            if let rating = title.rating, rating.isMeaningful {
                lead = "Rated \(rating.averageText)/10 by \(rating.voteCountText) TMDB members — loved, but not widely seen."
            } else {
                lead = "Well rated, but not widely seen."
            }
        case .forYou:
            lead = "Picked from your favorite genres."
        case .series:
            lead = "A popular series in genres you love."
        case let .international(language):
            lead = "\(language)-language — a language you watch in."
        case .topRated:
            lead = "Among TMDB members' highest-rated films."
        case .topRatedSeries:
            lead = "Among TMDB members' highest-rated series."
        case .upcoming:
            lead = "Coming soon to theaters."
        }

        switch source {
        case .genre, .seriesGenre, .forYou, .series: return lead
        default: break
        }
        let shared = title.genres.filter(profile.favoriteGenres.contains).prefix(2).map(\.displayName)
        guard !shared.isEmpty else { return lead }
        let genres = shared.formatted(.list(type: .and))
        return "\(lead) \(genres), \(shared.count == 1 ? "a genre" : "genres") you love."
    }

    // MARK: Sections

    private func section(for plan: Plan, items: [Recommendation], index: Int) -> DiscoverSection {
        let id = "row-\(index)"
        func make(_ id: String, _ eyebrow: String, _ title: String, _ reason: String, _ style: DiscoverSection.Style) -> DiscoverSection {
            DiscoverSection(id: id, eyebrow: eyebrow, title: title, reason: reason, style: style, items: items, query: plan.query, source: plan.source)
        }
        switch plan.source {
        case .topTen:
            return make("top-ten", "Top 10", "Top 10 Today", "Today's trending titles on TMDB.", .ranked)
        case let .becauseYouLove(favorite):
            return make("because-\(favorite.id)", "For you", "Because You Like \(favorite.name)",
                        "TMDB's recommendations for a title you love, ordered by how well each fits your taste.", .poster)
        case let .directedBy(person):
            return make("director-\(person.id)", "For you", "More from \(person.name)",
                        "Films directed by one of your favorite filmmakers.", .poster)
        case let .starring(person):
            return make("actor-\(person.id)", "For you", "Starring \(person.name)",
                        "Films with one of your favorite actors.", .poster)
        case .trending:
            return make(id, "Trending", "Trending This Week", "What TMDB's community is looking at now.", .landscape)
        case .popular:
            return make(id, "Popular", "Popular Movies", "The most popular films on TMDB right now.", .poster)
        case .popularSeries:
            return make(id, "Popular", "Popular TV Shows", "The most popular series on TMDB right now.", .landscape)
        case let .genre(genre):
            return make("genre-\(genre.rawValue)", "Genre", "Popular in \(genre.displayName)",
                        "The most popular \(genre.displayName.lowercased()) films on TMDB.", .poster)
        case let .seriesGenre(genre):
            return make("series-genre-\(genre.rawValue)", "Genre", "\(genre.displayName) Series",
                        "The most popular \(genre.displayName.lowercased()) series on TMDB.", .poster)
        case .nowPlaying:
            return make(id, "In theaters", "New Releases", "Films TMDB lists as in theaters now in your region.", .poster)
        case .onTheAir:
            return make(id, "New episodes", "New Episodes This Week", "Series with episodes airing in the coming week.", .landscape)
        case .hiddenGems:
            return make(id, "Hidden gems", "Hidden Gems", "Highly rated by TMDB members but seen by relatively few.", .poster)
        case .forYou:
            return make("for-you", "For you", "Recommended for You", "Picks from your favorite genres, ordered by how well each fits your taste.", .poster)
        case .series:
            return make(id, "Series", "Series for You", "Popular series in your favorite genres.", .landscape)
        case let .international(language):
            return make(id, "World cinema", "Popular in \(language)", "Popular \(language)-language titles, because you watch in \(language).", .poster)
        case .topRated:
            return make(id, "All-time", "Top Rated Movies", "TMDB members' highest-rated films, from every decade.", .poster)
        case .topRatedSeries:
            return make(id, "All-time", "Top Rated TV Shows", "TMDB members' highest-rated series.", .poster)
        case .upcoming:
            return make(id, "Coming soon", "Coming Soon", "Upcoming theatrical releases in your region.", .poster)
        }
    }

    private func keepsProviderOrder(_ source: Source) -> Bool {
        !source.isPersonal
    }

    /// The best-matching title with a backdrop, when the trending list didn't load.
    private func featuredPick(from sections: [DiscoverSection]) -> Recommendation? {
        let all = sections.flatMap(\.items)
        return all.first { $0.title.artwork.backdrop != nil } ?? all.first
    }

    // MARK: Resolution

    private func resolveTitles(_ references: [TitleReference]) async -> [Title] {
        await withTaskGroup(of: (Int, Title?).self) { group in
            for (index, reference) in references.enumerated() {
                group.addTask { (index, try? await catalog.findTitle(reference)) }
            }
            var found: [Int: Title] = [:]
            for await (index, title) in group { if let title { found[index] = title } }
            return found.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// The person the viewer picked from the catalog, or a catalog match for a name.
    private func resolvePerson(_ name: String?, in profile: TasteProfile) async -> PersonSummary? {
        guard let name else { return nil }
        if let picked = profile.favoritePerson(named: name) { return picked }
        return try? await catalog.findPerson(name)
    }

    /// "Coming Soon" holds new films: one first released over a year ago is a re-release, which only
    /// makes sense next to its date, on the release calendar.
    private func belongs(_ title: Title, in source: Source) -> Bool {
        guard source == .upcoming, let released = title.releaseDate else { return true }
        return released > now.addingTimeInterval(-365 * 86_400)
    }

    private func isFavorite(_ title: Title, _ profile: TasteProfile) -> Bool {
        profile.favoriteTitles.contains { reference in
            if let id = reference.mediaID { return id == title.id }
            return reference.kind == title.kind
                && reference.name.compare(title.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                && (reference.year == nil || title.year == nil || reference.year == title.year)
        }
    }

    private func rotate<Element>(_ values: [Element], by offset: Int) -> [Element] {
        guard !values.isEmpty else { return [] }
        let shift = offset % values.count
        return Array(values[shift...] + values[..<shift])
    }
}

extension DiscoverFilter {
    /// The kind of title the filter shows; `nil` for both.
    var kind: Title.Kind? {
        switch self {
        case .all: nil
        case .movies: .movie
        case .series: .series
        }
    }

    func includes(_ kind: Title.Kind) -> Bool {
        self.kind.map { $0 == kind } ?? true
    }
}
