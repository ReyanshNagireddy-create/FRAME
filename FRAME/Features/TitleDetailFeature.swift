import ComposableArchitecture
import Foundation

/// A single film or series. Opens with the summary the viewer tapped, then loads full details
/// (credits, trailers, seasons, related titles) from the catalog.
@Reducer
struct TitleDetailFeature {
    @ObservableState
    struct State: Equatable {
        var title: Title
        var details: TitleDetails?
        /// Present when opened from a recommendation, so the page can explain the pick.
        var recommendation: Recommendation?
        /// Matched-transition source id when opened from a card.
        var transitionID: String?
        var isLoading = false
        var errorMessage: String?
        /// Films only: the regional theatrical opening, when it's recent or still to come.
        var theatricalStatus: TheatricalStatus = .unlisted
        /// Films only: the virtual cinema, opened from the page.
        @Presents var cinema: VirtualCinemaFeature.State?
        /// Films only: an official trailer is confirmed to play on the cinema's 3D screen.
        var isCinemaAvailable = false
        /// Aftertaste's questions, offered after marking a film watched.
        @Presents var aftertaste: AftertasteFeature.State?
        /// The in-app trailer player.
        @Presents var trailerPlayer: TrailerPlayerFeature.State?
        /// FRAME's prediction for this title, sealed until the viewer rates it.
        var prediction: PredictionRecord?
        @SharedReader(.currentAccount) var account: Account?
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @Shared(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @Shared(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @Shared(.viewingHistory) var viewingHistory: [ViewingEvent]

        var isSaved: Bool { watchlist[id: title.id] != nil }
        var isFavorite: Bool { favorites[id: title.id] != nil }
        var personalRating: Int? { ratings[id: title.id]?.value }

        /// A prediction exists but stays hidden until the viewer rates the title.
        var isPredictionSealed: Bool { prediction != nil && personalRating == nil }

        /// The prediction with the viewer's rating, once they've rated after it was made.
        var revealedPrediction: PredictionRecord? {
            guard let prediction else { return nil }
            return PredictionEvaluator.reconcile([prediction], ratings: ratings[id: title.id].map { [$0] } ?? []).first { $0.actual != nil }
        }
        var lastWatched: Date? {
            viewingHistory.filter { $0.title.id == title.id && $0.season == nil }.map(\.watchedAt).max()
        }

        init(title: Title, recommendation: Recommendation? = nil, transitionID: String? = nil) {
            self.title = title
            self.recommendation = recommendation
            self.transitionID = transitionID
        }
    }

    enum Action {
        case task
        case retryButtonTapped
        /// The page appeared: find out whether the cinema can show this film.
        case cinemaCheckTask
        case cinemaChecked(Bool)
        case detailsLoaded(TitleDetails)
        case detailsFailed(String)
        case watchlistButtonTapped
        case favoriteButtonTapped
        case ratingSelected(Int?)
        case markWatchedButtonTapped
        case cinemaButtonTapped
        case cinema(PresentationAction<VirtualCinemaFeature.Action>)
        case predictionLoaded(PredictionRecord)
        case aftertaste(PresentationAction<AftertasteFeature.Action>)
        case playTrailerTapped
        case trailerTapped(Trailer.ID)
        case trailerPlayer(PresentationAction<TrailerPlayerFeature.Action>)
    }

    private enum CancelID { case load, availability }

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.date.now) var now
    @Dependency(\.uuid) var uuid
    @Dependency(\.calendar) var calendar
    @Dependency(\.intelligenceClient) var intelligenceClient
    @Dependency(\.cinemaCheck) var cinemaCheck
    @Dependency(\.cinemaCollection) var cinemaCollection

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                guard state.details == nil, !state.isLoading else { return .none }
                return load(&state)

            case .retryButtonTapped:
                return load(&state)

            case .cinemaCheckTask:
                guard !state.title.isSeries, !state.isCinemaAvailable else { return .none }
                let film = CinemaFilm(title: state.title, details: state.details)
                return .run { [cinemaCheck] send in
                    await send(.cinemaChecked(await cinemaCheck.isAvailable(film)))
                }
                .cancellable(id: CancelID.availability, cancelInFlight: true)

            case let .cinemaChecked(isAvailable):
                state.isCinemaAvailable = isAvailable
                guard isAvailable else { return .none }
                let title = state.title
                return .run { [cinemaCollection] _ in await cinemaCollection.record(title) }

            case let .detailsLoaded(details):
                state.isLoading = false
                state.details = details
                state.title = details.title
                if !details.title.isSeries {
                    state.theatricalStatus = .status(for: details.theatricalRelease?.date, now: now, calendar: calendar)
                }
                // Keep saved copies current with the catalog.
                state.$watchlist.refresh(details.title, now: now)
                state.$favorites.refresh(details.title, now: now)
                return predict(state, details: details)

            case let .detailsFailed(message):
                state.isLoading = false
                state.errorMessage = message
                return .none

            case .watchlistButtonTapped:
                let added = state.$watchlist.toggle(state.title, now: now)
                return record(.watchlist(state.title.id, added: added, at: now))

            case .favoriteButtonTapped:
                let added = state.$favorites.toggle(state.title, now: now)
                return record(.favorite(state.title.id, added: added, at: now))

            case let .ratingSelected(value):
                let title = state.title
                let date = now
                state.$ratings.withLock { ratings in
                    if let value, PersonalRating.range.contains(value) {
                        ratings[id: title.id] = PersonalRating(title: title, value: value, ratedAt: date)
                    } else {
                        ratings.remove(id: title.id)
                    }
                }
                return record(.rating(title.id, value: value, at: date))

            case .markWatchedButtonTapped:
                let event = ViewingEvent(id: uuid(), title: state.title, watchedAt: now)
                state.$viewingHistory.withLock { $0.insert(event, at: 0) }
                if !state.title.isSeries {
                    state.aftertaste = AftertasteFeature.State(mode: .initial(state.title, watchedAt: now))
                }
                return record(.watched(state.title.id, at: now, season: nil, episode: nil))

            case .cinemaButtonTapped:
                guard state.isCinemaAvailable else { return .none }
                state.cinema = VirtualCinemaFeature.State(film: CinemaFilm(title: state.title, details: state.details))
                return .none

            case .cinema(.dismiss):
                // A trailer that opened earlier but wouldn't play: checked again before it's offered.
                guard state.cinema?.unavailableIssue != nil else { return .none }
                state.isCinemaAvailable = false
                return .send(.cinemaCheckTask)

            case .cinema:
                return .none

            case let .predictionLoaded(record):
                state.prediction = record
                return .none

            case .aftertaste:
                return .none

            case .playTrailerTapped:
                // The best trailer comes first (official English trailers, then official teasers).
                if let best = state.details?.trailers.first { presentTrailer(best.id, in: &state) }
                return .none

            case let .trailerTapped(id):
                presentTrailer(id, in: &state)
                return .none

            case .trailerPlayer:
                return .none
            }
        }
        .ifLet(\.$cinema, action: \.cinema) { VirtualCinemaFeature() }
        .ifLet(\.$aftertaste, action: \.aftertaste) { AftertasteFeature() }
        .ifLet(\.$trailerPlayer, action: \.trailerPlayer) { TrailerPlayerFeature() }
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        state.errorMessage = nil
        let id = state.title.id
        return .run { [catalogClient] send in
            do {
                await send(.detailsLoaded(try await catalogClient.details(id)))
            } catch is CancellationError {
                return
            } catch {
                await send(.detailsFailed(userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    private func presentTrailer(_ id: Trailer.ID, in state: inout State) {
        guard let trailers = state.details?.trailers, trailers.contains(where: { $0.id == id }) else { return }
        state.trailerPlayer = TrailerPlayerFeature.State(filmName: state.title.name, trailers: trailers, selectedID: id)
    }

    /// Loads FRAME's prediction for this title, or makes one if the viewer hasn't rated or watched
    /// it yet. Only once the viewer has rated enough titles for the models to learn from.
    private func predict(_ state: State, details: TitleDetails) -> Effect<Action> {
        guard state.ratings.count >= PredictionEngine.minimumRatings else { return .none }
        let id = state.title.id
        let isNew = state.ratings[id: id] == nil && !state.viewingHistory.contains { $0.title.id == id }
        let profile = IntelligenceProfile(account: state.account)
        let ratings = Array(state.ratings)
        let favorites = Array(state.favorites)
        let history = state.viewingHistory
        let watchlist = Array(state.watchlist)
        let title = state.title
        @SharedReader(.tasteProfile) var tasteProfile
        let taste = tasteProfile
        let now = now
        return .run { [intelligenceClient] send in
            if let existing = await intelligenceClient.predictions(profile).first(where: { $0.id == id }) {
                await send(.predictionLoaded(existing))
                return
            }
            // A prediction after watching or rating would only be a guess at the answer.
            guard isNew else { return }
            let target = MovieTraitService.traits(for: details.title, details: details, now: now)
            try? await intelligenceClient.storeTraits([target], profile)
            let feedback = await intelligenceClient.events(profile)
            let cached = await intelligenceClient.traits(profile, now)
            guard let record = PredictionEngine.makePrediction(
                for: title, details: details, ratings: ratings, favorites: favorites, history: history,
                watchlist: watchlist, profile: taste, feedback: feedback, cachedTraits: cached, now: now
            ) else { return }
            try? await intelligenceClient.savePrediction(record, profile)
            await send(.predictionLoaded(record))
        }
    }

    private func record(_ change: LibraryChange) -> Effect<Action> {
        .run { [librarySync] _ in await librarySync.record(change) }
    }
}
