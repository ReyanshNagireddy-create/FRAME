import Foundation

/// Where FRAME keeps accounts.
enum AccountProvider: String, Codable, Sendable {
    /// Profiles kept on this device, with no email or password. FRAME 1.0 uses these.
    case local
    /// Email and password accounts in FRAME's Supabase backend. Off in FRAME 1.0.
    case supabase

    /// The build's provider: `FRAMEAccountProvider` in Info.plist, `local` when it isn't set.
    static var current: AccountProvider {
        let value = Bundle.main.object(forInfoDictionaryKey: "FRAMEAccountProvider") as? String
        return value.flatMap(AccountProvider.init(rawValue:)) ?? .local
    }
}

/// The signed-in viewer.
struct Account: Identifiable, Equatable, Codable, Sendable {
    var id: String
    var provider: AccountProvider
    /// Supabase accounts only.
    var email: String?
    var profile: UserProfile
    var onboardingCompleted: Bool
    var createdAt: Date
}

/// What the viewer shows of themselves.
struct UserProfile: Equatable, Codable, Sendable {
    var displayName: String
    var username: String
    /// Bumped whenever the picture changes, so cached copies refresh; `nil` with no picture.
    var avatarVersion: Int?

    /// Up to two initials, for a profile with no picture.
    var initials: String {
        let letters = displayName.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? String(username.prefix(1)).uppercased() : String(letters).uppercased()
    }
}

/// An actor or director the viewer named as a favorite.
struct FavoritePerson: Identifiable, Hashable, Codable, Sendable {
    enum Role: String, Codable, Sendable, CaseIterable {
        case actor
        case director
    }

    var person: PersonSummary
    var role: Role

    var id: String { "\(role.rawValue)|\(person.id)" }
}

/// How adventurous recommendations should be.
enum DiscoveryPreference: String, CaseIterable, Codable, Sendable, Identifiable {
    case familiar
    case balanced
    case adventurous

    var id: String { rawValue }

    var title: String {
        switch self {
        case .familiar: "Crowd favorites"
        case .balanced: "Balanced"
        case .adventurous: "Hidden gems"
        }
    }

    var detail: String {
        switch self {
        case .familiar: "Mostly popular, well-known movies and shows."
        case .balanced: "Popular picks mixed with a few discoveries."
        case .adventurous: "More lesser-known titles and international picks."
        }
    }

    var symbol: String {
        switch self {
        case .familiar: "star"
        case .balanced: "circle.lefthalf.filled"
        case .adventurous: "sparkle.magnifyingglass"
        }
    }
}

/// Languages offered when choosing recommendation preferences, by their English names (the form
/// the catalog reports original languages in).
enum PreferenceLanguages {
    static let all = [
        "English", "Spanish", "French", "Korean", "Japanese", "Hindi", "Mandarin Chinese",
        "Cantonese", "Italian", "German", "Portuguese", "Turkish", "Swedish", "Danish", "Arabic",
    ]
}

/// Genres offered during onboarding: the ones that mean something for both films and series.
enum PreferenceGenres {
    static let all: [Genre] = [
        .action, .adventure, .animation, .comedy, .crime, .documentary, .drama, .family,
        .fantasy, .history, .horror, .music, .mystery, .romance, .scienceFiction, .thriller,
        .war, .western,
    ]
}

/// The viewer's whole library at one moment, for keeping a profile's data while it's signed out.
struct LibrarySnapshot: Equatable, Codable, Sendable {
    var watchlist: [SavedTitle]
    var favorites: [SavedTitle]
    var ratings: [PersonalRating]
    var viewingHistory: [ViewingEvent]
    var followedPeople: [FollowedPerson]
    var tasteProfile: TasteProfile

    static let empty = LibrarySnapshot(
        watchlist: [], favorites: [], ratings: [], viewingHistory: [], followedPeople: [], tasteProfile: .empty
    )
}

// MARK: - Validation

/// Rules for what a viewer types into profile and sign-in forms. Each returns a short message to
/// show under the field, or `nil` when the value is fine.
enum AccountValidation {
    static let displayNameLimit = 40

    static func displayNameError(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Enter your name." }
        if trimmed.count > displayNameLimit { return "Keep it under \(displayNameLimit) characters." }
        return nil
    }

    /// Usernames are stored lowercase, without a leading "@".
    static func normalizedUsername(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("@") { value.removeFirst() }
        return value
    }

    static func usernameError(_ raw: String) -> String? {
        let username = normalizedUsername(raw)
        if username.isEmpty { return "Choose a username." }
        if username.count < 3 { return "Use at least 3 characters." }
        if username.count > 20 { return "Use 20 characters or fewer." }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_")
        if username.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Use only letters, numbers and underscores."
        }
        return nil
    }

    static func emailError(_ raw: String) -> String? {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if email.isEmpty { return "Enter your email address." }
        let pattern = #"^[^@\s]+@[^@\s]+\.[^@\s]{2,}$"#
        if email.range(of: pattern, options: .regularExpression) == nil { return "Enter a valid email address." }
        return nil
    }

    static let minimumPasswordLength = 8

    static func passwordError(_ password: String) -> String? {
        if password.isEmpty { return "Enter a password." }
        if password.count < minimumPasswordLength { return "Use at least \(minimumPasswordLength) characters." }
        if !password.contains(where: \.isLetter) || !password.contains(where: \.isNumber) {
            return "Use at least one letter and one number."
        }
        return nil
    }
}
