import ComposableArchitecture
import Foundation

// The viewer's library, persisted on device and mirrored to FRAME's backend by `LibrarySyncClient`
// (ids only — the catalog stays the source of truth for metadata).

extension SharedReaderKey where Self == FileStorageKey<IdentifiedArrayOf<SavedTitle>>.Default {
    static var watchlist: Self {
        Self[.fileStorage(.documentsDirectory.appending(component: "watchlist-v2.json")), default: []]
    }

    static var favorites: Self {
        Self[.fileStorage(.documentsDirectory.appending(component: "favorites.json")), default: []]
    }
}

extension SharedReaderKey where Self == FileStorageKey<IdentifiedArrayOf<FollowedPerson>>.Default {
    static var followedPeople: Self {
        Self[.fileStorage(.documentsDirectory.appending(component: "followed-people.json")), default: []]
    }
}

extension SharedReaderKey where Self == FileStorageKey<IdentifiedArrayOf<PersonalRating>>.Default {
    static var ratings: Self {
        Self[.fileStorage(.documentsDirectory.appending(component: "ratings.json")), default: []]
    }
}

extension SharedReaderKey where Self == FileStorageKey<[ViewingEvent]>.Default {
    static var viewingHistory: Self {
        Self[.fileStorage(.documentsDirectory.appending(component: "viewing-history.json")), default: []]
    }
}

extension SharedReaderKey where Self == FileStorageKey<TasteProfile>.Default {
    /// The signed-in viewer's taste preferences, kept on device. Empty until the viewer chooses
    /// some: FRAME never assigns preferences on its own.
    static var tasteProfile: Self {
        Self[.fileStorage(.documentsDirectory.appending(component: "taste-profile.json")), default: .empty]
    }
}

extension SharedReaderKey where Self == FileStorageKey<Account?>.Default {
    /// The signed-in account, or `nil` when signed out. Kept on device so the viewer stays signed
    /// in across launches (a Supabase session itself lives in the Keychain).
    static var currentAccount: Self {
        Self[.fileStorage(.applicationSupportDirectory.appending(component: "current-account.json")), default: nil]
    }
}

extension Shared where Value == IdentifiedArrayOf<SavedTitle> {
    /// Adds or removes a title. Returns `true` if the title is now saved.
    @discardableResult
    func toggle(_ title: Title, now: Date) -> Bool {
        withLock { items in
            if items.remove(id: title.id) != nil {
                return false
            }
            items.insert(SavedTitle(title: title, addedAt: now), at: 0)
            return true
        }
    }

    /// Replaces the stored summary of a saved title with a fresher copy, keeping when it was added.
    func refresh(_ title: Title, now: Date) {
        withLock { items in
            guard let existing = items[id: title.id] else { return }
            items[id: title.id] = SavedTitle(title: title, addedAt: existing.addedAt, refreshedAt: now)
        }
    }
}
