#if DEBUG
// Fixtures for SwiftUI previews and tests. Release builds don't contain them.
import Foundation

extension Title {
    /// A built-in sample title (previews and tests).
    init(
        id: String,
        kind: Kind = .movie,
        name: String,
        year: Int,
        runtimeMinutes: Int? = nil,
        genres: [Genre],
        directors: [String],
        cast: [String],
        cinematographer: String? = nil,
        composer: String? = nil,
        synopsis: String,
        originalLanguage: String = "English",
        accolades: [String] = [],
        artwork: Artwork
    ) {
        self.init(
            id: MediaID(provider: .sample, kind: kind, value: id),
            name: name,
            year: year,
            runtimeMinutes: runtimeMinutes,
            genres: genres,
            directors: directors,
            cast: cast,
            cinematographer: cinematographer,
            composer: composer,
            synopsis: synopsis,
            originalLanguage: originalLanguage,
            accolades: accolades,
            artwork: artwork
        )
    }
}
#endif
