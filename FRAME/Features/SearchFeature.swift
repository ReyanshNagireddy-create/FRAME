import ComposableArchitecture
import Foundation

/// Live catalog search.
///
/// Typing is debounced, each new query cancels the one in flight, and the previous results stay
/// on screen (dimmed by a spinner in the field) until the new ones arrive, so the list never
/// blanks between keystrokes. Responses for a query the viewer has since changed are dropped.
/// Results page in as the viewer scrolls; the transport caches recent responses.
@Reducer
struct SearchFeature {
    @ObservableState
    struct State: Equatable {
        var query = ""
        var searchScope: SearchScope = .all
        var hits: IdentifiedArrayOf<SearchHit> = []
        /// What the current `hits` are for.
        var resultsQuery: SearchQuery?
        var page = 0
        var totalPages = 0
        var totalResults = 0
        var isSearching = false
        var isLoadingMore = false
        var errorMessage: String?
        var recentSearches: [String] = []
        /// Today's trending titles, shown before the viewer types.
        var trending: [Title] = []
        /// Popular films and series, shown before the viewer types.
        var popularMovies: [Title] = []
        var popularSeries: [Title] = []
        /// Those lists may be out of date: the catalog couldn't be reached.
        var isSavedCopy = false
        var path = StackState<CatalogPath.State>()

        var hasQuery: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
        var isOffline: Bool { errorMessage == BackendError.offline.message }
        var canLoadMore: Bool { page < totalPages && !isLoadingMore && !isSearching }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case task
        case browseLoaded(trending: [Title], movies: [Title], series: [Title], isSavedCopy: Bool)
        case searchResponse(SearchQuery, page: Int, Result<Page<SearchHit>, Error>)
        case hitAppeared(SearchHit.ID)
        case submitted
        case suggestionTapped(String)
        case clearRecentsButtonTapped
        case hitTapped(SearchHit)
        case trendingTapped(Title)
        case genreTapped(Genre)
        case retryButtonTapped
        /// The catalog can be asked again: fills in what couldn't load or is out of date.
        case connectionRestored
        /// A new day: trending titles have changed.
        case refreshBrowse
        case path(StackActionOf<CatalogPath>)
    }

    private enum CancelID {
        case browse
        case search
        case more
    }

    static let maxRecentSearches = 6
    static let debounce: Duration = .milliseconds(250)

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.continuousClock) var clock
    @Dependency(\.calendar) var calendar
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.query), .binding(\.searchScope):
                return search(&state)

            case .binding:
                return .none

            case .task:
                guard state.trending.isEmpty, state.popularMovies.isEmpty else { return .none }
                return loadBrowse()

            case .refreshBrowse:
                return loadBrowse()

            case let .browseLoaded(trending, movies, series, isSavedCopy):
                state.isSavedCopy = isSavedCopy
                // A list that didn't load keeps what's on screen.
                if !trending.isEmpty { state.trending = trending }
                if !movies.isEmpty { state.popularMovies = movies }
                if !series.isEmpty { state.popularSeries = series }
                return .none

            case let .searchResponse(query, page, result):
                // Drop responses for a query the viewer has since changed.
                guard query == currentQuery(state) else { return .none }
                switch result {
                case let .success(response):
                    state.errorMessage = nil
                    if page == 1 {
                        state.hits = IdentifiedArray(response.items, uniquingIDsWith: { first, _ in first })
                    } else {
                        for hit in response.items where state.hits[id: hit.id] == nil {
                            state.hits.append(hit)
                        }
                    }
                    state.resultsQuery = query
                    state.page = response.page
                    state.totalPages = response.totalPages
                    state.totalResults = response.totalResults
                case let .failure(error):
                    if page == 1 {
                        state.errorMessage = userMessage(for: error)
                        // Results for another search would be wrong under this one.
                        if state.resultsQuery != query {
                            state.hits = []
                            state.resultsQuery = nil
                            state.totalResults = 0
                        }
                    }
                }
                state.isSearching = false
                state.isLoadingMore = false
                return .none

            case let .hitAppeared(id):
                guard state.canLoadMore,
                      let index = state.hits.index(id: id),
                      index >= state.hits.count - 5
                else { return .none }
                state.isLoadingMore = true
                let query = currentQuery(state)
                let next = state.page + 1
                return .run { [catalogClient] send in
                    do {
                        await send(.searchResponse(query, page: next, .success(try await catalogClient.search(query, next))))
                    } catch is CancellationError {
                        return
                    } catch {
                        await send(.searchResponse(query, page: next, .failure(error)))
                    }
                }
                .cancellable(id: CancelID.more, cancelInFlight: true)

            case .submitted:
                rememberQuery(&state)
                return .none

            case let .suggestionTapped(suggestion):
                state.query = suggestion
                rememberQuery(&state)
                return search(&state, debounce: false)

            case .clearRecentsButtonTapped:
                state.recentSearches = []
                return .none

            case let .hitTapped(hit):
                rememberQuery(&state)
                switch hit {
                case let .title(title): state.path.append(.title(title))
                case let .person(person): state.path.append(.person(person))
                }
                return .none

            case let .trendingTapped(title):
                state.path.append(.title(title))
                return .none

            case let .genreTapped(genre):
                state.path.append(.collection(genre.displayName, .genres([genre], .movie), subtitle: "Popular \(genre.displayName.lowercased()) films."))
                return .none

            case .retryButtonTapped:
                return search(&state, debounce: false)

            case .connectionRestored:
                return .merge(
                    state.isSavedCopy || (state.trending.isEmpty && state.popularMovies.isEmpty) ? loadBrowse() : .none,
                    state.hasQuery && state.errorMessage != nil ? search(&state, debounce: false) : .none
                )

            case .path:
                return .none
            }
        }
        .forEach(\.path, action: \.path) { CatalogPath() }
    }

    private func loadBrowse() -> Effect<Action> {
        .run { [catalogClient] send in
            let (lists, isSavedCopy) = await SavedCopies.tracking {
                async let trending = try? await catalogClient.list(.trendingToday(nil), 1).items
                async let movies = try? await catalogClient.list(.popular(.movie), 1).items
                async let series = try? await catalogClient.list(.popular(.series), 1).items
                return await (trending, movies, series)
            }
            let withPosters: ([Title]?) -> [Title] = { ($0 ?? []).filter { $0.artwork.poster != nil } }
            await send(.browseLoaded(
                trending: Array(withPosters(lists.0).prefix(8)),
                movies: Array(withPosters(lists.1).prefix(16)),
                series: Array(withPosters(lists.2).prefix(16)),
                isSavedCopy: isSavedCopy
            ))
        }
        .cancellable(id: CancelID.browse, cancelInFlight: true)
    }

    private func currentQuery(_ state: State) -> SearchQuery {
        SearchQuery.parse(state.query, scope: state.searchScope, currentYear: calendar.component(.year, from: now))
    }

    private func search(_ state: inout State, debounce: Bool = true) -> Effect<Action> {
        guard state.hasQuery else {
            state.hits = []
            state.resultsQuery = nil
            state.page = 0
            state.totalPages = 0
            state.totalResults = 0
            state.isSearching = false
            state.isLoadingMore = false
            state.errorMessage = nil
            return .merge(.cancel(id: CancelID.search), .cancel(id: CancelID.more))
        }
        state.isSearching = true
        state.isLoadingMore = false
        let query = currentQuery(state)
        return .merge(
            .cancel(id: CancelID.more),
            .run { [catalogClient, clock] send in
                if debounce {
                    try await clock.sleep(for: Self.debounce)
                }
                do {
                    await send(.searchResponse(query, page: 1, .success(try await catalogClient.search(query, 1))))
                } catch is CancellationError {
                    return
                } catch {
                    await send(.searchResponse(query, page: 1, .failure(error)))
                }
            }
            .cancellable(id: CancelID.search, cancelInFlight: true)
        )
    }

    private func rememberQuery(_ state: inout State) {
        let query = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        state.recentSearches.removeAll { $0.localizedCaseInsensitiveCompare(query) == .orderedSame }
        state.recentSearches.insert(query, at: 0)
        state.recentSearches = Array(state.recentSearches.prefix(Self.maxRecentSearches))
    }
}
