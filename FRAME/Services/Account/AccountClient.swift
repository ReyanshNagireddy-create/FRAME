import ComposableArchitecture
import Foundation

/// Account storage, behind whichever provider the build uses (`AccountProvider.current`).
///
/// Local profiles live on this device with no email or password. Supabase accounts keep the
/// same information in FRAME's backend, under row level security.
@DependencyClient
struct AccountClient: Sendable {
    var provider: @Sendable () -> AccountProvider = { .local }
    /// Local profiles saved on this device, most recently created first. Throws when they're there
    /// but can't be read.
    var savedProfiles: @Sendable () async throws -> [Account] = { [] }
    /// Creates a local profile.
    var createProfile: @Sendable (_ profile: UserProfile) async throws -> Account
    /// The account for a Supabase session (profile row and onboarding state).
    var loadAccount: @Sendable (_ session: AuthSession) async throws -> Account
    /// Saves the profile and onboarding state.
    var save: @Sendable (_ account: Account) async throws -> Account
    /// Stores a new profile picture (JPEG) and returns its version.
    var saveAvatar: @Sendable (_ account: Account, _ jpeg: Data) async throws -> Int
    var removeAvatar: @Sendable (_ account: Account) async throws -> Void
    var avatar: @Sendable (_ account: Account) async -> Data? = { _ in nil }
    /// Saves taste preferences wherever the provider keeps them.
    var saveTaste: @Sendable (_ account: Account, _ taste: TasteProfile) async throws -> Void
    /// Keeps a profile's library while it's signed out.
    var storeLibrary: @Sendable (_ account: Account, _ library: LibrarySnapshot) async -> Void
    /// The library to bring back when the account signs in.
    var restoreLibrary: @Sendable (_ account: Account) async throws -> StoredLibrary = { _ in .none }
    /// Deletes the account and everything saved for it.
    var delete: @Sendable (_ account: Account) async throws -> Void
}

/// Where a signed-in account's library comes from.
enum StoredLibrary: Equatable, Sendable {
    case none
    /// A local profile's own saved copy.
    case snapshot(LibrarySnapshot)
    /// Ids from the backend, to be resolved against the catalog.
    case remote(RemoteLibrary)
}

enum AccountError: Error, Equatable, Sendable {
    case usernameTaken
    case notFound
    case notAvailable
    case storage(String)

    var message: String {
        switch self {
        case .usernameTaken: "That username is taken. Try another."
        case .notFound: "This profile no longer exists."
        case .notAvailable: "That isn't available for this kind of account."
        case let .storage(reason): reason
        }
    }
}

extension AccountClient: DependencyKey {
    static var liveValue: AccountClient {
        switch AccountProvider.current {
        case .local:
            return .local(LocalProfileStore())
        case .supabase:
            guard let client = FRAMESupabase.client else { return .local(LocalProfileStore()) }
            return .supabase(client)
        }
    }

    static let previewValue = AccountClient.local(LocalProfileStore(root: URL.temporaryDirectory.appending(component: "FRAMEPreviewProfiles-\(UUID().uuidString)")))

    /// Tests that don't set their own get an empty, throwaway set of local profiles, so screens
    /// that check for an account on appearing (snapshots, previews) work without one.
    static let testValue = AccountClient.local(LocalProfileStore(root: URL.temporaryDirectory.appending(component: "FRAMETestProfiles-\(UUID().uuidString)")))
}

extension DependencyValues {
    var accountClient: AccountClient {
        get { self[AccountClient.self] }
        set { self[AccountClient.self] = newValue }
    }
}

// MARK: - Local profiles

extension AccountClient {
    /// Profiles on this device: no email, no password, nothing sent anywhere.
    static func local(_ store: LocalProfileStore) -> AccountClient {
        AccountClient(
            provider: { .local },
            savedProfiles: { try await store.profiles() },
            createProfile: { profile in try await store.create(profile) },
            loadAccount: { _ in throw AccountError.notAvailable },
            save: { account in try await store.save(account) },
            saveAvatar: { account, jpeg in try await store.saveAvatar(jpeg, for: account.id) },
            removeAvatar: { account in await store.removeAvatar(for: account.id) },
            avatar: { account in await store.avatar(for: account.id) },
            saveTaste: { _, _ in },
            storeLibrary: { account, library in await store.storeLibrary(library, for: account.id) },
            restoreLibrary: { account in
                await store.library(for: account.id).map(StoredLibrary.snapshot) ?? .none
            },
            delete: { account in await store.delete(account.id) }
        )
    }
}

/// Local profiles, kept as files in Application Support:
///
///     Profiles/index.json         every profile's account (name, username, onboarding state)
///     Profiles/<id>/avatar.jpg    its picture
///     Profiles/<id>/library.json  its library while it's signed out
actor LocalProfileStore {
    private struct Index: Codable {
        var profiles: [Account]
    }

    private let root: URL
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> String

    init(
        root: URL = URL.applicationSupportDirectory.appending(component: "Profiles", directoryHint: .isDirectory),
        now: @escaping @Sendable () -> Date = { Date() },
        makeID: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() }
    ) {
        self.root = root
        self.now = now
        self.makeID = makeID
    }

    func profiles() throws -> [Account] {
        try index().profiles.sorted { $0.createdAt > $1.createdAt }
    }

    func create(_ profile: UserProfile) throws -> Account {
        var index = try indexForChanging()
        guard !index.profiles.contains(where: { $0.profile.username == profile.username }) else {
            throw AccountError.usernameTaken
        }
        let account = Account(id: makeID(), provider: .local, email: nil, profile: profile, onboardingCompleted: false, createdAt: now())
        index.profiles.append(account)
        try write(index)
        return account
    }

    func save(_ account: Account) throws -> Account {
        var index = try indexForChanging(keeping: account)
        guard let position = index.profiles.firstIndex(where: { $0.id == account.id }) else { throw AccountError.notFound }
        if index.profiles.contains(where: { $0.id != account.id && $0.profile.username == account.profile.username }) {
            throw AccountError.usernameTaken
        }
        index.profiles[position] = account
        try write(index)
        return account
    }

    func saveAvatar(_ jpeg: Data, for id: String) throws -> Int {
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try jpeg.write(to: folder.appending(component: "avatar.jpg"), options: .atomic)
        } catch {
            throw AccountError.storage("Couldn't save the picture on this device.")
        }
        return Int(now().timeIntervalSince1970 * 1000)
    }

    func removeAvatar(for id: String) {
        try? FileManager.default.removeItem(at: folder(for: id).appending(component: "avatar.jpg"))
    }

    func avatar(for id: String) -> Data? {
        try? Data(contentsOf: folder(for: id).appending(component: "avatar.jpg"))
    }

    func storeLibrary(_ library: LibrarySnapshot, for id: String) {
        let folder = folder(for: id)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(library).write(to: folder.appending(component: "library.json"), options: .atomic)
    }

    func library(for id: String) -> LibrarySnapshot? {
        guard let data = try? Data(contentsOf: folder(for: id).appending(component: "library.json")) else { return nil }
        return try? JSONDecoder().decode(LibrarySnapshot.self, from: data)
    }

    func delete(_ id: String) {
        if var index = try? indexForChanging() {
            index.profiles.removeAll { $0.id == id }
            try? write(index)
        }
        try? FileManager.default.removeItem(at: folder(for: id))
    }

    // MARK: Files

    private var indexURL: URL { root.appending(component: "index.json") }

    private func folder(for id: String) -> URL {
        root.appending(component: id, directoryHint: .isDirectory)
    }

    private func index() throws -> Index {
        guard FileManager.default.fileExists(atPath: indexURL.path(percentEncoded: false)) else { return Index(profiles: []) }
        return try JSONDecoder().decode(Index.self, from: Data(contentsOf: indexURL))
    }

    /// The list, to be written back. A damaged one is set aside, never overwritten, and a new list
    /// starts with the profile being saved.
    private func indexForChanging(keeping account: Account? = nil) throws -> Index {
        do {
            return try index()
        } catch is DecodingError {
            let name = "index-damaged-\(Int(now().timeIntervalSince1970)).json"
            try FileManager.default.moveItem(at: indexURL, to: root.appending(component: name))
            return Index(profiles: account.map { [$0] } ?? [])
        } catch {
            throw AccountError.storage("Couldn't read the profiles saved on this device.")
        }
    }

    private func write(_ index: Index) throws {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
        } catch {
            throw AccountError.storage("Couldn't save your profile on this device.")
        }
    }
}
