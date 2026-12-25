#if DEBUG
// Fixtures for SwiftUI previews and tests. Release builds don't contain them.
import Foundation

extension TasteProfile {
    /// A made-up viewer. The app never assigns it: profiles start empty and hold only what the viewer
    /// chose.
    static let sample = TasteProfile(
        displayName: nil,
        favoriteGenres: [.action, .scienceFiction, .adventure, .comedy, .animation],
        favoriteDirectors: ["Christopher Nolan", "Greta Gerwig", "Denis Villeneuve", "Pete Docter"],
        favoriteActors: ["Tom Holland", "Zendaya", "Ryan Gosling", "Keanu Reeves"],
        favoriteTitles: [
            TitleReference(name: "Spider-Man: No Way Home", year: 2021, kind: .movie),
            TitleReference(name: "Interstellar", year: 2014, kind: .movie),
            TitleReference(name: "Avengers: Endgame", year: 2019, kind: .movie),
            TitleReference(name: "Inside Out", year: 2015, kind: .movie),
            TitleReference(name: "John Wick", year: 2014, kind: .movie),
            TitleReference(name: "Stranger Things", year: 2016, kind: .series),
        ],
        qualities: [
            QualityPreference(quality: .visualEffects, strength: 0.9),
            QualityPreference(quality: .performances, strength: 0.82),
            QualityPreference(quality: .score, strength: 0.74),
            QualityPreference(quality: .screenwriting, strength: 0.7),
            QualityPreference(quality: .cinematography, strength: 0.66),
            QualityPreference(quality: .atmosphere, strength: 0.58),
        ],
        languages: ["English", "Korean", "Japanese", "Spanish"],
        isSample: true
    )
}
#endif
