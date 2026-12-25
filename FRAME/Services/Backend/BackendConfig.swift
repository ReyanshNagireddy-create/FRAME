import Foundation

/// Where FRAME's backend lives (a Supabase project). Values come from Info.plist, filled in
/// from `Config/Local.xcconfig`, so builds can point at different projects; `FRAMESupabase` builds the app's one SDK client from them. Both
/// values are public by design: the publishable key only identifies the app, and every table is
/// protected by row level security. Private credentials (the TMDB token, secret keys) live only
/// in the backend.
struct BackendConfig: Sendable, Equatable {
    let baseURL: URL
    let publishableKey: String

    static let main: BackendConfig? = BackendConfig(infoDictionary: Bundle.main.infoDictionary ?? [:])

    init(baseURL: URL, publishableKey: String) {
        self.baseURL = baseURL
        self.publishableKey = publishableKey
    }

    init?(infoDictionary: [String: Any]) {
        guard let host = infoDictionary["FRAMEBackendHost"] as? String, !host.isEmpty,
              let key = infoDictionary["FRAMEBackendPublishableKey"] as? String, !key.isEmpty,
              let url = URL(string: "https://\(host)")
        else { return nil }
        self.init(baseURL: url, publishableKey: key)
    }

}

/// Failures FRAME's backend can report, phrased for people.
enum BackendError: Error, Equatable, Sendable {
    /// The app build has no backend configured.
    case notConfigured
    /// The backend is up but has no catalog provider credential yet.
    case catalogNotConnected
    /// The backend doesn't allow anonymous sessions, so syncing is unavailable.
    case anonymousSignInDisabled
    /// No one is signed in, so there's no account to sync to.
    case signedOut
    case unauthorized
    case notFound
    case rateLimited
    case offline
    case server(status: Int)
    case invalidResponse

    var message: String {
        switch self {
        case .notConfigured, .catalogNotConnected:
            "FRAME's film catalog isn't connected yet."
        case .anonymousSignInDisabled:
            "Syncing isn't switched on for this build yet. Your lists are saved on this device."
        case .signedOut:
            "Saved on this device. Sign in to sync your library."
        case .unauthorized:
            "FRAME couldn't verify this app with its server."
        case .notFound:
            "This title is no longer in the catalog."
        case .rateLimited:
            "The catalog is busy. Try again in a moment."
        case .offline:
            "You appear to be offline. Check your connection and try again."
        case .server, .invalidResponse:
            "The catalog didn't respond as expected. Try again in a moment."
        }
    }

    /// Worth retrying automatically once.
    var isTransient: Bool {
        switch self {
        case .server(let status): status == 502 || status == 504
        case .rateLimited: true
        default: false
        }
    }

    static func from(_ error: Error) -> BackendError {
        if let error = error as? BackendError { return error }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                 .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff:
                return .offline
            default:
                return .server(status: -1)
            }
        }
        if error is DecodingError { return .invalidResponse }
        return .server(status: -1)
    }
}

/// A user-facing message for any error a catalog or sync call can throw.
func userMessage(for error: Error) -> String {
    BackendError.from(error).message
}
