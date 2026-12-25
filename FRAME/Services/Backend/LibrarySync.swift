import ComposableArchitecture
import Foundation
import Supabase

/// One change to the viewer's library, queued until the backend confirms it.
enum LibraryChange: Codable, Equatable, Sendable {
    case watchlist(MediaID, added: Bool, at: Date)
    case favorite(MediaID, added: Bool, at: Date)
    /// `nil` clears the rating.
    case rating(MediaID, value: Int?, at: Date)
    case watched(MediaID, at: Date, season: Int?, episode: Int?)
    case follow(PersonID, role: FollowedRole, followed: Bool, at: Date)
    /// The viewer's preferences. `nil` fields are left unchanged on the backend.
    case preferences(region: String?, favoriteGenres: [Genre]?, languages: [String]?)

    /// Changes with the same key replace each other in the queue (the latest wins). Viewing events
    /// are each kept.
    var coalescingKey: String? {
        switch self {
        case let .watchlist(id, _, _): "watchlist|\(id)"
        case let .favorite(id, _, _): "favorite|\(id)"
        case let .rating(id, _, _): "rating|\(id)"
        case .watched: nil
        case let .follow(id, _, _, _): "follow|\(id)"
        case .preferences: "preferences"
        }
    }

    /// Only catalog-backed ids sync; sample titles exist only in previews.
    var isSyncable: Bool {
        switch self {
        case let .watchlist(id, _, _), let .favorite(id, _, _), let .rating(id, _, _), let .watched(id, _, _, _):
            id.provider == .tmdb
        case let .follow(id, _, _, _):
            id.provider == .tmdb
        case let .preferences(region, genres, languages):
            region != nil || genres != nil || languages != nil
        }
    }
}

enum SyncStatus: Equatable, Sendable {
    case idle
    case syncing
    case synced(Date)
    /// Saved on this device; the backend can't take changes yet (reason is user-facing).
    case localOnly(String)
    case failed(String)

    var label: String {
        switch self {
        case .idle: "Saved on this device"
        case .syncing: "Syncing…"
        case let .synced(date): "Synced \(date.formatted(.relative(presentation: .named)))"
        case let .localOnly(reason), let .failed(reason): reason
        }
    }
}

/// Mirrors library changes (ids only) to FRAME's backend.
@DependencyClient
struct LibrarySyncClient: Sendable {
    var record: @Sendable (_ change: LibraryChange) async -> Void
    var flush: @Sendable () async -> SyncStatus = { .idle }
    var pendingCount: @Sendable () async -> Int = { 0 }
    /// Forgets queued changes, when the account they belong to signs out.
    var reset: @Sendable () async -> Void = {}
}

extension LibrarySyncClient: DependencyKey {
    static let liveValue: LibrarySyncClient = {
        // Local profiles keep everything on the device; only Supabase accounts sync.
        guard AccountProvider.current == .supabase, let client = FRAMESupabase.client else { return .noop }
        let engine = LibrarySyncEngine(auth: .supabase(client), store: .supabase(client))
        return LibrarySyncClient(
            record: { change in await engine.record(change) },
            flush: { await engine.flush() },
            pendingCount: { await engine.pendingCount },
            reset: { await engine.reset() }
        )
    }()

    static let previewValue = LibrarySyncClient.noop
    static let testValue = LibrarySyncClient.noop

    static let noop = LibrarySyncClient(record: { _ in }, flush: { .idle }, pendingCount: { 0 }, reset: {})
}

extension DependencyValues {
    var librarySync: LibrarySyncClient {
        get { self[LibrarySyncClient.self] }
        set { self[LibrarySyncClient.self] = newValue }
    }
}

/// One write to the viewer's library tables. Built from a `LibraryChange` without any I/O, so the
/// mapping can be tested on its own; `LibraryStore` applies it.
enum LibraryOperation: Equatable, Sendable {
    struct Filter: Equatable, Sendable {
        let column: String
        let value: String
    }

    case upsert(table: String, onConflict: String, row: [String: AnyJSON])
    case insert(table: String, row: [String: AnyJSON])
    case delete(table: String, matching: [Filter])

    var table: String {
        switch self {
        case let .upsert(table, _, _), let .insert(table, _), let .delete(table, _): table
        }
    }

    /// The write for a change, on behalf of a signed-in viewer. Rows hold ids only — never
    /// catalog metadata.
    static func make(for change: LibraryChange, userID: String) -> LibraryOperation {
        let iso = ISO8601DateFormatter()
        func titleRow(_ id: MediaID) -> [String: AnyJSON] {
            [
                "user_id": .string(userID),
                "provider": "tmdb",
                "media_type": .string(id.kind == .movie ? "movie" : "tv"),
                "provider_id": .string(id.value),
            ]
        }
        func titleFilters(_ id: MediaID) -> [Filter] {
            [
                Filter(column: "provider", value: "tmdb"),
                Filter(column: "media_type", value: id.kind == .movie ? "movie" : "tv"),
                Filter(column: "provider_id", value: id.value),
            ]
        }
        let titleConflict = "user_id,provider,media_type,provider_id"

        switch change {
        case let .watchlist(id, added, at):
            return added
                ? .upsert(table: "watchlist_items", onConflict: titleConflict,
                          row: titleRow(id).merging(["added_at": .string(iso.string(from: at))]) { $1 })
                : .delete(table: "watchlist_items", matching: titleFilters(id))
        case let .favorite(id, added, at):
            return added
                ? .upsert(table: "favorite_titles", onConflict: titleConflict,
                          row: titleRow(id).merging(["added_at": .string(iso.string(from: at))]) { $1 })
                : .delete(table: "favorite_titles", matching: titleFilters(id))
        case let .rating(id, value, at):
            guard let value, PersonalRating.range.contains(value) else {
                return .delete(table: "title_ratings", matching: titleFilters(id))
            }
            return .upsert(table: "title_ratings", onConflict: titleConflict, row: titleRow(id).merging([
                "rating": .integer(value),
                "rated_at": .string(iso.string(from: at)),
            ]) { $1 })
        case let .watched(id, at, season, episode):
            var row = titleRow(id)
            row["watched_at"] = .string(iso.string(from: at))
            if id.kind == .series {
                if let season { row["season_number"] = .integer(season) }
                if let episode { row["episode_number"] = .integer(episode) }
            }
            return .insert(table: "viewing_history", row: row)
        case let .follow(id, role, followed, at):
            return followed
                ? .upsert(table: "followed_people", onConflict: "user_id,provider,provider_person_id", row: [
                    "user_id": .string(userID),
                    "provider": "tmdb",
                    "provider_person_id": .string(id.value),
                    "role": .string(role.rawValue),
                    "followed_at": .string(iso.string(from: at)),
                ])
                : .delete(table: "followed_people", matching: [
                    Filter(column: "provider", value: "tmdb"),
                    Filter(column: "provider_person_id", value: id.value),
                ])
        case let .preferences(region, genres, languages):
            var row: [String: AnyJSON] = ["user_id": .string(userID)]
            if let region { row["region"] = .string(region) }
            if let genres { row["favorite_genres"] = .array(genres.map { .string($0.rawValue) }) }
            if let languages { row["languages"] = .array(languages.map { .string($0) }) }
            return .upsert(table: "user_preferences", onConflict: "user_id", row: row)
        }
    }
}

/// Applies library operations to the backend.
struct LibraryStore: Sendable {
    var apply: @Sendable (_ operation: LibraryOperation) async throws -> Void

    /// Writes through the Supabase SDK's database client, as the signed-in viewer. Row level
    /// security limits every write to the viewer's own rows.
    static func supabase(_ client: SupabaseClient) -> LibraryStore {
        LibraryStore { operation in
            do {
                switch operation {
                case let .upsert(table, conflict, row):
                    try await client.from(table).upsert(row, onConflict: conflict, returning: .minimal).execute()
                case let .insert(table, row):
                    try await client.from(table).insert(row, returning: .minimal).execute()
                case let .delete(table, filters):
                    var query = client.from(table).delete(returning: .minimal)
                    for filter in filters {
                        query = query.eq(filter.column, value: filter.value)
                    }
                    try await query.execute()
                }
            } catch {
                throw BackendError.fromSupabase(error)
            }
        }
    }
}

/// A persisted outbox of library changes, flushed to Supabase through the SDK.
actor LibrarySyncEngine {
    private let auth: BackendAuth
    private let store: LibraryStore
    private let outboxURL: URL?
    private var outbox: [LibraryChange]
    private var isFlushing = false
    private let defaults: UserDefaults?

    /// When the backend last confirmed every queued change.
    private var lastSynced: Date? {
        get { defaults?.object(forKey: "library.lastSyncedAt") as? Date }
        set { defaults?.set(newValue, forKey: "library.lastSyncedAt") }
    }

    init(
        auth: BackendAuth,
        store: LibraryStore,
        outboxURL: URL? = URL.applicationSupportDirectory.appending(component: "library-outbox.json"),
        defaults: UserDefaults? = .standard
    ) {
        self.auth = auth
        self.store = store
        self.outboxURL = outboxURL
        self.defaults = defaults
        outbox = outboxURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([LibraryChange].self, from: $0) } ?? []
    }

    var pendingCount: Int { outbox.count }

    /// Drops every queued change (they belonged to an account that signed out).
    func reset() {
        outbox = []
        persist()
        lastSynced = nil
    }

    func record(_ change: LibraryChange) async {
        guard change.isSyncable else { return }
        if let key = change.coalescingKey {
            outbox.removeAll { $0.coalescingKey == key }
        }
        outbox.append(change)
        persist()
        _ = await flush()
    }

    func flush() async -> SyncStatus {
        guard !isFlushing else { return .syncing }
        // Nothing queued: report the last confirmed sync, never an unconfirmed one.
        guard !outbox.isEmpty else { return lastSynced.map(SyncStatus.synced) ?? .idle }
        isFlushing = true
        defer { isFlushing = false }

        do {
            var userID = try await auth.userID()
            while let change = outbox.first {
                do {
                    try await store.apply(.make(for: change, userID: userID))
                } catch BackendError.unauthorized {
                    // The session may have been revoked server-side: start over once, then retry.
                    await auth.reset()
                    userID = try await auth.userID()
                    try await store.apply(.make(for: change, userID: userID))
                }
                outbox.removeFirst()
                persist()
            }
            let now = Date()
            lastSynced = now
            return .synced(now)
        } catch BackendError.anonymousSignInDisabled {
            return .localOnly(BackendError.anonymousSignInDisabled.message)
        } catch BackendError.signedOut {
            return .localOnly(BackendError.signedOut.message)
        } catch {
            return .failed("Couldn't sync just now. Your changes are saved and will sync later.")
        }
    }

    private func persist() {
        guard let outboxURL else { return }
        try? FileManager.default.createDirectory(at: outboxURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(outbox).write(to: outboxURL, options: .atomic)
    }
}
