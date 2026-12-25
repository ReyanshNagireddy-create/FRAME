import ComposableArchitecture
import Foundation

@Reducer
struct ProfileFeature {
    @ObservableState
    struct State: Equatable {
        /// The account: signed in or out, onboarding and editing.
        var account = AccountFeature.State()
        var syncStatus: SyncStatus = .idle
        var path = StackState<CatalogPath.State>()
        @Shared(.tasteProfile) var tasteProfile: TasteProfile
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @Shared(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @Shared(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @Shared(.viewingHistory) var viewingHistory: [ViewingEvent]
        @Shared(.followedPeople) var followedPeople: IdentifiedArrayOf<FollowedPerson>

        var savedFilms: Int { watchlist.filter { $0.title.kind == .movie }.count }
        var savedSeries: Int { watchlist.filter { $0.title.kind == .series }.count }

        /// Titles the viewer marked as favorites: the heart on a title's page and onboarding picks.
        var favoriteTitles: [Title] { favorites.map(\.title) }
        var favoriteMovies: [Title] { favoriteTitles.filter { $0.kind == .movie } }
        var favoriteShows: [Title] { favoriteTitles.filter { $0.kind == .series } }
        var favoriteActors: [PersonSummary] { tasteProfile.favoritePeople.filter { $0.role == .actor }.map(\.person) }
        var favoriteDirectors: [PersonSummary] { tasteProfile.favoritePeople.filter { $0.role == .director }.map(\.person) }
    }

    enum Action {
        case task
        case account(AccountFeature.Action)
        case syncStatusUpdated(SyncStatus)
        case favoriteTapped(Title)
        case personTapped(PersonSummary)
        case intelligenceTapped
        case watchlistTapped
        case path(StackActionOf<CatalogPath>)
    }

    @Dependency(\.librarySync) var librarySync

    var body: some ReducerOf<Self> {
        Scope(state: \.account, action: \.account) { AccountFeature() }
        Reduce { state, action in
            switch action {
            case .task:
                return .run { [librarySync] send in
                    await send(.syncStatusUpdated(await librarySync.flush()))
                }

            case .account:
                return .none

            case let .syncStatusUpdated(status):
                state.syncStatus = status
                return .none

            case let .favoriteTapped(title):
                state.path.append(.title(title))
                return .none

            case let .personTapped(person):
                state.path.append(.person(person))
                return .none

            case .intelligenceTapped:
                state.path.append(.intelligence(IntelligenceHubFeature.State()))
                return .none

            case .watchlistTapped:
                state.path.append(.watchlist(WatchlistFeature.State()))
                return .none

            case .path:
                return .none
            }
        }
        .forEach(\.path, action: \.path) { CatalogPath() }
    }
}
