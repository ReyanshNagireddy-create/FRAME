import ComposableArchitecture
import Foundation

/// Root reducer: owns the five tabs and the selection between them.
@Reducer
struct AppFeature {
    @ObservableState
    struct State: Equatable {
        var selectedTab: AppTab = .discover
        var discover = DiscoverFeature.State()
        var upcoming = UpcomingFeature.State()
        var search = SearchFeature.State()
        var frillion = FrillionFeature.State()
        var profile = ProfileFeature.State()
        var isOffline = false
        /// Times the network came back; artwork that failed offline loads again when it changes.
        var reconnections = 0
        /// The day the catalog screens were last loaded for.
        var catalogDay: Date?
        /// Watched for new saves, to confirm them with a View action.
        @SharedReader(.watchlist) var savedTitles: IdentifiedArrayOf<SavedTitle>

        /// What the tab on screen has to say about its titles, if they may be out of date.
        var catalogNotice: CatalogNotice? {
            // Frillion's reel is on the device, so it plays without a connection.
            guard !isTabBarHidden, selectedTab != .frillion else { return nil }
            if isOffline { return .offline(hasSavedCatalog: discover.feed != nil) }
            let isOutOfDate = switch selectedTab {
            case .discover: discover.isSavedCopy && !discover.isLoading
            case .upcoming: upcoming.isSavedCopy && !upcoming.isLoading
            case .search: search.isSavedCopy && !search.hasQuery
            case .frillion, .profile: false
            }
            return isOutOfDate ? .unreachable : nil
        }

        /// The floating tab bar steps aside while a pushed page is showing.
        var isTabBarHidden: Bool {
            switch selectedTab {
            case .discover: !discover.path.isEmpty
            case .upcoming: !upcoming.path.isEmpty
            case .search: !search.path.isEmpty
            case .frillion: frillion.isImmersive
            case .profile: !profile.path.isEmpty
            }
        }
    }

    enum Action {
        case appLaunched
        /// Follows the network for as long as the app runs.
        case connectionTask
        case connectionChanged(Bool)
        /// The app came to the front.
        case becameActive
        /// A link that opened the app, such as a confirmation or password-reset email link.
        case openURL(URL)
        case tabSelected(AppTab)
        case discover(DiscoverFeature.Action)
        case upcoming(UpcomingFeature.Action)
        case search(SearchFeature.Action)
        case frillion(FrillionFeature.Action)
        case profile(ProfileFeature.Action)
        /// "View" on the confirmation after saving a title: Profile → My Library → Watchlist.
        case viewWatchlistTapped
    }

    private enum CancelID { case connection }

    @Dependency(\.connectivity) var connectivity
    @Dependency(\.date.now) var now
    @Dependency(\.calendar) var calendar

    var body: some ReducerOf<Self> {
        Scope(state: \.discover, action: \.discover) { DiscoverFeature() }
        Scope(state: \.upcoming, action: \.upcoming) { UpcomingFeature() }
        Scope(state: \.search, action: \.search) { SearchFeature() }
        Scope(state: \.frillion, action: \.frillion) { FrillionFeature() }
        Scope(state: \.profile, action: \.profile) { ProfileFeature() }

        Reduce { state, action in
            switch action {
            case .connectionTask:
                return .run { [connectivity] send in
                    for await isConnected in connectivity.updates() {
                        await send(.connectionChanged(isConnected))
                    }
                }
                .cancellable(id: CancelID.connection, cancelInFlight: true)

            case let .connectionChanged(isConnected):
                let isBack = state.isOffline && isConnected
                state.isOffline = !isConnected
                guard isBack else { return .none }
                state.reconnections += 1
                return .merge(
                    .send(.discover(.connectionRestored)),
                    .send(.upcoming(.connectionRestored)),
                    .send(.search(.connectionRestored))
                )

            case .becameActive:
                // An app left open overnight still says "today": reload what's dated.
                let today = calendar.startOfDay(for: now)
                defer { state.catalogDay = today }
                guard let day = state.catalogDay else { return .none }
                guard day != today else {
                    // Whatever the catalog couldn't answer last time is asked for again.
                    guard !state.isOffline else { return .none }
                    return .merge(
                        state.discover.isSavedCopy ? .send(.discover(.connectionRestored)) : .none,
                        state.upcoming.isSavedCopy ? .send(.upcoming(.connectionRestored)) : .none,
                        state.search.isSavedCopy ? .send(.search(.connectionRestored)) : .none
                    )
                }
                return .merge(
                    .send(.discover(.refreshPulled)),
                    .send(.upcoming(.refreshPulled)),
                    .send(.search(.refreshBrowse))
                )

            case .appLaunched:
                return .send(.profile(.account(.appLaunched)))

            case let .openURL(url):
                return .send(.profile(.account(.openURL(url))))

            case let .tabSelected(tab):
                // Re-selecting the current tab returns it to its root, as in system tab bars.
                if tab == state.selectedTab {
                    popToRoot(tab, &state)
                }
                state.selectedTab = tab
                return tab == .upcoming ? .send(.upcoming(.shown)) : .none

            case .viewWatchlistTapped:
                state.selectedTab = .profile
                if state.profile.path.last?.watchlist == nil {
                    state.profile.path.append(.watchlist(WatchlistFeature.State()))
                }
                return .none

            case .profile(.path(.element(_, action: .watchlist(.delegate(.exploreDiscover))))):
                state.selectedTab = .discover
                state.profile.path.removeAll()
                return .none

            case .discover, .upcoming, .search, .frillion, .profile:
                return .none
            }
        }
    }

    private func popToRoot(_ tab: AppTab, _ state: inout State) {
        switch tab {
        case .discover: state.discover.path.removeAll()
        case .upcoming: state.upcoming.path.removeAll()
        case .search: state.search.path.removeAll()
        case .frillion: break
        case .profile: state.profile.path.removeAll()
        }
    }
}

/// Said quietly over the tab bar when a screen shows saved titles, or can't show any.
enum CatalogNotice: Equatable {
    case offline(hasSavedCatalog: Bool)
    /// There's a connection, but the catalog isn't answering.
    case unreachable

    var text: String {
        switch self {
        case .offline(hasSavedCatalog: true): "You're offline. Showing what's saved."
        case .offline(hasSavedCatalog: false): "You're offline."
        case .unreachable: "Can't reach the catalog. Showing what's saved."
        }
    }

    var symbol: String {
        switch self {
        case .offline: "wifi.slash"
        case .unreachable: "exclamationmark.icloud"
        }
    }
}
