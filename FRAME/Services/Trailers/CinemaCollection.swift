import AVFoundation
import ComposableArchitecture
import Foundation

/// Films whose official trailer is confirmed to play on the virtual cinema's 3D screen.
///
/// Built on the device, never hardcoded: candidate films come from `CinemaCandidateSource`s
/// (today, Wikidata's films with a linked trailer); each is kept only when
/// `TrailerSourceResolver` finds a licensed direct trailer and AVPlayer can open it. Films
/// confirmed on their own page join too. Rebuilt every few days, so it grows as trailers appear
/// (or a new licensed provider is added to the resolver) and drops ones that stop working.
@DependencyClient
struct CinemaCollectionClient: Sendable {
    /// The collection as last confirmed, from the device.
    var cached: @Sendable () async -> [Title] = { [] }
    /// The collection, rebuilt first if it's stale.
    var refresh: @Sendable () async -> [Title] = { [] }
    /// A film just confirmed to play in the cinema (from its page).
    var record: @Sendable (_ title: Title) async -> Void
}

/// A source of films that might have a projectable trailer, best first. Candidates are only
/// suggestions: the resolver confirms each one.
protocol CinemaCandidateSource: Sendable {
    func candidates(limit: Int) async throws -> [MediaID]
}

/// Films on Wikidata that have a TMDB id and a video marked as their trailer, in Wikidata's search
/// order (well-known films first). One structured search and one batch read; no text search.
struct WikidataTrailerCandidates: CinemaCandidateSource {
    let get: @Sendable (URL) async throws -> Data

    func candidates(limit: Int) async throws -> [MediaID] {
        // Instances of "film" (Q11424) with a TMDB movie id (P4947) and a video (P10).
        let search = try await get(WikimediaTrailers.url(host: "www.wikidata.org", [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: "haswbstatement:P31=Q11424 haswbstatement:P4947 haswbstatement:P10"),
            URLQueryItem(name: "srlimit", value: "50"),
            URLQueryItem(name: "srprop", value: ""),
        ]))
        guard let root = try JSONSerialization.jsonObject(with: search) as? [String: Any] else { throw TrailerSourceError.malformed }
        if root["error"] != nil { throw TrailerSourceError.busy }
        let items = ((root["query"] as? [String: Any])?["search"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
        guard !items.isEmpty else { return [] }
        let entities = try await get(WikimediaTrailers.url(host: "www.wikidata.org", [
            URLQueryItem(name: "action", value: "wbgetentities"),
            URLQueryItem(name: "ids", value: items.joined(separator: "|")),
            URLQueryItem(name: "props", value: "claims"),
        ]))
        guard let entityRoot = try JSONSerialization.jsonObject(with: entities) as? [String: Any] else { throw TrailerSourceError.malformed }
        let byID = entityRoot["entities"] as? [String: Any] ?? [:]
        var ids: [MediaID] = []
        for item in items {
            guard let data = try? JSONSerialization.data(withJSONObject: ["entities": [item: byID[item] ?? [:]]]),
                  let tmdbID = try? Self.trailerFilm(in: data) else { continue }
            ids.append(.tmdb(.movie, tmdbID))
            if ids.count == limit { break }
        }
        return ids
    }

    /// The TMDB id of the entry's film, when it has a video in the role of trailer.
    private static func trailerFilm(in data: Data) throws -> Int? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entity = (root["entities"] as? [String: Any])?.values.first as? [String: Any],
              let claims = entity["claims"] as? [String: Any],
              let tmdb = (claims["P4947"] as? [[String: Any]])?.first.flatMap({ (($0["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? String }),
              let id = Int(tmdb),
              let entry = try WikimediaTrailers.entry(from: data, tmdbID: tmdb, requireTMDBMatch: true),
              !entry.trailerFiles.isEmpty else { return nil }
        return id
    }
}

/// The collection on the device, with when it was last rebuilt.
actor CinemaCollectionStore {
    static let lifetime: TimeInterval = 3 * 24 * 3600

    private struct Saved: Codable {
        var titles: [Title]
        var rebuiltAt: Date?
    }

    private let fileURL: URL?
    private let now: @Sendable () -> Date
    private var saved: Saved?

    init(fileURL: URL?, now: @escaping @Sendable () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
    }

    static var defaultFile: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(component: "cinema-collection.json")
    }

    var titles: [Title] { load().titles }

    var isStale: Bool {
        guard let rebuiltAt = load().rebuiltAt else { return true }
        return now().timeIntervalSince(rebuiltAt) >= Self.lifetime
    }

    func replace(with titles: [Title]) {
        saved = Saved(titles: titles, rebuiltAt: now())
        save()
    }

    func add(_ title: Title) {
        var current = load()
        guard !current.titles.contains(where: { $0.id == title.id }) else { return }
        current.titles.append(title)
        saved = current
        save()
    }

    private func load() -> Saved {
        if let saved { return saved }
        let loaded = fileURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        let value = loaded ?? Saved(titles: [], rebuiltAt: nil)
        saved = value
        return value
    }

    private func save() {
        guard let fileURL, let saved, let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

extension CinemaCollectionClient {
    /// - Parameters:
    ///   - candidates: Where candidate films come from, asked in order until one answers.
    ///   - isPlayable: Whether AVPlayer can open a trailer file.
    ///   - limit: Candidates checked per rebuild.
    ///   - pause: Waits between films, to go gently on the providers.
    static func live(
        candidates: [any CinemaCandidateSource],
        details: @escaping @Sendable (MediaID) async throws -> TitleDetails,
        resolver: TrailerSourceResolver,
        isPlayable: @escaping @Sendable (URL) async -> Bool,
        store: CinemaCollectionStore,
        limit: Int = 16,
        pause: @escaping @Sendable () async -> Void = { try? await Task.sleep(for: .milliseconds(300)) }
    ) -> CinemaCollectionClient {
        CinemaCollectionClient(
            cached: { await store.titles },
            refresh: {
                guard await store.isStale else { return await store.titles }
                var ids: [MediaID] = []
                for source in candidates {
                    if let found = try? await source.candidates(limit: limit), !found.isEmpty {
                        ids = found
                        break
                    }
                }
                // Couldn't reach any source: keep what's there and try again next time.
                guard !ids.isEmpty else { return await store.titles }
                var confirmed: [Title] = []
                for id in ids {
                    guard let film = try? await details(id).title, !film.isSeries else { continue }
                    let cinemaFilm = CinemaFilm(id: film.id, name: film.name, year: film.year)
                    if let resolution = try? await resolver.resolve(cinemaFilm) {
                        for trailer in resolution.direct where await isPlayable(trailer.url) {
                            confirmed.append(film)
                            break
                        }
                    }
                    await pause()
                }
                await store.replace(with: confirmed)
                return confirmed
            },
            record: { title in
                await store.add(title)
            }
        )
    }

    /// Whether AVPlayer can open the file, giving up after 10 s.
    @Sendable static func canPlay(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { (try? await asset.load(.isPlayable)) ?? false }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}

extension CinemaCollectionClient: DependencyKey {
    static let liveValue: CinemaCollectionClient = {
        @Dependency(\.catalogClient) var catalogClient
        @Dependency(\.trailerSourceResolver) var resolver
        return .live(
            candidates: [WikidataTrailerCandidates(get: WikimediaHTTP.get)],
            details: { try await catalogClient.details($0) },
            resolver: resolver,
            isPlayable: CinemaCollectionClient.canPlay,
            store: CinemaCollectionStore(fileURL: CinemaCollectionStore.defaultFile)
        )
    }()

    /// Empty and quiet, so screens that show the collection don't need it stubbed.
    static let testValue = CinemaCollectionClient(cached: { [] }, refresh: { [] }, record: { _ in })
    static let previewValue = testValue
}

extension DependencyValues {
    var cinemaCollection: CinemaCollectionClient {
        get { self[CinemaCollectionClient.self] }
        set { self[CinemaCollectionClient.self] = newValue }
    }
}
