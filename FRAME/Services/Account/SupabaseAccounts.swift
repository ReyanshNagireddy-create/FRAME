import Foundation
import Supabase

/// A Supabase account's library as ids, resolved against the catalog when the account signs in.
struct RemoteLibrary: Equatable, Sendable {
    struct TitleEntry: Equatable, Sendable {
        var id: MediaID
        var date: Date
    }

    struct RatingEntry: Equatable, Sendable {
        var id: MediaID
        var value: Int
        var date: Date
    }

    struct ViewingEntry: Equatable, Sendable {
        var id: MediaID
        var date: Date
        var season: Int?
        var episode: Int?
    }

    struct PersonEntry: Equatable, Sendable {
        var id: PersonID
        var date: Date
    }

    struct FavoritePersonEntry: Equatable, Sendable {
        var id: PersonID
        var role: FavoritePerson.Role
    }

    var watchlist: [TitleEntry] = []
    var favorites: [TitleEntry] = []
    var ratings: [RatingEntry] = []
    var viewingHistory: [ViewingEntry] = []
    var followedPeople: [PersonEntry] = []
    var favoritePeople: [FavoritePersonEntry] = []
    var genres: [Genre] = []
    var languages: [String] = []
    var discovery: DiscoveryPreference = .balanced
}

/// The rows FRAME reads back. Every query runs as the signed-in viewer, so row level security
/// returns only their own rows.
private enum Rows {
    struct Profile: Decodable {
        let display_name: String?
        let username: String?
        let avatar_path: String?
    }

    struct Preferences: Decodable {
        let favorite_genres: [String]?
        let languages: [String]?
        let discovery: String?
        let onboarding_completed: Bool?
    }

    struct TitleRow: Decodable {
        let media_type: String
        let provider_id: String
        let added_at: String?
    }

    struct Rating: Decodable {
        let media_type: String
        let provider_id: String
        let rating: Int
        let rated_at: String?
    }

    struct Viewing: Decodable {
        let media_type: String
        let provider_id: String
        let season_number: Int?
        let episode_number: Int?
        let watched_at: String?
    }

    struct Followed: Decodable {
        let provider_person_id: String
        let followed_at: String?
    }

    struct FavoritePersonRow: Decodable {
        let provider_person_id: String
        let role: String
    }
}

extension AccountClient {
    /// Accounts in FRAME's Supabase backend (the production sign-in).
    static func supabase(_ client: SupabaseClient) -> AccountClient {
        let avatars = AvatarCache()

        @Sendable func avatarPath(_ account: Account, version: Int) -> String { "\(account.id)/avatar-\(version).jpg" }

        return AccountClient(
            provider: { .supabase },
            savedProfiles: { [] },
            createProfile: { _ in throw AccountError.notAvailable },
            loadAccount: { session in
                do {
                    let profiles: [Rows.Profile] = try await client.from("profiles")
                        .select("display_name,username,avatar_path").eq("id", value: session.userID).execute().value
                    let preferences: [Rows.Preferences] = try await client.from("user_preferences")
                        .select("onboarding_completed").eq("user_id", value: session.userID).execute().value
                    let profile = profiles.first
                    return Account(
                        id: session.userID,
                        provider: .supabase,
                        email: session.email,
                        profile: UserProfile(
                            displayName: profile?.display_name ?? "",
                            username: profile?.username ?? "",
                            avatarVersion: profile?.avatar_path.flatMap(Self.avatarVersion(fromPath:))
                        ),
                        onboardingCompleted: preferences.first?.onboarding_completed ?? false,
                        createdAt: Date()
                    )
                } catch {
                    throw AccountError.storage(BackendError.fromSupabase(error).message)
                }
            },
            save: { account in
                var profileRow: [String: AnyJSON] = [
                    "id": .string(account.id),
                    "display_name": .string(account.profile.displayName),
                    "username": .string(account.profile.username),
                ]
                profileRow["avatar_path"] = account.profile.avatarVersion.map { .string(avatarPath(account, version: $0)) } ?? .null
                do {
                    try await client.from("profiles").upsert(profileRow, onConflict: "id", returning: .minimal).execute()
                    let preferencesRow: [String: AnyJSON] = [
                        "user_id": .string(account.id),
                        "onboarding_completed": .bool(account.onboardingCompleted),
                    ]
                    try await client.from("user_preferences").upsert(preferencesRow, onConflict: "user_id", returning: .minimal).execute()
                    return account
                } catch let error as PostgrestError where error.code == "23505" {
                    throw AccountError.usernameTaken
                } catch {
                    throw AccountError.storage(BackendError.fromSupabase(error).message)
                }
            },
            saveAvatar: { account, jpeg in
                let version = Int(Date().timeIntervalSince1970 * 1000)
                let bucket = client.storage.from("avatars")
                do {
                    _ = try await bucket.upload(avatarPath(account, version: version), data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))
                } catch {
                    throw AccountError.storage("Couldn't upload your picture. Check your connection and try again.")
                }
                if let old = account.profile.avatarVersion {
                    _ = try? await bucket.remove(paths: [avatarPath(account, version: old)])
                }
                await avatars.store(jpeg, for: account.id, version: version)
                return version
            },
            removeAvatar: { account in
                guard let version = account.profile.avatarVersion else { return }
                _ = try? await client.storage.from("avatars").remove(paths: [avatarPath(account, version: version)])
            },
            avatar: { account in
                guard let version = account.profile.avatarVersion else { return nil }
                if let cached = await avatars.data(for: account.id, version: version) { return cached }
                guard let data = try? await client.storage.from("avatars").download(path: avatarPath(account, version: version)) else { return nil }
                await avatars.store(data, for: account.id, version: version)
                return data
            },
            saveTaste: { account, taste in
                do {
                    let preferencesRow: [String: AnyJSON] = [
                        "user_id": .string(account.id),
                        "favorite_genres": .array(taste.favoriteGenres.map { AnyJSON.string($0.rawValue) }),
                        "languages": .array(taste.languages.map { AnyJSON.string($0) }),
                        "discovery": .string(taste.discovery.rawValue),
                    ]
                    try await client.from("user_preferences").upsert(preferencesRow, onConflict: "user_id", returning: .minimal).execute()
                    // The favorite-people list is replaced as a whole: clear the viewer's rows, then add the current picks.
                    try await client.from("favorite_people").delete(returning: .minimal).eq("user_id", value: account.id).execute()
                    let rows: [[String: AnyJSON]] = taste.favoritePeople.compactMap { favorite in
                        guard favorite.person.id.provider == .tmdb else { return nil }
                        return [
                            "user_id": .string(account.id),
                            "provider": "tmdb",
                            "provider_person_id": .string(favorite.person.id.value),
                            "role": .string(favorite.role.rawValue),
                        ]
                    }
                    if !rows.isEmpty {
                        try await client.from("favorite_people").insert(rows, returning: .minimal).execute()
                    }
                } catch {
                    throw AccountError.storage(BackendError.fromSupabase(error).message)
                }
            },
            storeLibrary: { _, _ in
                // The backend already holds the library; nothing to keep on the device.
            },
            restoreLibrary: { account in
                do {
                    async let preferences: [Rows.Preferences] = client.from("user_preferences")
                        .select("favorite_genres,languages,discovery").eq("user_id", value: account.id).execute().value
                    async let watchlist: [Rows.TitleRow] = client.from("watchlist_items")
                        .select("media_type,provider_id,added_at").execute().value
                    async let favorites: [Rows.TitleRow] = client.from("favorite_titles")
                        .select("media_type,provider_id,added_at").execute().value
                    async let ratings: [Rows.Rating] = client.from("title_ratings")
                        .select("media_type,provider_id,rating,rated_at").execute().value
                    async let history: [Rows.Viewing] = client.from("viewing_history")
                        .select("media_type,provider_id,season_number,episode_number,watched_at").execute().value
                    async let followed: [Rows.Followed] = client.from("followed_people")
                        .select("provider_person_id,followed_at").execute().value
                    async let people: [Rows.FavoritePersonRow] = client.from("favorite_people")
                        .select("provider_person_id,role").execute().value

                    let prefs = try await preferences.first
                    var library = RemoteLibrary()
                    library.watchlist = try await watchlist.compactMap(Self.titleEntry)
                    library.favorites = try await favorites.compactMap(Self.titleEntry)
                    library.ratings = try await ratings.compactMap { row in
                        Self.mediaID(row.media_type, row.provider_id).map { .init(id: $0, value: row.rating, date: Self.date(row.rated_at)) }
                    }
                    library.viewingHistory = try await history.compactMap { row in
                        Self.mediaID(row.media_type, row.provider_id).map {
                            .init(id: $0, date: Self.date(row.watched_at), season: row.season_number, episode: row.episode_number)
                        }
                    }
                    library.followedPeople = try await followed.compactMap { row in
                        Int(row.provider_person_id).map { .init(id: .tmdb($0), date: Self.date(row.followed_at)) }
                    }
                    library.favoritePeople = try await people.compactMap { row in
                        guard let id = Int(row.provider_person_id), let role = FavoritePerson.Role(rawValue: row.role) else { return nil }
                        return .init(id: .tmdb(id), role: role)
                    }
                    library.genres = (prefs?.favorite_genres ?? []).compactMap(Genre.init(rawValue:))
                    library.languages = prefs?.languages ?? []
                    library.discovery = prefs?.discovery.flatMap(DiscoveryPreference.init(rawValue:)) ?? .balanced
                    return .remote(library)
                } catch {
                    throw AccountError.storage(BackendError.fromSupabase(error).message)
                }
            },
            delete: { _ in
                // Deleting a Supabase user needs a server-side function (`delete-account`), which
                // ships with the production sign-in once it's approved and deployed.
                do {
                    _ = try await client.functions.invoke(
                        "delete-account",
                        options: FunctionInvokeOptions(method: .post)
                    ) { data, _ in data }
                } catch {
                    throw AccountError.storage("Couldn't delete your account right now. Try again later.")
                }
            }
        )
    }

    static func avatarVersion(fromPath path: String) -> Int? {
        guard let name = path.split(separator: "/").last, name.hasPrefix("avatar-"), name.hasSuffix(".jpg") else { return nil }
        return Int(name.dropFirst("avatar-".count).dropLast(".jpg".count))
    }

    private static func mediaID(_ mediaType: String, _ providerID: String) -> MediaID? {
        guard let id = Int(providerID) else { return nil }
        switch mediaType {
        case "movie": return .tmdb(.movie, id)
        case "tv": return .tmdb(.series, id)
        default: return nil
        }
    }

    private static func titleEntry(_ row: Rows.TitleRow) -> RemoteLibrary.TitleEntry? {
        mediaID(row.media_type, row.provider_id).map { .init(id: $0, date: date(row.added_at)) }
    }

    /// Postgres timestamps, with or without fractional seconds.
    private static func date(_ value: String?) -> Date {
        guard let value else { return Date() }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value) ?? Date()
    }
}

/// Downloaded profile pictures, cached on the device by account and version.
private actor AvatarCache {
    private let folder = URL.cachesDirectory.appending(component: "FRAMEAvatars", directoryHint: .isDirectory)

    func data(for id: String, version: Int) -> Data? {
        try? Data(contentsOf: folder.appending(component: "\(id)-\(version).jpg"))
    }

    func store(_ data: Data, for id: String, version: Int) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(component: "\(id)-\(version).jpg"), options: .atomic)
    }
}
