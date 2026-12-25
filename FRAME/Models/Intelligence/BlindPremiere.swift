import Foundation

/// How interested the viewer is in a title.
enum BlindInterest: String, Codable, Hashable, Sendable, CaseIterable {
    case notForMe
    case curious
    case wouldWatch

    var title: String {
        switch self {
        case .notForMe: "Not for me"
        case .curious: "Curious"
        case .wouldWatch: "I'd watch it"
        }
    }

    var rank: Int {
        switch self {
        case .notForMe: 0
        case .curious: 1
        case .wouldWatch: 2
        }
    }
}

/// One Blind Premiere answer: interest before the reveal and after it.
struct BlindPremiereResponse: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    var title: TitleSnapshot
    var before: BlindInterest
    var after: BlindInterest
    var createdAt: Date

    var changedMind: Bool { before != after }
}

/// What the viewer sees before the reveal: the story without the title, runtime, content rating and
/// the broad experience. Title, poster, cast, director, ratings and popularity stay hidden.
struct BlindCard: Identifiable, Equatable, Sendable {
    var id: MediaID { title.id }
    /// Hidden until the reveal.
    var title: Title
    var details: TitleDetails?
    var story: String
    var runtimeText: String?
    /// e.g. "Rated PG-13 (US)" or a note that none is listed. Never hidden.
    var contentRating: String
    var hasContentRating: Bool
    /// Broad experience, e.g. "Suspense", from FRAME's genre estimates (labeled as such).
    var experience: [String]
    /// Story themes found in the synopsis.
    var themes: [String]
}

/// Patterns across the viewer's Blind Premiere answers. Counts only: no conclusions about the
/// viewer beyond what they answered.
struct BlindInsights: Equatable, Sendable {
    struct GenreCount: Equatable, Sendable, Identifiable {
        var id: Genre { genre }
        var genre: Genre
        var count: Int
    }

    var total: Int
    var changedMind: Int
    /// More interested once they saw what it was.
    var warmedUp: Int
    /// Less interested once they saw what it was.
    var cooledOff: Int
    /// Genres of titles the viewer would watch blind that aren't among their favorite genres.
    var unexpectedGenres: [GenreCount]
    /// Favorite genres that none of the blind picks the viewer wanted belonged to.
    var favoriteGenresNotChosen: [Genre]
}
