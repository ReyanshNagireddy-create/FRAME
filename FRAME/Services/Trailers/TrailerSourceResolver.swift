import ComposableArchitecture
import Foundation

/// Finds every trailer the virtual cinema can use for a film, in one place.
///
/// 1. TMDB (through FRAME's catalog backend) gives the film's YouTube trailers and its Wikidata id.
/// 2. Wikimedia Commons gives official trailers published under free licences, matched to the
///    film by its TMDB id (`WikimediaTrailers`). These can be projected onto the 3D screen.
/// 3. The best YouTube trailer becomes the "Watch on YouTube" link; with none, a YouTube search.
///
/// Results are cached on the device for a few days; incomplete look-ups (offline, a provider
/// down) aren't, so the next visit tries again. Trailers that turn out unplayable are dropped.
@DependencyClient
struct TrailerSourceResolver: Sendable {
    var resolve: @Sendable (_ film: CinemaFilm) async throws -> TrailerResolution
    /// A direct trailer failed for good (removed, unsupported...): don't offer it again.
    var markUnplayable: @Sendable (_ url: URL, _ film: MediaID) async -> Void
}

extension TrailerSourceResolver {
    /// The resolver with Wikimedia Commons as its only direct provider.
    static func live(
        details: @escaping @Sendable (MediaID) async throws -> TitleDetails,
        get: @escaping @Sendable (URL) async throws -> Data,
        cache: TrailerSourceCache
    ) -> TrailerSourceResolver {
        live(details: details, providers: [WikimediaTrailers(get: get)], cache: cache)
    }

    /// - Parameters:
    ///   - details: The film's catalog details (YouTube trailers, Wikidata and IMDb ids).
    ///   - providers: Sources of directly playable trailers, asked in order; their trailers are
    ///     merged and ranked together.
    static func live(
        details: @escaping @Sendable (MediaID) async throws -> TitleDetails,
        providers: [any DirectTrailerProvider],
        cache: TrailerSourceCache
    ) -> TrailerSourceResolver {
        TrailerSourceResolver(
            resolve: { film in
                let key = film.id.value
                if let cached = await cache.resolution(for: key) { return cached }
                let filmDetails: TitleDetails
                do {
                    filmDetails = try await details(film.id)
                } catch {
                    throw TrailerIssueClassifier.issue(for: error)
                }
                // The film's own YouTube trailers, best first (English, official trailer...).
                let youtube = TrailerRanking.ordered(filmDetails.trailers).lazy.compactMap { WatchLink.youtube(key: $0.youtubeKey) }.first
                let year = film.year ?? filmDetails.title.year
                let watch = youtube ?? .search(title: film.name, year: year)
                let lookup = TrailerLookup(
                    tmdbID: key, wikidataID: filmDetails.wikidataID, imdbID: filmDetails.imdbID ?? film.imdbID,
                    title: film.name, originalTitle: filmDetails.title.originalName, year: year,
                    language: filmDetails.title.originalLanguageCode
                )
                var found: [(trailer: DirectTrailer, order: Int)] = []
                var issue: CinemaTrailerIssue?
                for provider in providers {
                    do {
                        for trailer in try await provider.trailers(for: lookup) where !found.contains(where: { $0.trailer.url == trailer.url }) {
                            found.append((trailer, found.count))
                        }
                    } catch {
                        issue = issue ?? TrailerIssueClassifier.issue(for: error)
                    }
                }
                // Theatrical first, then other trailers, then teasers; provider order within each.
                let direct = found.sorted { ($0.trailer.kind, $0.order) < ($1.trailer.kind, $1.order) }.map(\.trailer)
                let resolution = TrailerResolution(
                    direct: direct, watch: watch,
                    directLookupIssue: direct.isEmpty ? issue : nil,
                    backdropURL: filmDetails.title.artwork.backdropURL
                )
                // Only a complete look-up is kept: a provider that was down is asked again next time.
                if issue == nil { await cache.store(resolution, for: key) }
                return resolution
            },
            markUnplayable: { url, film in
                await cache.drop(url, for: film.value)
            }
        )
    }
}

/// Trailer look-ups, kept on the device for `lifetime` so revisiting a film costs no requests.
actor TrailerSourceCache {
    static let lifetime: TimeInterval = 3 * 24 * 3600

    private struct Entry: Codable {
        var resolution: TrailerResolution
        var savedAt: Date
    }

    private let fileURL: URL?
    private let now: @Sendable () -> Date
    private var entries: [String: Entry]?
    /// Trailers found unplayable this session, never offered again.
    private var unplayable: Set<URL> = []

    init(fileURL: URL?, now: @escaping @Sendable () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
    }

    static var defaultFile: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(component: "trailer-sources.json")
    }

    func resolution(for key: String) -> TrailerResolution? {
        loadIfNeeded()
        guard let entry = entries?[key], now().timeIntervalSince(entry.savedAt) < Self.lifetime else { return nil }
        var resolution = entry.resolution
        resolution.direct.removeAll { unplayable.contains($0.url) }
        return resolution
    }

    func store(_ resolution: TrailerResolution, for key: String) {
        loadIfNeeded()
        entries?[key] = Entry(resolution: resolution, savedAt: now())
        // Bounded: drop the oldest when it grows large.
        if let count = entries?.count, count > 400, let oldest = entries?.min(by: { $0.value.savedAt < $1.value.savedAt })?.key {
            entries?[oldest] = nil
        }
        save()
    }

    func drop(_ url: URL, for key: String) {
        loadIfNeeded()
        unplayable.insert(url)
        guard var entry = entries?[key] else { return }
        entry.resolution.direct.removeAll { $0.url == url }
        entries?[key] = entry
        save()
    }

    private func loadIfNeeded() {
        guard entries == nil else { return }
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else {
            entries = [:]
            return
        }
        entries = decoded
    }

    private func save() {
        guard let fileURL, let entries, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// HTTP for Wikimedia's public APIs: no keys, a descriptive User-Agent (Wikimedia's policy for
/// automated clients), short timeouts, one retry for passing failures, and no retry for
/// permanent ones.
enum WikimediaHTTP {
    static let userAgent = "FRAME/1.0 (iOS app; virtual cinema trailer lookup)"
    static let timeout: TimeInterval = 8

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = 20
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept": "application/json"]
        return URLSession(configuration: configuration)
    }()

    @Sendable static func get(_ url: URL) async throws -> Data {
        do {
            return try await once(url)
        } catch {
            guard isTransient(error) else { throw error }
            try await Task.sleep(for: .seconds(1))
            return try await once(url)
        }
    }

    private static func once(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 429 { throw TrailerSourceError.busy }
        guard (200..<300).contains(status) else { throw TrailerSourceError.http(status) }
        return data
    }

    static func isTransient(_ error: Error) -> Bool {
        if let source = error as? TrailerSourceError {
            if case let .http(status) = source { return status >= 500 }
            return source == .busy
        }
        return TrailerIssueClassifier.issue(for: error) == .temporaryNetwork
    }
}

extension TrailerSourceResolver: DependencyKey {
    static let liveValue: TrailerSourceResolver = {
        @Dependency(\.catalogClient) var catalogClient
        return .live(
            details: { try await catalogClient.details($0) },
            // Add licensed providers here; the cinema needs no other change.
            providers: [WikimediaTrailers(get: WikimediaHTTP.get)],
            cache: TrailerSourceCache(fileURL: TrailerSourceCache.defaultFile)
        )
    }()

    /// Tests: no answer (pages stay "unknown"); tests that need one stub `resolve`.
    static let testValue = TrailerSourceResolver(resolve: { _ in throw CancellationError() }, markUnplayable: { _, _ in })
    /// Previews: nothing found, quietly.
    static let previewValue = TrailerSourceResolver(
        resolve: { film in TrailerResolution(direct: [], watch: .search(title: film.name, year: film.year)) },
        markUnplayable: { _, _ in }
    )
}

extension DependencyValues {
    var trailerSourceResolver: TrailerSourceResolver {
        get { self[TrailerSourceResolver.self] }
        set { self[TrailerSourceResolver.self] = newValue }
    }
}
