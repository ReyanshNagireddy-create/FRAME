import ComposableArchitecture
import Foundation

/// YouTube's embed rules for FRAME.
enum YouTubeEmbed {
    /// The official embed address, e.g. https://www.youtube.com/embed/KEY?playsinline=1.
    static func url(for key: String) -> URL? {
        guard isValid(key) else { return nil }
        return URL(string: "https://www.youtube.com/embed/\(key)?playsinline=1")
    }

    /// YouTube ids are 11 characters of letters, digits, "-" and "_". Anything else is rejected,
    /// so a catalog value can never inject markup into the player page.
    static func isValid(_ key: String) -> Bool {
        key.count == 11 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

/// Which trailer to show first: English before other languages; then official trailers, official
/// teasers, other trailers and other teasers; newest first within each. Fan edits, signed or
/// described versions and re-release trailers follow the regular ones.
enum TrailerRanking {
    static func ordered(_ trailers: [Trailer]) -> [Trailer] {
        trailers.enumerated().sorted { lhs, rhs in
            let left = rank(lhs.element), right = rank(rhs.element)
            if left != right { return left < right }
            let leftDate = lhs.element.publishedAt ?? "", rightDate = rhs.element.publishedAt ?? ""
            if leftDate != rightDate { return leftDate > rightDate }
            return lhs.offset < rhs.offset
        }
        .map(\.element)
    }

    private static func rank(_ trailer: Trailer) -> Int {
        let english = trailer.language == nil || trailer.language == "en"
        let kind: Int = switch (trailer.kind == "Trailer", trailer.isOfficial) {
        case (true, true): 0
        case (false, true): 2
        case (true, false): 4
        case (false, false): 6
        }
        return (english ? 0 : 10) + kind + (isSpecialCut(trailer.name) ? 1 : 0)
    }

    private static func isSpecialCut(_ name: String) -> Bool {
        name.range(
            of: #"\b(fan[ -]?(edit|made|cut)|asl|bsl|sign language|audio descri(bed|ption)|re-?release|anniversary)\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }
}

/// A film's playable trailers, best first, cached per film for the session.
@DependencyClient
struct TrailerClient: Sendable {
    var trailers: @Sendable (_ id: MediaID) async throws -> [Trailer]
}

extension TrailerClient {
    /// Loads each film's trailers once; failures aren't cached, so a retry can succeed.
    static func cached(loading load: @escaping @Sendable (MediaID) async throws -> [Trailer]) -> TrailerClient {
        let cache = TrailerCache()
        return TrailerClient(trailers: { id in
            if let cached = await cache.trailers(for: id) { return cached }
            let trailers = try await load(id)
            await cache.store(trailers, for: id)
            return trailers
        })
    }
}

private actor TrailerCache {
    private var byFilm: [MediaID: [Trailer]] = [:]

    func trailers(for id: MediaID) -> [Trailer]? { byFilm[id] }

    func store(_ trailers: [Trailer], for id: MediaID) {
        // Bounded: a session rarely opens hundreds of films.
        if byFilm.count > 300 { byFilm.removeAll() }
        byFilm[id] = trailers
    }
}

extension TrailerClient: DependencyKey {
    /// Trailers come with the title's details through FRAME's catalog backend (TMDB `videos`), so
    /// no extra credentials or services are involved.
    static let liveValue = TrailerClient.cached { id in
        @Dependency(\.catalogClient) var catalogClient
        return try await catalogClient.details(id).trailers
    }

    static let testValue = TrailerClient()
}

extension DependencyValues {
    var trailerClient: TrailerClient {
        get { self[TrailerClient.self] }
        set { self[TrailerClient.self] = newValue }
    }
}
