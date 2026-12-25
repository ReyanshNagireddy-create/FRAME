import ComposableArchitecture
import Foundation
import QuartzCore

extension SharedReaderKey where Self == FileStorageKey<FrillionArchive>.Default {
    /// A profile's reels, one file each, so switching accounts never mixes scores.
    static func frillionArchive(_ profileID: String) -> Self {
        let safe = String(profileID.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
        return Self[.fileStorage(.applicationSupportDirectory.appending(components: "Frillion", "\(safe).json")), default: FrillionArchive()]
    }
}

/// The playable films.
struct CluePackClient: Sendable {
    var library: @Sendable () -> CluePackLibrary
}

extension CluePackClient: DependencyKey {
    static let liveValue = CluePackClient { .bundled }
    static let testValue = CluePackClient { CluePackLibrary(version: 0, packs: []) }
}

/// Seconds that only move forward, whatever happens to the device's clock.
struct MonotonicTime: Sendable {
    var now: @Sendable () -> Double
}

extension MonotonicTime: DependencyKey {
    static let liveValue = MonotonicTime { CACurrentMediaTime() }
    static let testValue = MonotonicTime { 0 }
}

extension DependencyValues {
    var cluePacks: CluePackClient {
        get { self[CluePackClient.self] }
        set { self[CluePackClient.self] = newValue }
    }

    var monotonicTime: MonotonicTime {
        get { self[MonotonicTime.self] }
        set { self[MonotonicTime.self] = newValue }
    }
}

extension ReelTaste {
    /// Deliberate choices only: favourites and high ratings most, then saves. Nothing FRILLION
    /// learns about what someone can guess ever feeds back into their taste.
    init(favorites: IdentifiedArrayOf<SavedTitle>, watchlist: IdentifiedArrayOf<SavedTitle>, ratings: IdentifiedArrayOf<PersonalRating>, profile: TasteProfile) {
        self.init()
        func tmdb(_ id: MediaID?) -> Int? { id.flatMap { $0.provider == .tmdb && $0.kind == .movie ? Int($0.value) : nil } }
        for t in watchlist { if let id = tmdb(t.id) { liked[id, default: 0] += 1 } }
        for t in favorites { if let id = tmdb(t.id) { liked[id, default: 0] += 3 } }
        for t in profile.favoriteTitles { if let id = tmdb(t.mediaID) { liked[id, default: 0] += 3 } }
        for r in ratings {
            guard let id = tmdb(r.id) else { continue }
            if r.value >= 8 { liked[id, default: 0] += 2.5 }
            if r.value <= 3 { excluded.insert(id); liked[id] = nil }
        }
        directors = Set(profile.favoriteDirectors)
        actors = Set(profile.favoriteActors)
        genres = Set(profile.favoriteGenres.map(\.rawValue))
        let english = Locale(identifier: "en_US")
        languages = Set(Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { code in
            code.count == 2 && english.localizedString(forLanguageCode: code).map(profile.languages.contains) == true
        })
    }
}
