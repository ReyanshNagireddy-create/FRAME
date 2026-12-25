import Foundation

/// Where catalog data comes from. Stored with every id so saved records stay attached to the
/// right entry if FRAME adds or switches metadata providers.
enum CatalogProvider: String, Codable, Hashable, Sendable {
    case tmdb
    /// FRAME's built-in sample titles, used for previews and tests only — never presented as live data.
    case sample
}

/// A title's identity: provider + media type + the provider's own id.
struct MediaID: Hashable, Codable, Sendable, CustomStringConvertible {
    var provider: CatalogProvider
    var kind: Title.Kind
    var value: String

    init(provider: CatalogProvider, kind: Title.Kind, value: String) {
        self.provider = provider
        self.kind = kind
        self.value = value
    }

    static func tmdb(_ kind: Title.Kind, _ id: Int) -> MediaID {
        MediaID(provider: .tmdb, kind: kind, value: String(id))
    }

    /// "tmdb:movie:693134"
    var description: String { "\(provider.rawValue):\(kind.rawValue):\(value)" }
}

/// A person's identity at a provider.
struct PersonID: Hashable, Codable, Sendable, CustomStringConvertible {
    var provider: CatalogProvider
    var value: String

    static func tmdb(_ id: Int) -> PersonID {
        PersonID(provider: .tmdb, value: String(id))
    }

    var description: String { "\(provider.rawValue):person:\(value)" }
}
