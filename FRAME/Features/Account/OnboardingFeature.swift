import ComposableArchitecture
import Foundation

/// Setting up a profile, and every later change to it: name, username and picture; favorite
/// genres, movies, TV shows, actors and directors; and recommendation preferences.
///
/// First-run onboarding walks through all the steps. Editing from the Profile tab opens just the
/// steps being changed. Movies, shows and people are picked from the live catalog.
@Reducer
struct OnboardingFeature {
    enum Step: String, CaseIterable, Equatable, Sendable {
        case profile
        case genres
        case movies
        case shows
        case actors
        case directors
        case preferences

        var title: String {
            switch self {
            case .profile: "Create your profile"
            case .genres: "What do you like to watch?"
            case .movies: "Favorite movies"
            case .shows: "Favorite TV shows"
            case .actors: "Favorite actors"
            case .directors: "Favorite directors"
            case .preferences: "Your recommendations"
            }
        }

        var subtitle: String {
            switch self {
            case .profile: "This is how you'll appear in FRAME."
            case .genres: "Pick the genres you enjoy most. Your recommendations start here."
            case .movies: "Search for movies you love. FRAME finds more like them."
            case .shows: "Search for shows you love."
            case .actors: "Whose movies would you watch anything for?"
            case .directors: "Filmmakers whose work you follow."
            case .preferences: "Choose how adventurous your picks should be."
            }
        }

        /// Steps a viewer may skip. The profile is required.
        var isOptional: Bool { self != .profile }

        var searchScope: SearchScope? {
            switch self {
            case .movies: .movies
            case .shows: .series
            case .actors, .directors: .people
            case .profile, .genres, .preferences: nil
            }
        }

        var searchPrompt: String {
            switch self {
            case .movies: "Search movies"
            case .shows: "Search TV shows"
            case .actors: "Search actors"
            case .directors: "Search directors"
            default: ""
            }
        }
    }

    enum Mode: Equatable, Sendable {
        /// A new local profile: the account is created when the profile step is saved.
        case newLocalProfile
        /// First-run setup for an account that exists.
        case setup(Account)
        /// Changing part of a profile later.
        case edit(Account)
    }

    @ObservableState
    struct State: Equatable {
        var mode: Mode
        var steps: [Step]
        var stepIndex = 0
        /// The account being set up or edited (created during the profile step for a new profile).
        var account: Account?

        var displayName = ""
        var username = ""
        var avatar: Data?
        var avatarChanged = false
        var displayNameError: String?
        var usernameError: String?

        var genres: [Genre] = []
        var movies: [Title] = []
        var shows: [Title] = []
        var actors: [PersonSummary] = []
        var directors: [PersonSummary] = []
        var discovery: DiscoveryPreference = .balanced
        var languages: [String] = []

        var query = ""
        var titleResults: [Title] = []
        var personResults: [PersonSummary] = []
        var suggestedTitles: [Title] = []
        var suggestedPeople: [PersonSummary] = []
        var isSearching = false
        var searchMessage: String?

        var isSaving = false
        var errorMessage: String?

        @Shared(.tasteProfile) var tasteProfile: TasteProfile
        @Shared(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>

        init(mode: Mode, steps: [Step] = Step.allCases, avatar: Data? = nil) {
            self.mode = mode
            self.steps = steps
            self.avatar = avatar
            switch mode {
            case .newLocalProfile:
                account = nil
            case let .setup(account), let .edit(account):
                self.account = account
                displayName = account.profile.displayName
                username = account.profile.username
            }
            let taste = tasteProfile
            genres = taste.favoriteGenres
            actors = taste.favoritePeople.filter { $0.role == .actor }.map(\.person)
            directors = taste.favoritePeople.filter { $0.role == .director }.map(\.person)
            discovery = taste.discovery
            languages = taste.languages
            movies = favorites.map(\.title).filter { $0.kind == .movie }
            shows = favorites.map(\.title).filter { $0.kind == .series }
        }

        var step: Step { steps[stepIndex] }
        var isFirstStep: Bool { stepIndex == 0 }
        var isLastStep: Bool { stepIndex == steps.count - 1 }
        var isEditing: Bool { if case .edit = mode { true } else { false } }

        /// "Step 2 of 7", for first-run onboarding.
        var progress: Double { Double(stepIndex + 1) / Double(steps.count) }

        var continueLabel: String {
            if isEditing { return isLastStep ? "Save" : "Next" }
            return isLastStep ? "Finish" : "Continue"
        }

        var selectedTitles: [Title] { step == .shows ? shows : movies }
        var selectedPeople: [PersonSummary] { step == .directors ? directors : actors }

        func isSelected(_ title: Title) -> Bool { selectedTitles.contains { $0.id == title.id } }
        func isSelected(_ person: PersonSummary) -> Bool { selectedPeople.contains { $0.id == person.id } }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case stepAppeared
        case suggestedTitlesLoaded(Step, [Title])
        case suggestedPeopleLoaded(Step, [PersonSummary])
        case titleResultsLoaded(String, [Title])
        case personResultsLoaded(String, [PersonSummary])
        case searchFailed(String, String)
        case genreToggled(Genre)
        case titleToggled(Title)
        case personToggled(PersonSummary)
        case languageToggled(String)
        case avatarPicked(Data)
        case avatarPrepared(Data?)
        case removeAvatarTapped
        case continueTapped
        case skipTapped
        case backTapped
        case cancelTapped
        case profileSaved(Account)
        case finished(Account)
        case saveFailed(AccountError)
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            /// A new local profile now exists: the viewer is signed in to it.
            case profileCreated(Account, avatar: Data?)
            case finished(Account, avatar: Data?)
            case cancelled
        }
    }

    private enum CancelID { case search, suggestions }

    @Dependency(\.accountClient) var accountClient
    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.continuousClock) var clock
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.query):
                return search(&state)

            case .binding(\.displayName):
                state.displayNameError = nil
                return .none

            case .binding(\.username):
                state.usernameError = nil
                return .none

            case .binding:
                return .none

            case .stepAppeared:
                return loadSuggestions(state)

            case let .suggestedTitlesLoaded(step, titles):
                guard step == state.step else { return .none }
                state.suggestedTitles = titles
                return .none

            case let .suggestedPeopleLoaded(step, people):
                guard step == state.step else { return .none }
                state.suggestedPeople = people
                return .none

            case let .titleResultsLoaded(query, titles):
                guard query == state.query else { return .none }
                state.isSearching = false
                state.titleResults = titles
                state.searchMessage = titles.isEmpty ? "No matches for “\(query)”." : nil
                return .none

            case let .personResultsLoaded(query, people):
                guard query == state.query else { return .none }
                state.isSearching = false
                state.personResults = people
                state.searchMessage = people.isEmpty ? "No matches for “\(query)”." : nil
                return .none

            case let .searchFailed(query, message):
                guard query == state.query else { return .none }
                state.isSearching = false
                state.searchMessage = message
                return .none

            case let .genreToggled(genre):
                if let index = state.genres.firstIndex(of: genre) {
                    state.genres.remove(at: index)
                } else {
                    state.genres.append(genre)
                }
                return .none

            case let .titleToggled(title):
                if title.kind == .series {
                    toggle(title, in: &state.shows)
                } else {
                    toggle(title, in: &state.movies)
                }
                return .none

            case let .personToggled(person):
                if state.step == .directors {
                    toggle(person, in: &state.directors)
                } else {
                    toggle(person, in: &state.actors)
                }
                return .none

            case let .languageToggled(language):
                if let index = state.languages.firstIndex(of: language) {
                    state.languages.remove(at: index)
                } else {
                    state.languages.append(language)
                }
                return .none

            case let .avatarPicked(data):
                return .run { send in
                    await send(.avatarPrepared(AvatarImage.prepare(data)))
                }

            case let .avatarPrepared(data):
                guard let data else {
                    state.errorMessage = "That picture couldn't be used. Try another."
                    return .none
                }
                state.avatar = data
                state.avatarChanged = true
                return .none

            case .removeAvatarTapped:
                state.avatar = nil
                state.avatarChanged = true
                return .none

            case .continueTapped:
                guard !state.isSaving else { return .none }
                state.errorMessage = nil
                if state.step == .profile {
                    return saveProfile(&state)
                }
                if state.isLastStep {
                    return finish(&state)
                }
                return advance(&state)

            case .skipTapped:
                guard state.step.isOptional, !state.isSaving else { return .none }
                if state.isLastStep { return finish(&state) }
                return advance(&state)

            case .backTapped:
                guard !state.isFirstStep, !state.isSaving else { return .none }
                state.stepIndex -= 1
                resetSearch(&state)
                return loadSuggestions(state)

            case .cancelTapped:
                return .send(.delegate(.cancelled))

            case let .profileSaved(account):
                state.isSaving = false
                let wasNew = state.account == nil
                state.account = account
                state.avatarChanged = false
                let created: Effect<Action> = wasNew
                    ? .send(.delegate(.profileCreated(account, avatar: state.avatar)))
                    : .none
                if state.isLastStep {
                    return .concatenate(created, finish(&state))
                }
                return .concatenate(created, advance(&state))

            case let .finished(account):
                state.isSaving = false
                state.account = account
                return .send(.delegate(.finished(account, avatar: state.avatar)))

            case let .saveFailed(error):
                state.isSaving = false
                if error == .usernameTaken {
                    state.usernameError = error.message
                } else {
                    state.errorMessage = error.message
                }
                return .none

            case .delegate:
                return .none
            }
        }
    }

    // MARK: Steps

    private func advance(_ state: inout State) -> Effect<Action> {
        guard !state.isLastStep else { return .none }
        state.stepIndex += 1
        resetSearch(&state)
        return loadSuggestions(state)
    }

    private func resetSearch(_ state: inout State) {
        state.query = ""
        state.titleResults = []
        state.personResults = []
        state.suggestedTitles = []
        state.suggestedPeople = []
        state.isSearching = false
        state.searchMessage = nil
    }

    private func toggle(_ title: Title, in list: inout [Title]) {
        if let index = list.firstIndex(where: { $0.id == title.id }) {
            list.remove(at: index)
        } else {
            list.append(title)
        }
    }

    private func toggle(_ person: PersonSummary, in list: inout [PersonSummary]) {
        if let index = list.firstIndex(where: { $0.id == person.id }) {
            list.remove(at: index)
        } else {
            list.append(person)
        }
    }

    // MARK: Saving

    private func saveProfile(_ state: inout State) -> Effect<Action> {
        state.displayNameError = AccountValidation.displayNameError(state.displayName)
        state.usernameError = AccountValidation.usernameError(state.username)
        guard state.displayNameError == nil, state.usernameError == nil else { return .none }

        state.isSaving = true
        let displayName = state.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = AccountValidation.normalizedUsername(state.username)
        state.username = username
        let existing = state.account
        let avatarChanged = state.avatarChanged
        let avatar = state.avatar
        return .run { [accountClient] send in
            do {
                var account: Account
                if let existing {
                    account = existing
                    account.profile.displayName = displayName
                    account.profile.username = username
                } else {
                    account = try await accountClient.createProfile(UserProfile(displayName: displayName, username: username))
                }
                if avatarChanged {
                    if let avatar {
                        account.profile.avatarVersion = try await accountClient.saveAvatar(account, avatar)
                    } else {
                        try await accountClient.removeAvatar(account)
                        account.profile.avatarVersion = nil
                    }
                }
                account = try await accountClient.save(account)
                await send(.profileSaved(account))
            } catch let error as AccountError {
                await send(.saveFailed(error))
            } catch {
                await send(.saveFailed(.storage("Couldn't save your profile. Try again.")))
            }
        }
    }

    /// Applies the edited steps to the viewer's taste profile and favorites, then saves them.
    private func finish(_ state: inout State) -> Effect<Action> {
        guard var account = state.account else { return .none }
        state.isSaving = true
        let edited = Set(state.steps)

        var taste = state.tasteProfile
        taste.displayName = account.profile.displayName
        if edited.contains(.genres) { taste.favoriteGenres = state.genres }
        if edited.contains(.actors) || edited.contains(.directors) {
            var people = taste.favoritePeople
            if edited.contains(.actors) {
                people.removeAll { $0.role == .actor }
                people += state.actors.map { FavoritePerson(person: $0, role: .actor) }
            }
            if edited.contains(.directors) {
                people.removeAll { $0.role == .director }
                people += state.directors.map { FavoritePerson(person: $0, role: .director) }
            }
            taste.setFavoritePeople(people)
        }
        if edited.contains(.preferences) {
            taste.discovery = state.discovery
            taste.languages = state.languages
        }

        // Favorite movies and shows are the same list as the heart on a title's page.
        var changes: [LibraryChange] = []
        let date = now
        for (step, kind, picks) in [(Step.movies, Title.Kind.movie, state.movies), (Step.shows, Title.Kind.series, state.shows)]
        where edited.contains(step) {
            let pickedIDs = Set(picks.map(\.id))
            let current = state.favorites.filter { $0.title.kind == kind }
            for saved in current where !pickedIDs.contains(saved.id) {
                changes.append(.favorite(saved.id, added: false, at: date))
            }
            let currentIDs = Set(current.map(\.id))
            for title in picks where !currentIDs.contains(title.id) {
                changes.append(.favorite(title.id, added: true, at: date))
            }
            state.$favorites.withLock { favorites in
                favorites.removeAll { $0.title.kind == kind && !pickedIDs.contains($0.id) }
                for title in picks.reversed() where favorites[id: title.id] == nil {
                    favorites.insert(SavedTitle(title: title, addedAt: date), at: 0)
                }
            }
        }
        let savedTaste = taste
        state.$tasteProfile.withLock { $0 = savedTaste }

        if !account.onboardingCompleted { account.onboardingCompleted = true }
        let finishedAccount = account
        let favoriteChanges = changes
        return .run { [accountClient, librarySync] send in
            do {
                try await accountClient.saveTaste(finishedAccount, savedTaste)
                let saved = try await accountClient.save(finishedAccount)
                for change in favoriteChanges { await librarySync.record(change) }
                await send(.finished(saved))
            } catch let error as AccountError {
                await send(.saveFailed(error))
            } catch {
                await send(.saveFailed(.storage("Couldn't save your preferences. Try again.")))
            }
        }
    }

    // MARK: Catalog

    private func search(_ state: inout State) -> Effect<Action> {
        let query = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scope = state.step.searchScope, query.count >= 2 else {
            state.isSearching = false
            state.titleResults = []
            state.personResults = []
            state.searchMessage = nil
            return .cancel(id: CancelID.search)
        }
        state.isSearching = true
        let raw = state.query
        let role = state.step
        return .run { [catalogClient, clock] send in
            try await clock.sleep(for: .milliseconds(350))
            do {
                let page = try await catalogClient.search(SearchQuery(text: query, scope: scope, year: nil), 1)
                if scope == .people {
                    var people = page.items.compactMap { hit -> PersonSummary? in
                        if case let .person(person) = hit { return person }
                        return nil
                    }
                    // Directors first on the directors step, actors first on the actors step.
                    let department = role == .directors ? "Directing" : "Acting"
                    people.sort { ($0.department == department ? 0 : 1) < ($1.department == department ? 0 : 1) }
                    await send(.personResultsLoaded(raw, people))
                } else {
                    let titles = page.items.compactMap { hit -> Title? in
                        if case let .title(title) = hit { return title }
                        return nil
                    }
                    await send(.titleResultsLoaded(raw, titles))
                }
            } catch {
                await send(.searchFailed(raw, userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.search, cancelInFlight: true)
    }

    /// Popular films and this week's most-watched series to pick from before searching (TMDB's popular
    /// series are mostly daily news, talk shows and soaps); for people, the cast and directors of the
    /// movies and shows already picked.
    private func loadSuggestions(_ state: State) -> Effect<Action> {
        let step = state.step
        switch step {
        case .movies, .shows:
            let query: CatalogQuery = step == .movies ? .popular(.movie) : .trending(.series)
            return .run { [catalogClient] send in
                let page = try? await catalogClient.list(query, 1)
                let titles = (page?.items ?? []).filter { $0.artwork.poster != nil }
                await send(.suggestedTitlesLoaded(step, Array(titles.prefix(18))))
            }
            .cancellable(id: CancelID.suggestions, cancelInFlight: true)
        case .actors, .directors:
            let picks = Array((state.movies + state.shows).prefix(6))
            guard !picks.isEmpty else { return .none }
            return .run { [catalogClient] send in
                let details = await withTaskGroup(of: (Int, TitleDetails?).self) { group in
                    for (index, title) in picks.enumerated() {
                        group.addTask { (index, try? await catalogClient.details(title.id)) }
                    }
                    var found: [(Int, TitleDetails)] = []
                    for await (index, detail) in group { if let detail { found.append((index, detail)) } }
                    return found.sorted { $0.0 < $1.0 }.map(\.1)
                }
                var seen = Set<PersonID>()
                let people: [PersonSummary] = details.flatMap { detail -> [PersonSummary] in
                    if step == .actors { return detail.cast.prefix(4).map(\.person) }
                    return detail.crew.filter { $0.job == "Director" }.map(\.person) + detail.creators
                }
                .filter { seen.insert($0.id).inserted }
                await send(.suggestedPeopleLoaded(step, Array(people.prefix(18))))
            }
            .cancellable(id: CancelID.suggestions, cancelInFlight: true)
        case .profile, .genres, .preferences:
            return .none
        }
    }
}
