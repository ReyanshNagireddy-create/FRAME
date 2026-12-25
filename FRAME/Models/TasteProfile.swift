import Foundation

/// Qualities a viewer can value in a film. Part of the taste profile.
enum FilmQuality: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case cinematography
    case directing
    case performances
    case screenwriting
    case complexStory
    case score
    case visualEffects
    case atmosphere

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cinematography: "Cinematography"
        case .directing: "Directing"
        case .performances: "Performances"
        case .screenwriting: "Screenwriting"
        case .complexStory: "Complex stories"
        case .score: "Score & soundtrack"
        case .visualEffects: "Visual effects"
        case .atmosphere: "Atmosphere"
        }
    }
}

struct QualityPreference: Hashable, Codable, Sendable, Identifiable {
    var id: FilmQuality { quality }
    var quality: FilmQuality
    /// 0–1.
    var strength: Double
}

/// A title the viewer named as a favorite. Names and years are stored so a profile can be written
/// before (or without) knowing a provider's ids; `mediaID` is filled in once resolved.
struct TitleReference: Identifiable, Hashable, Codable, Sendable {
    var name: String
    var year: Int?
    var kind: Title.Kind
    var mediaID: MediaID?

    var id: String { mediaID?.description ?? "\(kind.rawValue)|\(name)|\(year.map(String.init) ?? "")" }
}

/// What FRAME knows about a viewer's taste.
struct TasteProfile: Equatable, Codable, Sendable {
    var displayName: String?
    var favoriteGenres: [Genre]
    var favoriteDirectors: [String]
    var favoriteActors: [String]
    var favoriteTitles: [TitleReference]
    var qualities: [QualityPreference]
    /// English language names, e.g. "Korean".
    var languages: [String]
    /// `true` only for the preview fixture below; a real viewer's profile is never a sample.
    var isSample: Bool
    /// Favorite actors and directors with their catalog ids (the name lists above mirror them).
    var favoritePeople: [FavoritePerson] = []
    var discovery: DiscoveryPreference = .balanced

    /// A profile with no preferences yet: what a signed-out viewer and a new profile start from.
    static let empty = TasteProfile(
        displayName: nil,
        favoriteGenres: [],
        favoriteDirectors: [],
        favoriteActors: [],
        favoriteTitles: [],
        qualities: [],
        languages: [],
        isSample: false
    )

    /// Whether the viewer has told FRAME anything about their taste.
    var hasPreferences: Bool {
        !favoriteGenres.isEmpty || !favoritePeople.isEmpty || !favoriteDirectors.isEmpty
            || !favoriteActors.isEmpty || !favoriteTitles.isEmpty || !languages.isEmpty
    }

    /// Replaces the favorite people, keeping the name lists the recommendation engine reads in step.
    mutating func setFavoritePeople(_ people: [FavoritePerson]) {
        favoritePeople = people
        favoriteDirectors = people.filter { $0.role == .director }.map(\.person.name)
        favoriteActors = people.filter { $0.role == .actor }.map(\.person.name)
    }

    /// A favorite person's catalog entry by name, when the viewer picked them from the catalog.
    func favoritePerson(named name: String) -> PersonSummary? {
        favoritePeople.first { $0.person.name == name }?.person
    }
}
