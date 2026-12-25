#if DEBUG
// Fixtures for SwiftUI previews and tests. Release builds don't contain them.
import Foundation

/// An offline `CatalogClient` over `PlaceholderCatalog`, for SwiftUI previews and tests.
extension CatalogClient {
    static let sample = CatalogClient(
        search: { query, _ in
            let hits = SampleSearch.hits(for: query, in: PlaceholderCatalog.all)
            return Page(items: hits, page: 1, totalPages: 1, totalResults: hits.count)
        },
        list: { query, _ in
            let items = SampleCatalogLists.titles(for: query)
            return Page(items: items, page: 1, totalPages: 1, totalResults: items.count)
        },
        details: { id in
            guard let title = PlaceholderCatalog.title(id: id) else { throw BackendError.notFound }
            return SampleCatalogLists.details(for: title)
        },
        season: { _, _ in throw BackendError.notFound },
        person: { id in
            guard id.provider == .sample else { throw BackendError.notFound }
            return SampleCatalogLists.person(named: id.value)
        },
        findTitle: { reference in
            PlaceholderCatalog.all.first {
                $0.name.compare(reference.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                    && (reference.year == nil || $0.year == reference.year)
            }
        },
        findPerson: { name in
            let credited = PlaceholderCatalog.all.contains { $0.directors.contains(name) || $0.cast.contains(name) }
            return credited ? SampleCatalogLists.summary(for: name) : nil
        }
    )
}

enum SampleCatalogLists {
    static func titles(for query: CatalogQuery) -> [Title] {
        let all = PlaceholderCatalog.all
        switch query {
        case let .genres(genres, kind):
            return all.filter { $0.kind == kind && !Set($0.genres).isDisjoint(with: genres) }
        case let .trending(kind?), let .trendingToday(kind?), let .popular(kind), let .topRated(kind), let .language(_, kind):
            return all.filter { $0.kind == kind }
        case .seriesPremieres:
            return []
        case .onTheAir:
            return all.filter(\.isSeries)
        case let .directedBy(person):
            return all.filter { $0.directors.contains(person.value) }
        case let .starring(person):
            return all.filter { $0.cast.contains(person.value) }
        case let .recommendations(id), let .similar(id):
            guard let source = PlaceholderCatalog.title(id: id) else { return [] }
            return related(to: source)
        case .trending(nil), .trendingToday(nil), .nowPlaying, .upcoming, .hiddenGems:
            return all.filter { $0.kind == .movie }
        }
    }

    static func related(to title: Title) -> [Title] {
        PlaceholderCatalog.all
            .filter { $0.id != title.id && $0.kind == title.kind && !Set($0.genres).isDisjoint(with: title.genres) }
            .prefix(10)
            .map { $0 }
    }

    static func summary(for name: String, department: String? = nil) -> PersonSummary {
        PersonSummary(id: PersonID(provider: .sample, value: name), name: name, department: department)
    }

    static func details(for title: Title) -> TitleDetails {
        let cast = title.cast.map { CastCredit(person: summary(for: $0, department: "Acting"), character: nil, episodeCount: nil) }
        var crew = title.directors.map { CrewCredit(person: summary(for: $0, department: "Directing"), job: "Director") }
        if let cinematographer = title.cinematographer {
            crew.append(CrewCredit(person: summary(for: cinematographer, department: "Camera"), job: "Director of Photography"))
        }
        if let composer = title.composer {
            crew.append(CrewCredit(person: summary(for: composer, department: "Sound"), job: "Original Music Composer"))
        }
        return TitleDetails(
            title: title,
            tagline: nil,
            status: nil,
            certification: nil,
            cast: cast,
            crew: title.isSeries ? [] : crew,
            creators: title.isSeries ? title.directors.map { summary(for: $0, department: "Creator") } : [],
            trailers: [],
            seasons: [],
            numberOfEpisodes: nil,
            lastAirDate: nil,
            nextEpisode: nil,
            similar: related(to: title),
            recommendations: [],
            countries: [],
            spokenLanguages: title.originalLanguage.map { [$0] } ?? []
        )
    }

    static func person(named name: String) -> PersonDetails {
        var credits: [PersonCredit] = []
        for title in PlaceholderCatalog.all {
            if title.directors.contains(name) {
                credits.append(PersonCredit(title: title, department: title.isSeries ? .creating : .directing, role: title.isSeries ? "Creator" : "Director"))
            }
            if title.cast.contains(name) {
                credits.append(PersonCredit(title: title, department: .acting, role: "Cast"))
            }
        }
        let department = credits.first.map { $0.department == .acting ? "Acting" : "Directing" }
        return PersonDetails(
            summary: summary(for: name, department: department),
            biography: "",
            birthday: nil,
            deathday: nil,
            placeOfBirth: nil,
            credits: credits.sorted { ($0.title.year ?? 0) > ($1.title.year ?? 0) }
        )
    }
}

/// Local, ranked matching over the sample titles.
enum SampleSearch {
    static func hits(for query: SearchQuery, in catalog: [Title]) -> [SearchHit] {
        let text = normalize(query.text)
        guard !text.isEmpty else { return [] }

        if query.scope == .people {
            let names = Set(catalog.flatMap { $0.directors + $0.cast }).filter { normalize($0).contains(text) }
            return names.sorted().map { .person(SampleCatalogLists.summary(for: $0)) }
        }

        let ranked: [(rank: Int, title: Title)] = catalog.compactMap { title in
            switch query.scope {
            case .movies where title.isSeries, .series where !title.isSeries: return nil
            default: break
            }
            if let year = query.year, title.year != year { return nil }
            let name = normalize(title.name)
            if name.hasPrefix(text) { return (0, title) }
            if name.contains(text) { return (1, title) }
            if title.directors.contains(where: { normalize($0).contains(text) }) { return (2, title) }
            if title.cast.contains(where: { normalize($0).contains(text) }) { return (3, title) }
            return nil
        }
        return ranked
            .sorted { lhs, rhs in
                lhs.rank != rhs.rank ? lhs.rank < rhs.rank : (lhs.title.year ?? 0) > (rhs.title.year ?? 0)
            }
            .map { .title($0.title) }
    }

    /// Case- and diacritic-insensitive, so "shogun" finds "Shōgun" and "celine" finds "Céline".
    static func normalize(_ string: String) -> String {
        string
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
#endif
