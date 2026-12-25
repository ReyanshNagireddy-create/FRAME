import Foundation

/// The film a trailer look-up or the virtual cinema is for.
struct CinemaFilm: Hashable, Sendable {
    var id: MediaID
    var name: String
    /// The IMDb id, for matching the film in a trailer provider's catalog.
    var imdbID: String? = nil
    /// The release year, for matching when no id is shared.
    var year: Int? = nil

    init(id: MediaID, name: String, imdbID: String? = nil, year: Int? = nil) {
        self.id = id
        self.name = name
        self.imdbID = imdbID
        self.year = year
    }

    init(title: Title, details: TitleDetails?) {
        self.init(id: title.id, name: title.name, imdbID: details?.imdbID, year: title.year)
    }
}
