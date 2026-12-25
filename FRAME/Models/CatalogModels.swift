import Foundation

// Provider-neutral catalog models. Adapters (TMDB today) translate provider responses into these;
// features and views only ever see these types.

/// One page of a larger result set.
struct Page<Item: Sendable>: Sendable {
    var items: [Item]
    var page: Int
    var totalPages: Int
    var totalResults: Int

    var hasMore: Bool { page < totalPages }

    static var empty: Page { Page(items: [], page: 1, totalPages: 1, totalResults: 0) }
}

extension Page: Equatable where Item: Equatable {}

/// A person in the catalog: actor, director, writer, creator.
struct PersonSummary: Identifiable, Hashable, Codable, Sendable {
    let id: PersonID
    var name: String
    /// The provider's "known for" department, e.g. "Acting" or "Directing".
    var department: String?
    var profile: RemoteImage?
    /// A few titles the person is known for, for search results.
    var knownFor: [String]

    init(id: PersonID, name: String, department: String? = nil, profile: RemoteImage? = nil, knownFor: [String] = []) {
        self.id = id
        self.name = name
        self.department = department
        self.profile = profile
        self.knownFor = knownFor
    }

    /// "Director", "Actor", or the provider's department name.
    var roleLabel: String? {
        switch department {
        case "Acting": "Actor"
        case "Directing": "Director"
        case "Writing": "Writer"
        case "Production": "Producer"
        case "Camera": "Cinematographer"
        case "Sound": "Composer & sound"
        case let other?: other
        case nil: nil
        }
    }
}

struct CastCredit: Identifiable, Hashable, Sendable {
    var id: String { "\(person.id)|\(character ?? "")" }
    let person: PersonSummary
    let character: String?
    /// Series only: episodes the person appears in.
    let episodeCount: Int?
}

struct CrewCredit: Identifiable, Hashable, Sendable {
    var id: String { "\(person.id)|\(job)" }
    let person: PersonSummary
    let job: String
}

/// A trailer or teaser hosted on a video site.
struct Trailer: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// "Trailer" or "Teaser".
    let kind: String
    let url: URL
    let thumbnailURL: URL?
    let isOfficial: Bool
    /// The YouTube video id (11 characters).
    var youtubeKey = ""
    /// Spoken language, e.g. "en", when the provider lists it.
    var language: String?
    /// ISO 8601, when the provider lists it.
    var publishedAt: String?

    /// YouTube's official embed address for this trailer.
    var embedURL: URL? { YouTubeEmbed.url(for: youtubeKey) }
}

struct SeasonSummary: Identifiable, Hashable, Sendable {
    var id: Int { number }
    let seriesID: MediaID
    let number: Int
    let name: String
    let episodeCount: Int?
    let airDate: Date?
    let poster: RemoteImage?
    let overview: String

    var isSpecials: Bool { number == 0 }
}

struct Episode: Identifiable, Hashable, Sendable {
    var id: String { "s\(season)e\(number)" }
    let season: Int
    let number: Int
    let name: String?
    let overview: String
    let airDate: Date?
    let runtimeMinutes: Int?
    let still: RemoteImage?
    let rating: CommunityRating?

    var codeText: String { "S\(season) · E\(number)" }
}

struct SeasonDetails: Equatable, Sendable {
    let summary: SeasonSummary
    let episodes: [Episode]
}

/// Everything the provider knows about a title, beyond the summary shown in lists.
struct TitleDetails: Equatable, Sendable {
    /// The summary enriched with credits, runtime and genres.
    var title: Title
    var tagline: String?
    /// e.g. "Released", "Post Production", "Returning Series", "Ended".
    var status: String?
    /// US certification, e.g. "PG-13" or "TV-MA", when the provider lists one.
    var certification: String?
    var cast: [CastCredit]
    /// Key crew: directing, writing, camera, music.
    var crew: [CrewCredit]
    /// Series creators.
    var creators: [PersonSummary]
    var trailers: [Trailer]
    var seasons: [SeasonSummary]
    var numberOfEpisodes: Int?
    var lastAirDate: Date?
    var nextEpisode: Episode?
    var similar: [Title]
    var recommendations: [Title]
    var countries: [String]
    var spokenLanguages: [String]
    /// Films only: release dates the provider lists for the viewer's region, earliest first.
    var regionalReleases: [RegionalRelease] = []
    /// The IMDb id (e.g. "tt4154664"), used to find the same film in Wikidata.
    var imdbID: String? = nil
    /// The film's Wikidata item (e.g. "Q132689"), used to find its freely licensed trailers.
    var wikidataID: String? = nil

    /// The regional theatrical (or limited) release, when listed.
    var theatricalRelease: RegionalRelease? {
        regionalReleases.first { $0.kind == .theatrical } ?? regionalReleases.first { $0.kind == .limited }
    }
}

/// A dated release in one country.
struct RegionalRelease: Hashable, Sendable {
    enum Kind: Int, Hashable, Sendable {
        case premiere = 1, limited, theatrical, digital, physical, tv

        var label: String {
            switch self {
            case .premiere: "Premiere"
            case .limited: "Limited release"
            case .theatrical: "In theaters"
            case .digital: "Digital"
            case .physical: "Disc"
            case .tv: "TV"
            }
        }
    }

    let date: Date
    let kind: Kind
    let certification: String?
}

/// How a person is credited on a title.
struct PersonCredit: Identifiable, Hashable, Sendable {
    enum Department: String, Hashable, Sendable {
        case acting, directing, writing, creating, other
    }

    var id: String { "\(title.id)|\(department.rawValue)|\(role)" }
    let title: Title
    let department: Department
    /// Character name, or crew job.
    let role: String
}

struct PersonDetails: Equatable, Sendable {
    let summary: PersonSummary
    let biography: String
    let birthday: Date?
    let deathday: Date?
    let placeOfBirth: String?
    let credits: [PersonCredit]

    func credits(in department: PersonCredit.Department) -> [PersonCredit] {
        credits.filter { $0.department == department }
    }

    /// Most-voted titles first, deduplicated — what the person is best known for.
    var knownFor: [Title] {
        var seen = Set<MediaID>()
        return credits
            .map(\.title)
            .sorted { ($0.rating?.voteCount ?? 0) > ($1.rating?.voteCount ?? 0) }
            .filter { seen.insert($0.id).inserted }
    }
}

// MARK: - Search

enum SearchScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all, movies, series, people

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .movies: "Movies"
        case .series: "TV Shows"
        case .people: "People"
        }
    }
}

/// What the viewer typed, interpreted.
struct SearchQuery: Hashable, Sendable {
    var text: String
    var scope: SearchScope
    /// A release year typed after the title, e.g. "dune 1984".
    var year: Int?

    /// Splits a trailing release year off the query when there is other text to search for.
    /// "dune 1984" → "dune" + 1984; "1917" stays a title; "Blade Runner 2049" stays whole (future year).
    static func parse(_ raw: String, scope: SearchScope, currentYear: Int) -> SearchQuery {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard scope != .people else { return SearchQuery(text: trimmed, scope: scope, year: nil) }
        var words = trimmed.split(separator: " ", omittingEmptySubsequences: true)
        guard words.count >= 2, let last = words.last, last.count == 4, let year = Int(last),
              (1880...(currentYear + 2)).contains(year)
        else {
            return SearchQuery(text: trimmed, scope: scope, year: nil)
        }
        words.removeLast()
        return SearchQuery(text: words.joined(separator: " "), scope: scope, year: year)
    }
}

enum SearchHit: Identifiable, Hashable, Sendable {
    case title(Title)
    case person(PersonSummary)

    var id: String {
        switch self {
        case let .title(title): "t|\(title.id)"
        case let .person(person): "p|\(person.id)"
        }
    }
}

// MARK: - Lists

/// A browsable, pageable list of titles.
enum CatalogQuery: Hashable, Codable, Sendable {
    /// Trending this week.
    case trending(Title.Kind?)
    /// Trending today.
    case trendingToday(Title.Kind?)
    /// Series with new episodes airing in the coming week.
    case onTheAir
    case popular(Title.Kind)
    case topRated(Title.Kind)
    /// Films in theaters now, in the viewer's region.
    case nowPlaying
    /// Films opening soon, in the viewer's region.
    case upcoming
    /// Series whose first episode airs soon.
    case seriesPremieres
    /// Titles in any of the genres.
    case genres([Genre], Title.Kind)
    /// Well rated by the provider's audience but seen by relatively few.
    case hiddenGems([Genre])
    case language(code: String, kind: Title.Kind)
    case recommendations(MediaID)
    case similar(MediaID)
    case directedBy(PersonID)
    case starring(PersonID)
}
