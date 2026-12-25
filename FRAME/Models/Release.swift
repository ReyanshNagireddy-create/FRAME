import Foundation

/// A release date that carries its own certainty.
///
/// FRAME never shows a date with more precision or confidence than its source provides: a date
/// known only to the month renders as "March 2027", and anything not officially confirmed is
/// labeled as an estimate along with where the estimate came from.
struct ReleaseDate: Hashable, Codable, Sendable {
    enum Precision: String, Codable, Hashable, Sendable {
        case day
        case month
        case year
    }

    enum Confidence: Hashable, Codable, Sendable {
        case confirmed
        /// A date listed by a catalog source (e.g. TMDB), shown with that source rather than as
        /// an official confirmation.
        case reported(source: String)
        /// An estimate published by a named, reliable source.
        case estimated(source: String)
    }

    var date: Date
    var precision: Precision
    var confidence: Confidence
    /// Only set when the exact time has been officially announced.
    var confirmedTime: ConfirmedTime?

    struct ConfirmedTime: Hashable, Codable, Sendable {
        var timeZoneIdentifier: String
    }

    var isConfirmed: Bool { confidence == .confirmed }

    /// "Mar 1, 2024", "March 2027" or "2027".
    func formattedDate(calendar: Calendar = .current) -> String {
        switch precision {
        case .day:
            date.formatted(.dateTime.month(.abbreviated).day().year())
        case .month:
            date.formatted(.dateTime.month(.wide).year())
        case .year:
            date.formatted(.dateTime.year())
        }
    }

    /// "9:00 PM EST" — only when the time is confirmed.
    var formattedTime: String? {
        guard let confirmedTime, precision == .day,
              let zone = TimeZone(identifier: confirmedTime.timeZoneIdentifier)
        else { return nil }
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        let abbreviation = zone.abbreviation(for: date) ?? zone.identifier
        return "\(date.formatted(style)) \(abbreviation)"
    }
}

/// Where a film premieres.
enum ReleaseVenue: Hashable, Codable, Sendable {
    case theatrical
    case streaming(service: String)
    case seriesPremiere

    var label: String {
        switch self {
        case .theatrical: "In theaters"
        case let .streaming(service): "On \(service)"
        case .seriesPremiere: "Series premiere"
        }
    }
}

struct UpcomingRelease: Identifiable, Hashable, Sendable {
    var id: Title.ID { title.id }
    let title: Title
    let release: ReleaseDate
    let venue: ReleaseVenue
}

struct UpcomingEpisode: Identifiable, Hashable, Sendable {
    var id: String { "\(series.id)-s\(season)e\(episode)" }
    let series: Title
    let season: Int
    let episode: Int
    /// `nil` until the network confirms it.
    let episodeTitle: String?
    let airDate: ReleaseDate
    let summary: String?

    var codeText: String { "S\(season) · E\(episode)" }
}
