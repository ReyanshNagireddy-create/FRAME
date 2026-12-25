import ComposableArchitecture
import Foundation

/// Blind Premiere: choose films by their story alone, then see what they were.
@Reducer
struct BlindPremiereFeature {
    static let sessionLength = 5

    @ObservableState
    struct State: Equatable {
        enum Phase: Equatable {
            case loading
            case choosing
            case revealed
            case finished
            case failed(String)
        }

        var phase: Phase = .loading
        var cards: [BlindCard] = []
        var index = 0
        var before: BlindInterest?
        var after: BlindInterest?
        /// Answers saved this session.
        var answered = 0
        var insights: BlindInsights?
        var totalAnswers = 0
        /// The revealed film's trailer is confirmed to play on the cinema's 3D screen.
        var isCinemaAvailable = false
        @Presents var cinema: VirtualCinemaFeature.State?
        @Presents var trailerPlayer: TrailerPlayerFeature.State?
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @SharedReader(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @SharedReader(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @SharedReader(.viewingHistory) var viewingHistory: [ViewingEvent]
        @SharedReader(.tasteProfile) var tasteProfile: TasteProfile
        @SharedReader(.currentAccount) var account: Account?

        init() {}

        var profile: IntelligenceProfile { IntelligenceProfile(account: account) }
        var current: BlindCard? { cards.indices.contains(index) ? cards[index] : nil }
        var isSaved: Bool { current.map { watchlist[id: $0.id] != nil } ?? false }
    }

    enum Action {
        case task
        case cardsLoaded([BlindCard])
        case loadFailed(String)
        case retryTapped
        case interestChosen(BlindInterest)
        case afterChosen(BlindInterest)
        case watchlistTapped
        case cinemaChecked(MediaID, Bool)
        case cinemaTapped
        case trailerTapped
        case nextTapped
        case closeTapped
        case insightsLoaded(BlindInsights?, total: Int)
        case cinema(PresentationAction<VirtualCinemaFeature.Action>)
        case trailerPlayer(PresentationAction<TrailerPlayerFeature.Action>)
    }

    private enum CancelID { case cinemaCheck }

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.intelligenceClient) var intelligenceClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.cinemaCheck) var cinemaCheck
    @Dependency(\.withRandomNumberGenerator) var withRandomNumberGenerator
    @Dependency(\.date.now) var now
    @Dependency(\.uuid) var uuid
    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                // Only the first appearance loads; coming back from the cinema keeps the session.
                guard state.phase == .loading, state.cards.isEmpty else { return .none }
                return load(state)

            case .retryTapped:
                state.phase = .loading
                state.cards = []
                state.index = 0
                state.before = nil
                state.after = nil
                return load(state)

            case let .cardsLoaded(cards):
                state.cards = cards
                state.index = 0
                state.phase = cards.isEmpty ? .failed(Self.nothingNew) : .choosing
                return .none

            case let .loadFailed(message):
                state.phase = .failed(message)
                return .none

            case let .interestChosen(interest):
                guard state.phase == .choosing, let card = state.current else { return .none }
                state.before = interest
                state.after = interest
                state.phase = .revealed
                state.isCinemaAvailable = false
                guard !card.title.isSeries else { return .none }
                let film = CinemaFilm(title: card.title, details: card.details)
                return .run { [cinemaCheck] send in
                    await send(.cinemaChecked(film.id, await cinemaCheck.isAvailable(film)))
                }
                .cancellable(id: CancelID.cinemaCheck, cancelInFlight: true)

            case let .cinemaChecked(id, isAvailable):
                if state.phase == .revealed, state.current?.id == id { state.isCinemaAvailable = isAvailable }
                return .none

            case let .afterChosen(interest):
                guard state.phase == .revealed else { return .none }
                state.after = interest
                return .none

            case .watchlistTapped:
                guard state.phase == .revealed, let card = state.current else { return .none }
                let added = state.$watchlist.toggle(card.title, now: now)
                let change = LibraryChange.watchlist(card.id, added: added, at: now)
                return .run { [librarySync] _ in await librarySync.record(change) }

            case .cinemaTapped:
                // Only after the reveal: the cinema shows the title.
                guard state.phase == .revealed, state.isCinemaAvailable, let card = state.current else { return .none }
                state.cinema = VirtualCinemaFeature.State(film: CinemaFilm(title: card.title, details: card.details))
                return .none

            case .trailerTapped:
                guard state.phase == .revealed, let card = state.current,
                      let trailers = card.details?.trailers, let first = trailers.first else { return .none }
                state.trailerPlayer = TrailerPlayerFeature.State(filmName: card.title.name, trailers: trailers, selectedID: first.id)
                return .none

            case .nextTapped:
                guard state.phase == .revealed, let save = saveAnswer(&state) else { return .none }
                if state.index + 1 < state.cards.count {
                    state.index += 1
                    state.before = nil
                    state.after = nil
                    state.phase = .choosing
                    return save
                }
                state.phase = .finished
                let profile = state.profile
                let favoriteGenres = state.tasteProfile.favoriteGenres
                return .concatenate(save, .run { [intelligenceClient] send in
                    let all = await intelligenceClient.blindResponses(profile)
                    await send(.insightsLoaded(BlindPremiereService.insights(all, favoriteGenres: favoriteGenres), total: all.count))
                })

            case .closeTapped:
                let save = state.phase == .revealed ? saveAnswer(&state) : nil
                return .concatenate(save ?? .none, .run { [dismiss] _ in await dismiss() })

            case let .insightsLoaded(insights, total):
                state.insights = insights
                state.totalAnswers = total
                return .none

            case .cinema(.dismiss):
                // A trailer that opened earlier but wouldn't play: the cinema isn't offered again.
                if state.cinema?.unavailableIssue != nil { state.isCinemaAvailable = false }
                return .none

            case .cinema, .trailerPlayer:
                return .none
            }
        }
        .ifLet(\.$cinema, action: \.cinema) { VirtualCinemaFeature() }
        .ifLet(\.$trailerPlayer, action: \.trailerPlayer) { TrailerPlayerFeature() }
    }

    static let nothingNew = "FRAME couldn't find films you haven't seen yet. Try again later."

    /// Records the current card's before-and-after answer.
    private func saveAnswer(_ state: inout State) -> Effect<Action>? {
        guard let card = state.current, let before = state.before else { return nil }
        let response = BlindPremiereResponse(id: uuid(), title: TitleSnapshot(card.title), before: before, after: state.after ?? before, createdAt: now)
        state.answered += 1
        let profile = state.profile
        return .run { [intelligenceClient] _ in try? await intelligenceClient.saveBlindResponse(response, profile) }
    }

    private func load(_ state: State) -> Effect<Action> {
        let known = Set(state.favorites.ids).union(state.watchlist.ids).union(state.ratings.ids).union(state.viewingHistory.map(\.title.id))
        let favoriteGenres = state.tasteProfile.favoriteGenres
        let profile = state.profile
        let now = now
        return .run { [catalogClient, intelligenceClient, withRandomNumberGenerator] send in
            let answered = await intelligenceClient.blindResponses(profile)
            // A later page each time, so sessions keep finding new films.
            let page = 1 + (answered.count / 10) % 5
            let (familiar, unfamiliar) = withRandomNumberGenerator { generator in
                Self.queries(favoriteGenres: favoriteGenres, using: &generator)
            }
            do {
                async let familiarPool = Self.titles(for: familiar, page: page, catalog: catalogClient)
                async let unfamiliarPool = Self.titles(for: unfamiliar, page: page, catalog: catalogClient)
                let pools = try await [familiarPool, unfamiliarPool]
                let excluded = known.union(answered.map(\.title.id))
                let picks = withRandomNumberGenerator { generator in
                    BlindPremiereService.pick(from: pools, excluding: excluded, count: Self.sessionLength, using: &generator)
                }
                guard !picks.isEmpty else {
                    await send(.loadFailed(Self.nothingNew))
                    return
                }
                // Details carry the content rating; a card without them says the rating isn't listed.
                let cards = await withTaskGroup(of: (Int, BlindCard).self) { group in
                    for (index, pick) in picks.enumerated() {
                        group.addTask {
                            let details = try? await catalogClient.details(pick.id)
                            return (index, BlindPremiereService.card(for: pick, details: details, now: now))
                        }
                    }
                    var cards: [(Int, BlindCard)] = []
                    for await card in group { cards.append(card) }
                    return cards.sorted { $0.0 < $1.0 }.map(\.1)
                }
                await send(.cardsLoaded(cards))
            } catch {
                await send(.loadFailed("The film catalog didn't respond. Check your connection and try again."))
            }
        }
    }

    /// Lists for your favorite genres, and for two genres outside them.
    static func queries(favoriteGenres: [Genre], using generator: inout some RandomNumberGenerator) -> (familiar: [CatalogQuery], unfamiliar: [CatalogQuery]) {
        let candidates: [Genre] = [
            .drama, .comedy, .thriller, .scienceFiction, .horror, .romance, .mystery, .crime, .adventure,
            .animation, .documentary, .fantasy, .history, .war, .western, .music, .family, .action,
        ]
        let outside = candidates.filter { !favoriteGenres.contains($0) }.shuffled(using: &generator).prefix(2)
        let familiar: [CatalogQuery] = favoriteGenres.isEmpty
            ? [.popular(.movie)]
            : favoriteGenres.shuffled(using: &generator).prefix(2).map { .genres([$0], .movie) }
        let unfamiliar: [CatalogQuery] = outside.isEmpty ? [.topRated(.movie)] : outside.map { .genres([$0], .movie) }
        return (familiar, unfamiliar)
    }

    /// Every title from the lists that answered; fails only if none did.
    static func titles(for queries: [CatalogQuery], page: Int, catalog: CatalogClient) async throws -> [Title] {
        var titles: [Title] = []
        var lastError: Error?
        for query in queries {
            do {
                titles += try await catalog.list(query, page).items
            } catch {
                lastError = error
            }
        }
        if titles.isEmpty, let lastError { throw lastError }
        return titles
    }
}
