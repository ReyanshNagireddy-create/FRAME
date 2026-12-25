import ComposableArchitecture
import Foundation

/// The viewer's account: who is signed in, creating and choosing profiles, onboarding, editing,
/// and signing out.
///
/// The library (watchlist, favorites, ratings, history, follows) and taste profile on screen
/// always belong to the signed-in account. Signing out keeps them with that account (on the
/// device for a local profile, in the backend for an email account) and clears them from the
/// app, so the next person never sees them. Signing back in brings them back.
@Reducer
struct AccountFeature {
    @ObservableState
    struct State: Equatable {
        @Shared(.currentAccount) var account: Account?
        @Shared(.tasteProfile) var tasteProfile: TasteProfile
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @Shared(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @Shared(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @Shared(.viewingHistory) var viewingHistory: [ViewingEvent]
        @Shared(.followedPeople) var followedPeople: IdentifiedArrayOf<FollowedPerson>
        var provider: AccountProvider = .local
        var avatar: Data?
        /// Local profiles on this device, offered when signed out.
        var savedProfiles: [Account] = []
        /// Their pictures, by account id.
        var savedAvatars: [String: Data] = [:]
        var isBusy = false
        var errorMessage: String?
        @Presents var onboarding: OnboardingFeature.State?
        @Presents var editor: OnboardingFeature.State?
        @Presents var auth: AuthFeature.State?
        @Presents var settings: AccountSettingsFeature.State?
        @Presents var alert: AlertState<Action.Alert>?

        var isSignedIn: Bool { account != nil }

        /// Everything the signed-in viewer has saved, as it is now.
        var librarySnapshot: LibrarySnapshot {
            LibrarySnapshot(
                watchlist: Array(watchlist),
                favorites: Array(favorites),
                ratings: Array(ratings),
                viewingHistory: viewingHistory,
                followedPeople: Array(followedPeople),
                tasteProfile: tasteProfile
            )
        }
    }

    enum Action {
        case appLaunched
        case launchChecked(provider: AccountProvider, profiles: [Account]?, session: AuthSession?)
        case avatarLoaded(Data?)
        case savedAvatarsLoaded([String: Data])
        case createProfileTapped
        case continueAsTapped(Account)
        case signInTapped
        case createAccountTapped
        case sessionStarted(AuthSession)
        case signedIn(Account, LibrarySnapshot?)
        case signInFailed(String)
        case editProfileTapped
        case editTasteTapped
        case editStepTapped(OnboardingFeature.Step)
        case resumeSetupTapped
        case settingsTapped
        case signOutTapped
        case signedOut([Account])
        case openURL(URL)
        case linkFailed(String)
        case passwordRecoveryOpened(AuthSession)
        case errorDismissed
        case onboarding(PresentationAction<OnboardingFeature.Action>)
        case editor(PresentationAction<OnboardingFeature.Action>)
        case auth(PresentationAction<AuthFeature.Action>)
        case settings(PresentationAction<AccountSettingsFeature.Action>)
        case alert(PresentationAction<Alert>)

        enum Alert: Equatable {
            case confirmSignOut
        }
    }

    @Dependency(\.accountClient) var accountClient
    @Dependency(\.authClient) var authClient
    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.intelligenceClient) var intelligenceClient

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .appLaunched:
                return .run { [accountClient, authClient] send in
                    let provider = accountClient.provider()
                    let profiles = try? await accountClient.savedProfiles()
                    let session = provider == .supabase ? await authClient.currentSession() : nil
                    await send(.launchChecked(provider: provider, profiles: profiles, session: session))
                }

            case let .launchChecked(provider, profiles, session):
                state.provider = provider
                let current: [Account] = state.account.map { [$0] } ?? []
                let saved: [Account] = profiles ?? current
                state.savedProfiles = saved
                guard let account = state.account else {
                    // An email session with no account on screen (e.g. after reinstalling): restore it.
                    if let session { return .send(.sessionStarted(session)) }
                    return loadSavedAvatars(saved)
                }
                // The account on screen must still exist: a deleted local profile, a session that
                // ended or an account from another provider signs out without keeping anything.
                // A list that can't be read says nothing about it, so everything stays.
                let stillValid = switch account.provider {
                case .local: provider == .local && saved.contains { $0.id == account.id }
                case .supabase: provider == .supabase && session?.userID == account.id
                }
                guard stillValid else {
                    clearLibrary(&state)
                    return loadSavedAvatars(saved)
                }
                if !account.onboardingCompleted {
                    state.onboarding = OnboardingFeature.State(mode: .setup(account), steps: Self.setupSteps(after: account))
                }
                return loadAvatar(account)

            case let .avatarLoaded(data):
                state.avatar = data
                return .none

            case let .savedAvatarsLoaded(avatars):
                state.savedAvatars = avatars
                return .none

            case .createProfileTapped:
                state.onboarding = OnboardingFeature.State(mode: .newLocalProfile)
                return .none

            case let .continueAsTapped(account):
                guard !state.isBusy else { return .none }
                state.isBusy = true
                state.errorMessage = nil
                return .run { [accountClient, catalogClient] send in
                    do {
                        let stored = try await accountClient.restoreLibrary(account)
                        await send(.signedIn(account, await LibraryRestorer.snapshot(from: stored, catalog: catalogClient)))
                    } catch {
                        await send(.signInFailed((error as? AccountError)?.message ?? "Couldn't open this profile. Try again."))
                    }
                }

            case .signInTapped:
                state.auth = AuthFeature.State(mode: .signIn)
                return .none

            case .createAccountTapped:
                state.auth = AuthFeature.State(mode: .createAccount)
                return .none

            case let .sessionStarted(session):
                state.isBusy = true
                state.errorMessage = nil
                return .run { [accountClient, catalogClient] send in
                    do {
                        let account = try await accountClient.loadAccount(session)
                        let stored = try await accountClient.restoreLibrary(account)
                        await send(.signedIn(account, await LibraryRestorer.snapshot(from: stored, catalog: catalogClient)))
                    } catch {
                        await send(.signInFailed((error as? AccountError)?.message ?? "Couldn't load your account. Try again."))
                    }
                }

            case let .signedIn(account, snapshot):
                state.isBusy = false
                state.auth = nil
                if let snapshot { mergeLibrary(snapshot, into: &state) }
                state.$account.withLock { $0 = account }
                if !account.onboardingCompleted {
                    state.onboarding = OnboardingFeature.State(mode: .setup(account), steps: Self.setupSteps(after: account))
                }
                return loadAvatar(account)

            case let .signInFailed(message):
                state.isBusy = false
                state.errorMessage = message
                return .none

            case .editProfileTapped:
                guard let account = state.account else { return .none }
                state.editor = OnboardingFeature.State(mode: .edit(account), steps: [.profile], avatar: state.avatar)
                return .none

            case .editTasteTapped:
                guard let account = state.account else { return .none }
                state.editor = OnboardingFeature.State(mode: .edit(account), steps: [.genres, .actors, .directors, .preferences])
                return .none

            case let .editStepTapped(step):
                guard let account = state.account else { return .none }
                state.editor = OnboardingFeature.State(mode: .edit(account), steps: [step], avatar: state.avatar)
                return .none

            case .resumeSetupTapped:
                guard let account = state.account, !account.onboardingCompleted else { return .none }
                state.onboarding = OnboardingFeature.State(mode: .setup(account), steps: Self.setupSteps(after: account))
                return .none

            case .settingsTapped:
                guard let account = state.account else { return .none }
                state.settings = AccountSettingsFeature.State(account: account)
                return .none

            case .signOutTapped:
                guard let account = state.account else { return .none }
                state.alert = AlertState {
                    TextState("Sign out?")
                } actions: {
                    ButtonState(role: .destructive, action: .confirmSignOut) { TextState("Sign Out") }
                    ButtonState(role: .cancel) { TextState("Cancel") }
                } message: {
                    TextState(account.provider == .local
                        ? "Your profile, favorites and watchlist stay saved on this device. Choose your profile to continue later."
                        : "Your favorites and watchlist stay saved to your account. Sign in again to get them back.")
                }
                return .none

            case .alert(.presented(.confirmSignOut)):
                return signOut(&state, keepingLibrary: true)

            case let .signedOut(profiles):
                state.isBusy = false
                state.savedProfiles = profiles
                return loadSavedAvatars(profiles)

            case let .openURL(url):
                return .run { [authClient] send in
                    do {
                        switch try await authClient.handle(url) {
                        case let .signedIn(session): await send(.sessionStarted(session))
                        case let .passwordRecovery(session): await send(.passwordRecoveryOpened(session))
                        case nil: break
                        }
                    } catch {
                        await send(.linkFailed(AuthFailure(error).message))
                    }
                }

            case let .passwordRecoveryOpened(session):
                state.auth = AuthFeature.State(mode: .newPassword(session), email: session.email)
                return .none

            case let .linkFailed(message):
                state.errorMessage = message
                return .none

            case .errorDismissed:
                state.errorMessage = nil
                return .none

            // MARK: Children

            case let .onboarding(.presented(.delegate(.profileCreated(account, avatar)))):
                // A new local profile: the viewer is signed in to it, keeping anything they saved
                // before creating it.
                state.$account.withLock { $0 = account }
                state.avatar = avatar
                return .none

            case let .onboarding(.presented(.delegate(.finished(account, avatar)))):
                state.$account.withLock { $0 = account }
                state.avatar = avatar
                state.onboarding = nil
                return refreshProfiles()

            case .onboarding(.presented(.delegate(.cancelled))):
                state.onboarding = nil
                return .none

            case let .editor(.presented(.delegate(.finished(account, avatar)))):
                state.$account.withLock { $0 = account }
                state.avatar = avatar
                state.editor = nil
                return refreshProfiles()

            case .editor(.presented(.delegate(.cancelled))):
                state.editor = nil
                return .none

            case let .auth(.presented(.delegate(.signedIn(session)))):
                return .send(.sessionStarted(session))

            case .auth(.presented(.delegate(.cancelled))):
                state.auth = nil
                return .none

            case .settings(.presented(.delegate(.signOut))):
                state.settings = nil
                return .send(.signOutTapped)

            case .settings(.presented(.delegate(.deleted))):
                state.settings = nil
                // What FRAME learned belongs to the profile: it goes with it. So do its Frillion reels.
                let profile = IntelligenceProfile(account: state.account)
                if let id = state.account?.id {
                    @Shared(.frillionArchive(id)) var reels = FrillionArchive()
                    $reels.withLock { $0 = FrillionArchive() }
                }
                return .merge(
                    signOut(&state, keepingLibrary: false),
                    .run { [intelligenceClient] _ in try? await intelligenceClient.reset(profile) }
                )

            case .settings(.presented(.delegate(.close))):
                state.settings = nil
                return .none

            case .onboarding, .editor, .auth, .settings, .alert:
                return .none
            }
        }
        .ifLet(\.$onboarding, action: \.onboarding) { OnboardingFeature() }
        .ifLet(\.$editor, action: \.editor) { OnboardingFeature() }
        .ifLet(\.$auth, action: \.auth) { AuthFeature() }
        .ifLet(\.$settings, action: \.settings) { AccountSettingsFeature() }
        .ifLet(\.$alert, action: \.alert)
    }

    /// First-run steps still to do: an account that already has a name skips the profile step.
    static func setupSteps(after account: Account) -> [OnboardingFeature.Step] {
        account.profile.username.isEmpty ? OnboardingFeature.Step.allCases : Array(OnboardingFeature.Step.allCases.dropFirst())
    }

    private func loadAvatar(_ account: Account) -> Effect<Action> {
        .run { [accountClient] send in
            await send(.avatarLoaded(await accountClient.avatar(account)))
        }
    }

    private func loadSavedAvatars(_ profiles: [Account]) -> Effect<Action> {
        let withPictures = profiles.filter { $0.profile.avatarVersion != nil }
        guard !withPictures.isEmpty else { return .none }
        return .run { [accountClient] send in
            var avatars: [String: Data] = [:]
            for account in withPictures {
                if let data = await accountClient.avatar(account) { avatars[account.id] = data }
            }
            await send(.savedAvatarsLoaded(avatars))
        }
    }

    private func refreshProfiles() -> Effect<Action> {
        .run { [accountClient] send in
            await send(.signedOut((try? await accountClient.savedProfiles()) ?? []))
        }
    }

    /// Signs out: keeps the library with the account (unless the account was deleted), then clears
    /// it from the app.
    private func signOut(_ state: inout State, keepingLibrary: Bool) -> Effect<Action> {
        guard let account = state.account else { return .none }
        let snapshot = state.librarySnapshot
        clearLibrary(&state)
        state.isBusy = true
        return .run { [accountClient, authClient, librarySync] send in
            switch account.provider {
            case .local:
                if keepingLibrary { await accountClient.storeLibrary(account, snapshot) }
            case .supabase:
                // Send anything still queued while the session is valid, then forget the queue.
                if keepingLibrary { _ = await librarySync.flush() }
                await librarySync.reset()
                await authClient.signOut()
            }
            await send(.signedOut((try? await accountClient.savedProfiles()) ?? []))
        }
    }

    private func clearLibrary(_ state: inout State) {
        state.$account.withLock { $0 = nil }
        state.$tasteProfile.withLock { $0 = .empty }
        state.$watchlist.withLock { $0 = [] }
        state.$favorites.withLock { $0 = [] }
        state.$ratings.withLock { $0 = [] }
        state.$viewingHistory.withLock { $0 = [] }
        state.$followedPeople.withLock { $0 = [] }
        state.avatar = nil
    }

    /// Puts an account's library on screen. Anything saved while signed out is kept too: it was
    /// saved by whoever is holding the phone, who has just signed in.
    private func mergeLibrary(_ snapshot: LibrarySnapshot, into state: inout State) {
        func merged(_ stored: [SavedTitle], _ current: IdentifiedArrayOf<SavedTitle>) -> IdentifiedArrayOf<SavedTitle> {
            var result = IdentifiedArray(uniqueElements: stored.sorted { $0.addedAt > $1.addedAt })
            for item in current where result[id: item.id] == nil { result.append(item) }
            return IdentifiedArray(uniqueElements: result.sorted { $0.addedAt > $1.addedAt })
        }
        state.$watchlist.withLock { $0 = merged(snapshot.watchlist, $0) }
        state.$favorites.withLock { $0 = merged(snapshot.favorites, $0) }
        state.$ratings.withLock { ratings in
            var result = IdentifiedArray(uniqueElements: snapshot.ratings)
            for rating in ratings where result[id: rating.id] == nil { result.append(rating) }
            ratings = result
        }
        state.$viewingHistory.withLock { history in
            history = (snapshot.viewingHistory + history).sorted { $0.watchedAt > $1.watchedAt }
        }
        state.$followedPeople.withLock { followed in
            var result = IdentifiedArray(uniqueElements: snapshot.followedPeople)
            for person in followed where result[id: person.id] == nil { result.append(person) }
            followed = result
        }
        state.$tasteProfile.withLock { $0 = snapshot.tasteProfile }
    }
}

/// Turns a stored library into what the app shows: a local profile's own copy as is, or an email
/// account's ids resolved against the catalog.
enum LibraryRestorer {
    static func snapshot(from stored: StoredLibrary, catalog: CatalogClient) async -> LibrarySnapshot? {
        switch stored {
        case .none: return nil
        case let .snapshot(snapshot): return snapshot
        case let .remote(remote): return await resolve(remote, catalog: catalog)
        }
    }

    static func resolve(_ remote: RemoteLibrary, catalog: CatalogClient) async -> LibrarySnapshot {
        let titleIDs = Array(Set(
            remote.watchlist.map(\.id) + remote.favorites.map(\.id) + remote.ratings.map(\.id) + remote.viewingHistory.map(\.id)
        ))
        let personIDs = Array(Set(remote.followedPeople.map(\.id) + remote.favoritePeople.map(\.id)))

        async let titles = lookUp(titleIDs) { try await catalog.details($0).title }
        async let people = lookUp(personIDs) { try await catalog.person($0).summary }
        let titleByID = await titles
        let personByID = await people

        var taste = TasteProfile.empty
        taste.favoriteGenres = remote.genres
        taste.languages = remote.languages
        taste.discovery = remote.discovery
        taste.setFavoritePeople(remote.favoritePeople.compactMap { entry in
            personByID[entry.id].map { FavoritePerson(person: $0, role: entry.role) }
        })

        return LibrarySnapshot(
            watchlist: remote.watchlist.compactMap { entry in titleByID[entry.id].map { SavedTitle(title: $0, addedAt: entry.date) } },
            favorites: remote.favorites.compactMap { entry in titleByID[entry.id].map { SavedTitle(title: $0, addedAt: entry.date) } },
            ratings: remote.ratings.compactMap { entry in
                titleByID[entry.id].map { PersonalRating(title: $0, value: entry.value, ratedAt: entry.date) }
            },
            viewingHistory: remote.viewingHistory.compactMap { entry in
                titleByID[entry.id].map { ViewingEvent(id: UUID(), title: $0, watchedAt: entry.date, season: entry.season, episode: entry.episode) }
            },
            followedPeople: remote.followedPeople.compactMap { entry in
                personByID[entry.id].map { FollowedPerson(person: $0, followedAt: entry.date) }
            },
            tasteProfile: taste
        )
    }

    /// Looks up ids a few at a time; ids the catalog no longer has are left out.
    private static func lookUp<ID: Hashable & Sendable, Value: Sendable>(
        _ ids: [ID],
        _ fetch: @escaping @Sendable (ID) async throws -> Value
    ) async -> [ID: Value] {
        var results: [ID: Value] = [:]
        for batch in stride(from: 0, to: ids.count, by: 6).map({ Array(ids[$0..<min($0 + 6, ids.count)]) }) {
            await withTaskGroup(of: (ID, Value?).self) { group in
                for id in batch {
                    group.addTask { (id, try? await fetch(id)) }
                }
                for await (id, value) in group {
                    if let value { results[id] = value }
                }
            }
        }
        return results
    }
}
