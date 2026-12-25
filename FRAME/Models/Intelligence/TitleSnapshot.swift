import Foundation

/// The few catalog fields an intelligence record needs to show a title later: name, year, genres
/// and a pointer to its official poster. Records keep this instead of a full `Title` copy.
struct TitleSnapshot: Identifiable, Hashable, Codable, Sendable {
    let id: MediaID
    var name: String
    var year: Int?
    var genres: [Genre]
    var poster: RemoteImage?

    init(id: MediaID, name: String, year: Int?, genres: [Genre], poster: RemoteImage?) {
        self.id = id
        self.name = name
        self.year = year
        self.genres = genres
        self.poster = poster
    }

    init(_ title: Title) {
        self.id = title.id
        self.name = title.name
        self.year = title.year
        self.genres = title.genres
        self.poster = title.artwork.poster
    }

    /// A summary for cards and artwork.
    var title: Title {
        Title(id: id, name: name, year: year, genres: genres, artwork: .generated(seed: id.description, poster: poster))
    }
}
