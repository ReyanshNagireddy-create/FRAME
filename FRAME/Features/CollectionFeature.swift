import ComposableArchitecture
import Foundation

/// A full, paginated list behind a row or a browse tile ("See all", a genre, a director's films).
@Reducer
struct CollectionFeature {
    @ObservableState
    struct State: Equatable {
        let title: String
        var subtitle: String?
        let query: CatalogQuery
        var items: IdentifiedArrayOf<Title> = []
        var page = 0
        var totalPages = 1
        var isLoading = false
        var errorMessage: String?

        var canLoadMore: Bool { page < totalPages && !isLoading && errorMessage == nil }

        init(title: String, subtitle: String? = nil, query: CatalogQuery) {
            self.title = title
            self.subtitle = subtitle
            self.query = query
        }
    }

    enum Action {
        case task
        case itemAppeared(Title.ID)
        case retryButtonTapped
        case pageLoaded(Page<Title>)
        case pageFailed(String)
    }

    private enum CancelID { case load }

    /// Start fetching the next page this many items before the end.
    static let prefetchDistance = 6

    @Dependency(\.catalogClient) var catalogClient

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                guard state.page == 0, !state.isLoading else { return .none }
                return loadNextPage(&state)

            case let .itemAppeared(id):
                guard state.canLoadMore,
                      let index = state.items.index(id: id),
                      index >= state.items.count - Self.prefetchDistance
                else { return .none }
                return loadNextPage(&state)

            case .retryButtonTapped:
                state.errorMessage = nil
                return loadNextPage(&state)

            case let .pageLoaded(page):
                state.isLoading = false
                state.page = page.page
                state.totalPages = page.totalPages
                for item in page.items where state.items[id: item.id] == nil {
                    state.items.append(item)
                }
                return .none

            case let .pageFailed(message):
                state.isLoading = false
                state.errorMessage = message
                return .none
            }
        }
    }

    private func loadNextPage(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        let query = state.query
        let next = state.page + 1
        return .run { [catalogClient] send in
            do {
                await send(.pageLoaded(try await catalogClient.list(query, next)))
            } catch is CancellationError {
                return
            } catch {
                await send(.pageFailed(userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.load)
    }
}
