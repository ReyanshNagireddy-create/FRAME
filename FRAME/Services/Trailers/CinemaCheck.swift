import ComposableArchitecture
import Foundation

/// Whether the virtual cinema can show a film: only when an official trailer FRAME may play itself
/// was found *and* AVPlayer just opened it. Screens offer the cinema on a yes and the regular
/// trailer otherwise; a check that couldn't finish (offline, a provider down) is a no.
@DependencyClient
struct CinemaCheck: Sendable {
    var isAvailable: @Sendable (_ film: CinemaFilm) async -> Bool = { _ in false }
}

extension CinemaCheck {
    static func live(
        resolve: @escaping @Sendable (CinemaFilm) async throws -> TrailerResolution,
        isPlayable: @escaping @Sendable (URL) async -> Bool
    ) -> CinemaCheck {
        CinemaCheck { film in
            guard let resolution = try? await resolve(film) else { return false }
            for trailer in resolution.direct where await isPlayable(trailer.url) { return true }
            return false
        }
    }
}

extension CinemaCheck: DependencyKey {
    static let liveValue: CinemaCheck = {
        @Dependency(\.trailerSourceResolver) var resolver
        return .live(resolve: { try await resolver.resolve($0) }, isPlayable: CinemaCollectionClient.canPlay)
    }()

    /// Quietly unavailable, so screens that check don't need it stubbed.
    static let testValue = CinemaCheck { _ in false }
    static let previewValue = testValue
}

extension DependencyValues {
    var cinemaCheck: CinemaCheck {
        get { self[CinemaCheck.self] }
        set { self[CinemaCheck.self] = newValue }
    }
}
