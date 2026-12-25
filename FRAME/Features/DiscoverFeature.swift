import ComposableArchitecture
import Foundation

@Reducer
struct DiscoverFeature {
    @ObservableState
    struct State: Equatable {
        var feed: DiscoverFeed?
        /// All titles, films only or series only.
        var filter: DiscoverFilter = .all
        /// Feeds already built for other filters, so switching back is instant.
        var cachedFeeds: [DiscoverFilter: DiscoverFeed] = [:]
        /// Rows currently loading their next page.
        var loadingRows: Set<DiscoverSection.ID> = []
        var isLoading = false
        var errorMessage: String?
        /// Filters whose feed includes saved copies, because the catalog couldn't be reached.
        var savedCopyFilters: Set<DiscoverFilter> = []
        /// The feed on screen may be out of date.
        var isSavedCopy: Bool { feed != nil && savedCopyFilters.contains(filter) }
        var path = StackState<CatalogPath.State>()
        @Presents var blindPremiere: BlindPremiereFeature.State?
        /// Films whose official trailer plays on the virtual cinema's 3D screen.
        var cinemaCollection: [Title] = []
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @Shared(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @Shared(.tasteProfile) var tasteProfile: TasteProfile

        func isSaved(_ title: Title) -> Bool {
            watchlist[id: title.id] != nil
        }

        /// What personal rows depend on; Discover reloads when it changes.
        var personalization: Personalization {
            Personalization(taste: tasteProfile, favorites: favorites.map(\.id))
        }
    }

    struct Personalization: Equatable {
        var taste: TasteProfile
        var favorites: [MediaID]
    }

    enum Action {
        case task
        case retryButtonTapped
        case refreshPulled
        /// The catalog can be asked again: fills in a feed that couldn't load or is out of date.
        case connectionRestored
        /// The viewer's taste or favorites changed (onboarding, editing, signing in or out).
        case personalizationChanged
        case feedLoaded(DiscoverFeed, DiscoverFilter, isSavedCopy: Bool)
        case feedFailed(String)
        case filterTapped(DiscoverFilter)
        case categoryTapped(Genre)
        case rowEndReached(DiscoverSection.ID)
        case rowPageLoaded(DiscoverSection.ID, DiscoverFilter, MorePage)
        case rowPageFailed(DiscoverSection.ID)
        case recommendationTapped(Recommendation, transitionID: String)
        case seeAllTapped(DiscoverSection)
        case watchlistButtonTapped(Title)
        case blindPremiereTapped
        case blindPremiere(PresentationAction<BlindPremiereFeature.Action>)
        /// Loads the Cinema Collection: what's on the device at once, then rebuilt if it's stale.
        case cinemaCollectionTask
        case cinemaCollectionLoaded([Title])
        case path(StackActionOf<CatalogPath>)
    }

    private enum CancelID: Hashable {
        case load
        case cinemaCollection
        case row(DiscoverSection.ID)
    }

    @Dependency(\.recommendationClient) var recommendationClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.cinemaCollection) var cinemaCollection
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                guard state.feed == nil, !state.isLoading else { return .none }
                return load(&state)

            case .retryButtonTapped:
                return load(&state)

            case .refreshPulled:
                state.cachedFeeds = [:]
                return load(&state)

            case .personalizationChanged:
                // Cached feeds were built for the old taste; the current one is replaced when the
                // new feed arrives, so the screen never goes blank.
                state.cachedFeeds = [:]
                return load(&state)

            case let .feedLoaded(feed, filter, isSavedCopy):
                state.cachedFeeds[filter] = feed
                if isSavedCopy { state.savedCopyFilters.insert(filter) } else { state.savedCopyFilters.remove(filter) }
                guard filter == state.filter else { return .none }
                state.isLoading = false
                state.errorMessage = nil
                state.feed = feed
                state.loadingRows = []
                return .none

            case let .filterTapped(filter):
                guard filter != state.filter else { return .none }
                if let feed = state.feed { state.cachedFeeds[state.filter] = feed }
                state.filter = filter
                state.loadingRows = []
                if let cached = state.cachedFeeds[filter] {
                    state.feed = cached
                    state.errorMessage = nil
                    return .cancel(id: CancelID.load)
                }
                state.feed = nil
                return load(&state)

            case let .categoryTapped(genre):
                let kind: Title.Kind = state.filter == .series ? .series : .movie
                let noun = kind == .series ? "series" : "films"
                state.path.append(.collection(
                    genre.displayName,
                    .genres([genre], kind),
                    subtitle: "The most popular \(genre.displayName.lowercased()) \(noun) on TMDB."
                ))
                return .none

            case let .rowEndReached(id):
                guard let section = state.feed?.sections.first(where: { $0.id == id }),
                      section.nextPage != nil, !state.loadingRows.contains(id)
                else { return .none }
                state.loadingRows.insert(id)
                let profile = state.tasteProfile
                let filter = state.filter
                return .run { [recommendationClient] send in
                    do {
                        let page = try await recommendationClient.moreForSection(section, profile)
                        await send(.rowPageLoaded(id, filter, page))
                    } catch {
                        await send(.rowPageFailed(id))
                    }
                }
                .cancellable(id: CancelID.row(id), cancelInFlight: true)

            case let .rowPageLoaded(id, filter, page):
                state.loadingRows.remove(id)
                guard filter == state.filter, var feed = state.feed,
                      let index = feed.sections.firstIndex(where: { $0.id == id })
                else { return .none }
                let shown = Set(feed.sections[index].items.map(\.id))
                feed.sections[index].items += page.items.filter { !shown.contains($0.id) }
                feed.sections[index].nextPage = page.nextPage
                state.feed = feed
                state.cachedFeeds[filter] = feed
                return .none

            case let .rowPageFailed(id):
                // The row keeps what it has; scrolling to its end again retries.
                state.loadingRows.remove(id)
                return .none

            case let .feedFailed(message):
                state.isLoading = false
                // Keep showing the last feed if a refresh fails.
                if state.feed == nil { state.errorMessage = message }
                return .none

            case let .recommendationTapped(recommendation, transitionID):
                state.path.append(
                    .title(
                        TitleDetailFeature.State(
                            title: recommendation.title,
                            recommendation: recommendation,
                            transitionID: transitionID
                        )
                    )
                )
                return .none

            case let .seeAllTapped(section):
                guard let query = section.query else { return .none }
                state.path.append(.collection(section.title, query, subtitle: section.reason))
                return .none

            case let .watchlistButtonTapped(title):
                let added = state.$watchlist.toggle(title, now: now)
                let change = LibraryChange.watchlist(title.id, added: added, at: now)
                return .run { [librarySync] _ in await librarySync.record(change) }

            case .cinemaCollectionTask:
                return .run { [cinemaCollection] send in
                    await send(.cinemaCollectionLoaded(await cinemaCollection.cached()))
                    await send(.cinemaCollectionLoaded(await cinemaCollection.refresh()))
                }
                .cancellable(id: CancelID.cinemaCollection, cancelInFlight: true)

            case let .cinemaCollectionLoaded(titles):
                state.cinemaCollection = titles
                return .none

            case .blindPremiereTapped:
                state.blindPremiere = BlindPremiereFeature.State()
                return .none

            case .blindPremiere:
                return .none

            case .connectionRestored:
                for filter in state.savedCopyFilters where filter != state.filter { state.cachedFeeds[filter] = nil }
                // A load that began without a connection is started over.
                guard state.feed == nil || state.isSavedCopy || state.isLoading else { return .none }
                return load(&state)

            case .path:
                return .none
            }
        }
        .forEach(\.path, action: \.path) { CatalogPath() }
        .ifLet(\.$blindPremiere, action: \.blindPremiere) { BlindPremiereFeature() }
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        state.errorMessage = nil
        let profile = state.tasteProfile
        let favorites = state.favorites.map(\.title)
        let filter = state.filter
        return .run { [recommendationClient] send in
            do {
                let (feed, isSavedCopy) = try await SavedCopies.tracking {
                    try await recommendationClient.discoverFeed(profile, favorites, filter)
                }
                await send(.feedLoaded(feed, filter, isSavedCopy: isSavedCopy))
            } catch is CancellationError {
                return
            } catch {
                await send(.feedFailed(userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
