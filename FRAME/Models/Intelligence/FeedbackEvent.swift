import Foundation

/// Whose intelligence data this is. Each profile on the iPhone has its own folder, so test
/// profiles never mix.
struct IntelligenceProfile: Hashable, Codable, Sendable {
    let id: String

    static let guest = IntelligenceProfile(id: "guest")

    init(id: String) {
        self.id = id
    }

    init(account: Account?) {
        self.id = account?.id ?? Self.guest.id
    }
}

/// Something the viewer told FRAME that the library doesn't already record. Favorites, ratings,
/// watched titles and the watchlist live in their own stores and are read from there.
struct FeedbackEvent: Identifiable, Equatable, Codable, Sendable {
    enum Kind: Equatable, Codable, Sendable {
        case moreLikeThis
        case lessLikeThis
        /// A temporary "not right now", which fades within days.
        case notTonight
        /// Passed over without comment. Barely counts: a skip isn't a dislike.
        case skipped
        /// "You understood my taste" for a recommendation's stated reason.
        case understoodTaste
        /// The recommendation's reason (a feature key) was wrong for this viewer.
        case wrongReason(feature: String)
        /// Never show titles with this feature (e.g. "genre:horror").
        case exclude(feature: String)
        /// Lifts an earlier exclusion.
        case include(feature: String)
        /// The viewer's own value for one of a title's experience dimensions, 0–1.
        case correctTrait(ExperienceDimension, Double)
    }

    let id: UUID
    /// The title the feedback is about, when it is about one.
    let titleID: MediaID?
    let kind: Kind
    let createdAt: Date

    init(id: UUID, titleID: MediaID?, kind: Kind, createdAt: Date) {
        self.id = id
        self.titleID = titleID
        self.kind = kind
        self.createdAt = createdAt
    }
}

/// The viewer's FRAME Intelligence choices, per profile.
struct IntelligenceSettings: Equatable, Codable, Sendable {
    /// Aftertaste's 7-day follow-up reminders.
    var aftertasteReminders = true
}
