import Foundation

// Decodable mirrors of the TMDB v3 responses FRAME uses. Decoded with `.convertFromSnakeCase`,
// so `poster_path` → `posterPath` and `iso_3166_1` → `iso31661`. Every field the API may omit
// is optional; mapping into FRAME models happens in `TMDBMapper`.

struct TMDBPage<Item: Decodable & Sendable>: Decodable, Sendable {
    let page: Int
    let results: [Item]
    let totalPages: Int
    let totalResults: Int
}

/// A movie, series or person as it appears in lists, search results and credits.
struct TMDBListItem: Decodable, Sendable {
    let id: Int
    let mediaType: String?
    let title: String?
    let originalTitle: String?
    let name: String?
    let originalName: String?
    let releaseDate: String?
    let firstAirDate: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let profilePath: String?
    let genreIds: [Int]?
    let originalLanguage: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let knownForDepartment: String?
    let knownFor: [TMDBListItem]?
    /// Person credits: the character played.
    let character: String?
    /// Person credits: the crew job.
    let job: String?
    let department: String?
    let episodeCount: Int?
}

struct TMDBGenre: Decodable, Sendable {
    let id: Int
    let name: String
}

struct TMDBCountry: Decodable, Sendable {
    let iso31661: String?
    let name: String
}

struct TMDBSpokenLanguage: Decodable, Sendable {
    let englishName: String?
    let name: String?
}

struct TMDBCredits: Decodable, Sendable {
    let cast: [TMDBCastMember]
    let crew: [TMDBCrewMember]
}

struct TMDBCastMember: Decodable, Sendable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?
    let order: Int?
    let knownForDepartment: String?
}

struct TMDBCrewMember: Decodable, Sendable {
    let id: Int
    let name: String
    let job: String
    let department: String?
    let profilePath: String?
    let knownForDepartment: String?
}

struct TMDBVideos: Decodable, Sendable {
    let results: [TMDBVideo]
}

struct TMDBVideo: Decodable, Sendable {
    let id: String
    let key: String
    let site: String
    let type: String
    let name: String
    let official: Bool?
    let publishedAt: String?
    /// Spoken language, e.g. "en".
    var iso6391: String? = nil
}

struct TMDBReleaseDates: Decodable, Sendable {
    let results: [TMDBCountryReleases]
}

struct TMDBCountryReleases: Decodable, Sendable {
    let iso31661: String
    let releaseDates: [TMDBReleaseDate]
}

struct TMDBReleaseDate: Decodable, Sendable {
    let certification: String?
    let releaseDate: String?
    /// 1 premiere, 2 limited theatrical, 3 theatrical, 4 digital, 5 physical, 6 TV.
    let type: Int?
}

struct TMDBMovieDetails: Decodable, Sendable {
    let id: Int
    let imdbId: String?
    let title: String
    let originalTitle: String?
    let overview: String?
    let tagline: String?
    let releaseDate: String?
    let runtime: Int?
    let status: String?
    let genres: [TMDBGenre]?
    let originalLanguage: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let productionCountries: [TMDBCountry]?
    let spokenLanguages: [TMDBSpokenLanguage]?
    let credits: TMDBCredits?
    let videos: TMDBVideos?
    let similar: TMDBPage<TMDBListItem>?
    let recommendations: TMDBPage<TMDBListItem>?
    let releaseDates: TMDBReleaseDates?
    var externalIds: TMDBExternalIDs? = nil
}

/// Other databases' ids for a title (only the ones FRAME uses).
struct TMDBExternalIDs: Decodable, Sendable {
    let wikidataId: String?
}

struct TMDBCreator: Decodable, Sendable {
    let id: Int
    let name: String
    let profilePath: String?
}

struct TMDBSeasonSummary: Decodable, Sendable {
    let seasonNumber: Int
    let name: String?
    let episodeCount: Int?
    let airDate: String?
    let posterPath: String?
    let overview: String?
}

struct TMDBEpisode: Decodable, Sendable {
    let episodeNumber: Int
    let seasonNumber: Int
    let name: String?
    let overview: String?
    let airDate: String?
    let runtime: Int?
    let stillPath: String?
    let voteAverage: Double?
    let voteCount: Int?
}

struct TMDBAggregateCredits: Decodable, Sendable {
    let cast: [Cast]
    let crew: [Crew]

    struct Cast: Decodable, Sendable {
        let id: Int
        let name: String
        let profilePath: String?
        let knownForDepartment: String?
        let roles: [Role]?
        let totalEpisodeCount: Int?
        let order: Int?
    }

    struct Role: Decodable, Sendable {
        let character: String?
        let episodeCount: Int?
    }

    struct Crew: Decodable, Sendable {
        let id: Int
        let name: String
        let profilePath: String?
        let knownForDepartment: String?
        let department: String?
        let jobs: [Job]?
        let totalEpisodeCount: Int?
    }

    struct Job: Decodable, Sendable {
        let job: String
        let episodeCount: Int?
    }
}

struct TMDBContentRatings: Decodable, Sendable {
    let results: [TMDBContentRating]
}

struct TMDBContentRating: Decodable, Sendable {
    let iso31661: String
    let rating: String
}

struct TMDBTVDetails: Decodable, Sendable {
    let id: Int
    let name: String
    let originalName: String?
    let overview: String?
    let tagline: String?
    let firstAirDate: String?
    let lastAirDate: String?
    let status: String?
    let episodeRunTime: [Int]?
    let genres: [TMDBGenre]?
    let originalLanguage: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let createdBy: [TMDBCreator]?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let seasons: [TMDBSeasonSummary]?
    let nextEpisodeToAir: TMDBEpisode?
    let productionCountries: [TMDBCountry]?
    let spokenLanguages: [TMDBSpokenLanguage]?
    let aggregateCredits: TMDBAggregateCredits?
    let videos: TMDBVideos?
    let similar: TMDBPage<TMDBListItem>?
    let recommendations: TMDBPage<TMDBListItem>?
    let contentRatings: TMDBContentRatings?
}

struct TMDBSeasonDetails: Decodable, Sendable {
    let seasonNumber: Int
    let name: String?
    let overview: String?
    let airDate: String?
    let posterPath: String?
    let episodes: [TMDBEpisode]?
}

struct TMDBPersonCredits: Decodable, Sendable {
    let cast: [TMDBListItem]
    let crew: [TMDBListItem]
}

struct TMDBPersonDetails: Decodable, Sendable {
    let id: Int
    let name: String
    let biography: String?
    let birthday: String?
    let deathday: String?
    let placeOfBirth: String?
    let knownForDepartment: String?
    let profilePath: String?
    let combinedCredits: TMDBPersonCredits?
}

extension JSONDecoder {
    static let tmdb: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()
}
