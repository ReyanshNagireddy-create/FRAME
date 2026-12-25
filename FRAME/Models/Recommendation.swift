import Foundation

/// A title FRAME suggests, with the evidence for suggesting it.
///
/// Quality signals (audience ratings, awards) live on `Title` and come from external sources only.
struct Recommendation: Identifiable, Hashable, Sendable {
    var id: Title.ID { title.id }
    let title: Title
    /// Orders personal rows by shared genres, favorite people and languages. Only a sort key: it's
    /// never shown, because it isn't a measurement.
    let affinity: Int
    /// One sentence explaining *why this user*, grounded in their profile and the title's metadata.
    let reason: String
}

/// Why a Discover row exists: the catalog list it shows, or the part of the viewer's taste it
/// was built from.
enum DiscoverSource: Hashable, Sendable {
    /// Today's most-watched titles, ranked.
    case topTen
    case becauseYouLove(Title)
    case directedBy(PersonSummary)
    case starring(PersonSummary)
    case trending
    case popular
    case popularSeries
    case genre(Genre)
    case seriesGenre(Genre)
    case nowPlaying
    case onTheAir
    case hiddenGems
    /// Picks across the viewer's favorite genres, ordered by affinity.
    case forYou
    case series
    case international(language: String)
    case topRated
    case topRatedSeries
    case upcoming

    /// Rows that come straight from a catalog list rather than from the viewer's taste.
    var isPersonal: Bool {
        switch self {
        case .becauseYouLove, .directedBy, .starring, .forYou, .international: true
        default: false
        }
    }
}

/// A themed row on Discover. The section itself carries the reason the row exists.
struct DiscoverSection: Identifiable, Hashable, Sendable {
    enum Style: Hashable, Sendable {
        /// Portrait one-sheets.
        case poster
        /// Wide backdrop cards.
        case landscape
        /// A numbered top-ten list.
        case ranked
    }

    let id: String
    /// Small label above the title, e.g. "For you".
    let eyebrow: String
    let title: String
    /// Why this row is on *your* Discover.
    let reason: String
    let style: Style
    var items: [Recommendation]
    /// The full list behind the row, for "See all" and paging. `nil` when the row is the whole list.
    var query: CatalogQuery? = nil
    /// What the row was built from, so more pages are scored the same way.
    var source: DiscoverSource? = nil
    /// The next catalog page to load into the row; `nil` when it has everything.
    var nextPage: Int? = nil
}

/// Which part of the catalog Discover shows.
enum DiscoverFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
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
}

struct DiscoverFeed: Equatable, Sendable {
    /// The lead title of the hero carousel.
    let featured: Recommendation
    var sections: [DiscoverSection]
    /// The hero carousel, led by `featured`.
    var spotlight: [Recommendation]

    init(featured: Recommendation, sections: [DiscoverSection], spotlight: [Recommendation] = []) {
        self.featured = featured
        self.sections = sections
        self.spotlight = spotlight.isEmpty ? [featured] : spotlight
    }
}
