import Foundation

/// A title the viewer saved (watchlist or favorites), with a local copy of its summary.
///
/// The copy lets lists render instantly and offline. It is refreshed from the catalog whenever the
/// title's details load and on a schedule (`isStale`), so it never outlives the provider's caching
/// terms. Only the provider id and media type are synced to FRAME's backend.
struct SavedTitle: Identifiable, Equatable, Codable, Sendable {
    var id: Title.ID { title.id }
    var title: Title
    let addedAt: Date
    /// When `title` was last copied from the catalog.
    var refreshedAt: Date

    init(title: Title, addedAt: Date, refreshedAt: Date? = nil) {
        self.title = title
        self.addedAt = addedAt
        self.refreshedAt = refreshedAt ?? addedAt
    }

    /// Summaries older than this are re-fetched.
    static let refreshInterval: TimeInterval = 30 * 24 * 60 * 60

    func isStale(now: Date) -> Bool {
        title.id.provider != .sample && now.timeIntervalSince(refreshedAt) > Self.refreshInterval
    }
}

/// Kept for readability at call sites that deal only with the watchlist.
typealias WatchlistItem = SavedTitle

/// A person the viewer follows.
struct FollowedPerson: Identifiable, Equatable, Codable, Sendable {
    var id: PersonID { person.id }
    var person: PersonSummary
    let followedAt: Date

    /// How FRAME files the person, from their best-known department.
    var role: FollowedRole {
        switch person.department {
        case "Directing": .director
        case "Acting": .actor
        case "Writing": .writer
        case "Creator": .creator
        default: .other
        }
    }
}

enum FollowedRole: String, Codable, Sendable {
    case director, actor, creator, writer, other
}

/// The viewer's own score for a title, 1–10.
struct PersonalRating: Identifiable, Equatable, Codable, Sendable {
    var id: Title.ID { title.id }
    var title: Title
    var value: Int
    var ratedAt: Date

    static let range = 1...10
}

/// A record that the viewer watched a title (or an episode of it).
struct ViewingEvent: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    let title: Title
    let watchedAt: Date
    var season: Int?
    var episode: Int?
}
