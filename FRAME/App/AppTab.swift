import Foundation

enum AppTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case discover
    case upcoming
    case search
    case frillion
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: "Discover"
        case .upcoming: "Upcoming"
        case .search: "Search"
        case .frillion: "Frillion"
        case .profile: "Profile"
        }
    }

    /// SF Symbol; the selected state uses its `.fill` variant where one exists.
    var symbol: String {
        switch self {
        case .discover: "film.stack"
        case .upcoming: "calendar"
        case .search: "magnifyingglass"
        // Drawn by `FilmReelIcon`; this symbol is only the large-content fallback.
        case .frillion: "film"
        case .profile: "person.crop.circle"
        }
    }
}

/// Films / series filter shared by Upcoming and Watchlist.
enum MediaFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case movies
    case series

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .movies: "Movies"
        case .series: "TV Shows"
        }
    }

    func includes(_ title: Title) -> Bool {
        switch self {
        case .all: true
        case .movies: title.kind == .movie
        case .series: title.kind == .series
        }
    }
}
