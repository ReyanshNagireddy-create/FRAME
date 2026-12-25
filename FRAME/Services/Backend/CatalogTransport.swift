import Foundation
import Supabase

/// Fetches raw provider JSON for a provider path, e.g. `/search/multi`.
///
/// Provider adapters depend on this, not on URLSession, so they can be tested with recorded
/// responses and pointed at a different backend without changes.
struct CatalogTransport: Sendable {
    typealias Load = @Sendable (_ path: String, _ query: [URLQueryItem]) async throws -> Data

    /// `isReadable` says whether an answer can be used; one that can't is an error, and isn't kept.
    var get: @Sendable (_ path: String, _ query: [URLQueryItem], _ isReadable: @escaping @Sendable (Data) -> Bool) async throws -> Data

    init(_ load: @escaping Load) {
        get = { path, query, isReadable in try Self.readable(try await load(path, query), isReadable) }
    }

    private init(get: @escaping @Sendable (String, [URLQueryItem], @escaping @Sendable (Data) -> Bool) async throws -> Data) {
        self.get = get
    }

    private static func readable(_ data: Data, _ isReadable: (Data) -> Bool) throws -> Data {
        guard isReadable(data) else { throw BackendError.invalidResponse }
        return data
    }
}

extension CatalogTransport {
    /// Calls FRAME's `catalog` Edge Function through the Supabase SDK. The function holds the
    /// provider credential server-side; the app sends only its publishable key.
    static func supabase(_ client: SupabaseClient, cache: ResponseCache = ResponseCache()) -> CatalogTransport {
        cached(by: cache) { path, query in
            try await invoke(client, function: "catalog/\(path)", query: query, retriesLeft: 1)
        }
    }

    /// Answers from `cache` when it can, and otherwise with `load` (which gets the path without its
    /// leading slash).
    static func cached(by cache: ResponseCache, load: @escaping Load) -> CatalogTransport {
        CatalogTransport(get: { path, query, isReadable in
            let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
            let sortedQuery = query.sorted { $0.name < $1.name }
            func key(_ query: [URLQueryItem]) -> String {
                "catalog/\(trimmed)?" + query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
            }
            // "From today on" is a different request every day. Offline, yesterday's list is still
            // the one to show, so it's also saved without its dates.
            let undated = sortedQuery.filter { !$0.name.contains("_date.") }
            return try await cache.data(
                for: key(sortedQuery),
                fallbackKey: undated.count < sortedQuery.count ? key(undated) + "#any-day" : nil,
                ttl: timeToLive(forPath: path),
                // What the viewer searched for isn't written to disk.
                persists: !path.hasPrefix("/search")
            ) {
                try readable(try await load(trimmed, sortedQuery), isReadable)
            }
        })
    }

    private static func invoke(_ client: SupabaseClient, function: String, query: [URLQueryItem], retriesLeft: Int) async throws -> Data {
        do {
            return try await client.functions.invoke(
                function,
                options: FunctionInvokeOptions(method: .get, query: query, headers: ["Accept": "application/json"])
            ) { data, _ in data }
        } catch {
            let mapped = BackendError.fromSupabase(error)
            if mapped.isTransient, retriesLeft > 0 {
                try await Task.sleep(for: .milliseconds(450))
                return try await invoke(client, function: function, query: query, retriesLeft: retriesLeft - 1)
            }
            throw mapped
        }
    }

    /// How long a response stays fresh on device, by kind of request.
    static func timeToLive(forPath path: String) -> TimeInterval {
        if path.hasPrefix("/search") { return 10 * 60 }
        if path.hasPrefix("/trending") { return 30 * 60 }
        if path.hasPrefix("/discover") || path.hasSuffix("/popular") || path.hasSuffix("/top_rated")
            || path.hasSuffix("/now_playing") || path.hasSuffix("/upcoming") {
            return 60 * 60
        }
        return 6 * 60 * 60
    }

    static func classify(status: Int, body: Data) -> BackendError {
        let code = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
        switch (status, code) {
        // No provider credential yet, or one the provider rejects: either way the catalog
        // isn't connected until the secret is fixed.
        case (503, "catalog_not_configured"), (502, "catalog_auth_failed"): return .catalogNotConnected
        case (_, "rate_limited"), (429, _): return .rateLimited
        case (401, _), (403, _): return .unauthorized
        case (404, _): return .notFound
        default: return .server(status: status)
        }
    }

    private struct ErrorBody: Decodable {
        let error: String?
    }

    /// A transport for builds with no backend: every call reports the missing configuration.
    static let unconfigured = CatalogTransport { _, _ in throw BackendError.notConfigured }
}

extension URLSession {
    /// The backend's session. Responses are kept by `ResponseCache`, so the URL cache is memory only.
    static let frameCatalog: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 0)
        configuration.requestCachePolicy = .useProtocolCachePolicy
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()
}
