import Foundation

/// What FRAME knows about one title, split into verified catalog facts and labeled estimates.
struct MovieTraits: Identifiable, Equatable, Codable, Sendable {
    let id: MediaID
    var name: String

    // Verified metadata (TMDB). Empty or nil when the catalog doesn't list it.
    var genres: [Genre]
    var directors: [String]
    /// Top-billed cast, at most five.
    var cast: [String]
    var writers: [String]
    var composer: String?
    var cinematographer: String?
    var runtimeMinutes: Int?
    var year: Int?
    /// ISO 639-1, e.g. "ko".
    var languageCode: String?
    var certification: String?
    /// TMDB keywords, when FRAME could load them.
    var keywords: [String]

    // Estimates. A dimension or theme that isn't listed is unknown.
    var dimensions: [ExperienceDimension: Estimate]
    var themes: [StoryTheme: Estimate]

    var createdAt: Date
    var algorithm: String

    /// Whether the details (credits beyond the summary) were available when this was built.
    var hasDetails: Bool
}
