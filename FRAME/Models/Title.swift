import Foundation

/// A film or series, as summarized by the catalog provider.
///
/// Every field other than `id` and `name` can be missing at the provider, so FRAME models them as
/// optional or empty and the UI omits what it doesn't know rather than guessing.
struct Title: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case movie
        case series
    }

    typealias ID = MediaID

    let id: ID
    var name: String
    /// Original-language title when it differs (e.g. "기생충" for Parasite).
    var originalName: String?
    /// Release date (films) or first air date (series), when known.
    var releaseDate: Date?
    /// Release year (films) or first-air year (series), when known.
    var year: Int?
    var runtimeMinutes: Int?
    var genres: [Genre]
    /// Directors for films; creators for series. Empty until details load.
    var directors: [String]
    /// Billing-order cast. Empty until details load.
    var cast: [String]
    var cinematographer: String?
    var composer: String?
    /// Provider synopsis; may be empty.
    var synopsis: String
    /// English display name of the original language, e.g. "Korean".
    var originalLanguage: String?
    /// ISO 639-1 code, e.g. "ko".
    var originalLanguageCode: String?
    /// Verified honors only. Never inferred.
    var accolades: [String]
    /// Audience score from the provider, with its vote count. Never FRAME's own opinion.
    var rating: CommunityRating?
    /// Provider popularity, used only to order merged results.
    var popularity: Double?
    var artwork: Artwork

    var kind: Kind { id.kind }

    init(
        id: ID,
        name: String,
        originalName: String? = nil,
        releaseDate: Date? = nil,
        year: Int? = nil,
        runtimeMinutes: Int? = nil,
        genres: [Genre] = [],
        directors: [String] = [],
        cast: [String] = [],
        cinematographer: String? = nil,
        composer: String? = nil,
        synopsis: String = "",
        originalLanguage: String? = nil,
        originalLanguageCode: String? = nil,
        accolades: [String] = [],
        rating: CommunityRating? = nil,
        popularity: Double? = nil,
        artwork: Artwork
    ) {
        self.id = id
        self.name = name
        self.originalName = originalName
        self.releaseDate = releaseDate
        self.year = year ?? releaseDate.map { Calendar.current.component(.year, from: $0) }
        self.runtimeMinutes = runtimeMinutes
        self.genres = genres
        self.directors = directors
        self.cast = cast
        self.cinematographer = cinematographer
        self.composer = composer
        self.synopsis = synopsis
        self.originalLanguage = originalLanguage
        self.originalLanguageCode = originalLanguageCode
        self.accolades = accolades
        self.rating = rating
        self.popularity = popularity
        self.artwork = artwork
    }
}

/// An audience score published by the catalog provider.
struct CommunityRating: Hashable, Codable, Sendable {
    /// 0–10.
    var average: Double
    var voteCount: Int
    var source: String

    /// Scores built on a handful of votes say little, so FRAME hides them.
    var isMeaningful: Bool { voteCount >= 25 && average > 0 }

    var averageText: String { average.formatted(.number.precision(.fractionLength(1))) }

    var voteCountText: String {
        voteCount.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }
}

extension Title {
    var isSeries: Bool { kind == .series }

    var yearText: String? { year.map(String.init) }

    /// "2h 46m", or `nil` when unknown.
    var runtimeText: String? {
        guard let runtimeMinutes, runtimeMinutes > 0 else { return nil }
        let hours = runtimeMinutes / 60
        let minutes = runtimeMinutes % 60
        switch (hours, minutes) {
        case (0, _): return "\(minutes)m"
        case (_, 0): return "\(hours)h"
        default: return "\(hours)h \(minutes)m"
        }
    }

    var primaryGenre: Genre? { genres.first }

    /// "2024 · Science Fiction · 2h 46m" / "Series · 2022 · Mystery". Unknown parts are omitted.
    var metaLine: String {
        var parts: [String] = []
        if isSeries { parts.append("Series") }
        if let yearText { parts.append(yearText) }
        if let primaryGenre { parts.append(primaryGenre.displayName) }
        if let runtimeText { parts.append(runtimeText) }
        return parts.isEmpty ? (isSeries ? "Series" : "Film") : parts.joined(separator: " · ")
    }

    var creditRole: String { isSeries ? "Created by" : "Directed by" }

    /// "Denis Villeneuve" / "Joel Coen & Ethan Coen".
    var directorLine: String { directors.formatted(.list(type: .and, width: .short)) }

    /// The original title, when it differs from the display title.
    var distinctOriginalName: String? {
        guard let originalName, originalName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame
        else { return nil }
        return originalName
    }

    /// Accessibility summary used by cards.
    var accessibilitySummary: String {
        var parts = [name]
        if let yearText { parts.append(isSeries ? "series, first aired \(yearText)" : yearText) }
        else if isSeries { parts.append("series") }
        if let primaryGenre { parts.append(primaryGenre.displayName) }
        if !directors.isEmpty { parts.append("\(creditRole.lowercased()) \(directorLine)") }
        return parts.joined(separator: ", ")
    }
}
