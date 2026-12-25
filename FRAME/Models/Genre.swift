import Foundation

/// FRAME's provider-neutral genres. Provider adapters map their own genre ids onto these.
enum Genre: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case action
    case adventure
    case animation
    case comedy
    case crime
    case documentary
    case drama
    case family
    case fantasy
    case history
    case horror
    case kids
    case music
    case mystery
    case news
    case reality
    case romance
    case scienceFiction
    case soap
    case talk
    case thriller
    case tvMovie
    case war
    case western

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .action: "Action"
        case .adventure: "Adventure"
        case .animation: "Animation"
        case .comedy: "Comedy"
        case .crime: "Crime"
        case .documentary: "Documentary"
        case .drama: "Drama"
        case .family: "Family"
        case .fantasy: "Fantasy"
        case .history: "History"
        case .horror: "Horror"
        case .kids: "Kids"
        case .music: "Music"
        case .mystery: "Mystery"
        case .news: "News"
        case .reality: "Reality"
        case .romance: "Romance"
        case .scienceFiction: "Science Fiction"
        case .soap: "Soap"
        case .talk: "Talk"
        case .thriller: "Thriller"
        case .tvMovie: "TV Movie"
        case .war: "War"
        case .western: "Western"
        }
    }

    /// Genres offered for browsing films, in display order.
    static let browsableFilmGenres: [Genre] = [
        .scienceFiction, .thriller, .drama, .mystery, .romance, .crime, .horror, .comedy,
        .documentary, .animation, .action, .adventure, .fantasy, .history, .music, .war, .western, .family,
    ]
}
