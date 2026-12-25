import AVFoundation
import Foundation

/// A film's trailer that FRAME may play itself and project onto the virtual cinema's 3D screen:
/// an official trailer published under a free licence (public domain or Creative Commons), as a
/// file AVPlayer can play.
struct DirectTrailer: Equatable, Sendable, Codable, Identifiable {
    enum Kind: Int, Equatable, Sendable, Codable, Comparable {
        /// The film's main theatrical trailer.
        case theatrical
        /// Another official trailer for the film.
        case alternate
        case teaser

        static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    var id: String { url.absoluteString }
    /// The playable file (MPEG-4/QuickTime).
    let url: URL
    /// e.g. "Casablanca trailer (1942)".
    let title: String
    let kind: Kind
    /// Who publishes it, e.g. "Wikimedia Commons".
    let provider: String
    /// e.g. "Public domain" or "CC BY 3.0".
    let license: String
    /// The author to credit, when the licence asks for it.
    let credit: String?
    /// The file's page with its licence details.
    let pageURL: URL?
}

/// Everything known about a film that a trailer provider might match on.
struct TrailerLookup: Equatable, Sendable {
    let tmdbID: String
    let wikidataID: String?
    let imdbID: String?
    let title: String
    let originalTitle: String?
    let year: Int?
    /// ISO 639-1, e.g. "en".
    let language: String?
}

/// A source of trailers FRAME may play itself and project in the cinema.
///
/// To add a licensed provider later (a studio feed, a paid-for catalogue), conform to this and add
/// it to `TrailerSourceResolver.liveValue`'s providers. The resolver merges and ranks every
/// provider's trailers, keeps going when one is down, and caches the result; the cinema and the 3D
/// projection don't change. A provider must only return trailers of the film in the lookup, that
/// FRAME may display, as files AVPlayer can play (MP4, QuickTime or HLS).
protocol DirectTrailerProvider: Sendable {
    /// Shown with each trailer, e.g. "Wikimedia Commons".
    var name: String { get }
    func trailers(for lookup: TrailerLookup) async throws -> [DirectTrailer]
}

/// Where to watch the trailer outside FRAME when the cinema can't project it.
struct WatchLink: Equatable, Sendable, Codable {
    let url: URL
    /// True for an official trailer's YouTube page (listed on TMDB for this film); false for a
    /// YouTube search, which is never presented as a verified trailer.
    let isVerified: Bool

    static func youtube(key: String) -> WatchLink? {
        guard YouTubeEmbed.isValid(key), let url = URL(string: "https://www.youtube.com/watch?v=\(key)") else { return nil }
        return WatchLink(url: url, isVerified: true)
    }

    /// A YouTube search for "<title> <year> official trailer".
    static func search(title: String, year: Int?) -> WatchLink {
        let query = [title, year.map(String.init), "official trailer"].compactMap { $0 }.joined(separator: " ")
        var components = URLComponents(string: "https://www.youtube.com/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        return WatchLink(url: components.url!, isVerified: false)
    }
}

/// Everything the cinema needs to know about a film's trailers.
struct TrailerResolution: Equatable, Sendable, Codable {
    /// Trailers FRAME may project, best first.
    var direct: [DirectTrailer]
    var watch: WatchLink
    /// Set when the look-up for direct trailers couldn't finish (offline, a provider down), so
    /// "none found" isn't certain.
    var directLookupIssue: CinemaTrailerIssue? = nil
    /// The film's backdrop, shown dimmed behind the cinema's messages.
    var backdropURL: URL? = nil

    /// Why the cinema can't project anything, when it can't.
    var unavailableIssue: CinemaTrailerIssue? {
        guard direct.isEmpty else { return nil }
        if let directLookupIssue { return directLookupIssue }
        return watch.isVerified ? .immersiveUnavailable : .noMetadata
    }
}

/// Why a trailer can't play in the cinema, in terms a viewer understands. Never shows provider
/// codes, and never claims more than is known.
enum CinemaTrailerIssue: String, Error, Equatable, Sendable, Codable, CaseIterable {
    /// The film has trailers, but only on services whose own player must show them.
    case immersiveUnavailable
    /// No trailer is listed for the film anywhere FRAME looks.
    case noMetadata
    case removed
    case restricted
    case unsupportedFormat
    case temporaryNetwork
    case offline
    case invalidSource
    case expired

    var headline: String {
        switch self {
        case .temporaryNetwork: "TRAILER DIDN'T LOAD"
        case .offline: "YOU'RE OFFLINE"
        default: "TRAILER UNAVAILABLE"
        }
    }

    var message: String {
        switch self {
        case .immersiveUnavailable: "This trailer is currently unavailable for immersive playback."
        case .noMetadata: "No trailer is listed for this film yet."
        case .removed: "This trailer has been removed by its source."
        case .restricted: "This trailer's source doesn't allow it to play here."
        case .unsupportedFormat: "This trailer's video format can't play in the cinema."
        case .temporaryNetwork: "The trailer couldn't load. Check your connection and try again."
        case .offline: "Connect to the internet to watch the trailer in the cinema."
        case .invalidSource: "This trailer's link isn't working."
        case .expired: "This trailer's link has expired. Try again to get a fresh one."
        }
    }

    /// Worth trying again (the cause may pass); otherwise the viewer is offered YouTube.
    var offersRetry: Bool {
        switch self {
        case .temporaryNetwork, .offline, .expired: true
        default: false
        }
    }

    /// The source itself won't work again: don't keep offering it.
    var isPermanent: Bool {
        switch self {
        case .removed, .restricted, .unsupportedFormat, .invalidSource: true
        default: false
        }
    }
}

enum TrailerSourceError: Error, Equatable {
    /// An HTTP status other than success.
    case http(Int)
    /// The provider answered, but not with what was asked for.
    case malformed
    /// The provider asked FRAME to slow down or is busy.
    case busy
}

/// Sorts errors from look-ups and playback into `CinemaTrailerIssue`s.
enum TrailerIssueClassifier {
    static func issue(for error: Error) -> CinemaTrailerIssue {
        if let issue = error as? CinemaTrailerIssue { return issue }
        if let source = error as? TrailerSourceError {
            switch source {
            case let .http(status):
                switch status {
                case 404, 410: return .removed
                case 401, 403, 451: return .restricted
                case 400: return .invalidSource
                default: return .temporaryNetwork
                }
            case .busy: return .temporaryNetwork
            case .malformed: return .invalidSource
            }
        }
        if let url = error as? URLError { return issue(for: url.code) }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return issue(for: URLError.Code(rawValue: nsError.code)) }
        // AVFoundation often wraps the real cause (a network error, an HTTP status).
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            let inner = issue(for: underlying)
            if inner != .invalidSource { return inner }
        }
        if nsError.domain == AVFoundationErrorDomain {
            switch AVError.Code(rawValue: nsError.code) {
            case .fileFormatNotRecognized, .decoderNotFound, .decoderTemporarilyUnavailable, .incompatibleAsset,
                 .failedToParse, .noCompatibleAlternatesForExternalDisplay:
                return .unsupportedFormat
            case .contentIsNotAuthorized, .contentIsProtected, .applicationIsNotAuthorized:
                return .restricted
            case .contentIsUnavailable:
                return .removed
            case .noLongerPlayable:
                return .expired
            case .serverIncorrectlyConfigured:
                return .invalidSource
            default:
                return .unsupportedFormat
            }
        }
        // CoreMedia reports HTTP failures from streaming as its own codes.
        if nsError.domain == "CoreMediaErrorDomain" {
            switch nsError.code {
            case -12938: return .removed // HTTP 404
            case -12660: return .restricted // HTTP 403
            default: return .temporaryNetwork
            }
        }
        return .invalidSource
    }

    private static func issue(for code: URLError.Code) -> CinemaTrailerIssue {
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            return .offline
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
             .secureConnectionFailed, .cannotLoadFromNetwork, .backgroundSessionWasDisconnected:
            return .temporaryNetwork
        case .fileDoesNotExist, .resourceUnavailable:
            return .removed
        case .userAuthenticationRequired, .noPermissionsToReadFile, .userCancelledAuthentication:
            return .restricted
        case .cannotDecodeContentData, .cannotDecodeRawData, .cannotParseResponse:
            return .unsupportedFormat
        default:
            return .invalidSource
        }
    }
}

/// Which licences let FRAME project a trailer in the cinema: public domain and Creative Commons
/// licences that allow any use with credit. Non-commercial and no-derivatives licences are
/// declined (FRAME is a commercial app, and projection reframes the picture).
enum TrailerLicence {
    static func allowsProjection(_ shortName: String) -> Bool {
        let name = shortName.lowercased().replacingOccurrences(of: "-", with: " ")
        guard !name.isEmpty else { return false }
        if name.hasPrefix("public domain") || name == "pd" || name.hasPrefix("pd ") || name.hasPrefix("cc0") { return true }
        guard name.hasPrefix("cc by") else { return false }
        return !name.contains("nc") && !name.contains("nd")
    }
}
