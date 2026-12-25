import ComposableArchitecture
import Foundation

@Reducer
struct WatchlistFeature {
    @ObservableState
    struct State: Equatable {
        var filter: MediaFilter = .all
        @Shared(.watchlist) var items: IdentifiedArrayOf<SavedTitle>

        var visibleItems: [SavedTitle] {
            items.filter { filter.includes($0.title) }
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case task
        case refreshed(Title)
        case removeButtonTapped(SavedTitle.ID)
        case exploreButtonTapped
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case exploreDiscover
        }
    }

    /// How many stale summaries to refresh per visit, so a long watchlist doesn't flood the catalog.
    static let refreshBatchSize = 8

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                // Re-fetch saved summaries older than the refresh interval.
                let stale = state.items.filter { $0.isStale(now: now) }.prefix(Self.refreshBatchSize).map(\.id)
                guard !stale.isEmpty else { return .none }
                return .run { [catalogClient] send in
                    for id in stale {
                        if let details = try? await catalogClient.details(id) {
                            await send(.refreshed(details.title))
                        }
                    }
                }

            case let .refreshed(title):
                state.$items.refresh(title, now: now)
                return .none

            case let .removeButtonTapped(id):
                _ = state.$items.withLock { $0.remove(id: id) }
                let change = LibraryChange.watchlist(id, added: false, at: now)
                return .run { [librarySync] _ in await librarySync.record(change) }

            case .exploreButtonTapped:
                return .send(.delegate(.exploreDiscover))

            case .delegate:
                return .none
            }
        }
    }
}
