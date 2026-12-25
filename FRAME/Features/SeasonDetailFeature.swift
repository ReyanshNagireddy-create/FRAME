import ComposableArchitecture
import Foundation

/// One season of a series: its episodes, air dates and the viewer's progress.
@Reducer
struct SeasonDetailFeature {
    @ObservableState
    struct State: Equatable {
        let series: Title
        var summary: SeasonSummary
        var details: SeasonDetails?
        var isLoading = false
        var errorMessage: String?
        /// Episode synopses stay hidden until the viewer asks, to avoid spoilers.
        var revealedEpisodes: Set<Episode.ID> = []
        @Shared(.viewingHistory) var viewingHistory: [ViewingEvent]

        func isWatched(_ episode: Episode) -> Bool {
            viewingHistory.contains {
                $0.title.id == series.id && $0.season == episode.season && $0.episode == episode.number
            }
        }

        init(series: Title, summary: SeasonSummary) {
            self.series = series
            self.summary = summary
        }
    }

    enum Action {
        case task
        case retryButtonTapped
        case loaded(SeasonDetails)
        case failed(String)
        case revealEpisodeTapped(Episode.ID)
        case episodeWatchedToggled(Episode)
    }

    private enum CancelID { case load }

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.date.now) var now
    @Dependency(\.uuid) var uuid

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                guard state.details == nil, !state.isLoading else { return .none }
                return load(&state)

            case .retryButtonTapped:
                return load(&state)

            case let .loaded(details):
                state.isLoading = false
                state.details = details
                return .none

            case let .failed(message):
                state.isLoading = false
                state.errorMessage = message
                return .none

            case let .revealEpisodeTapped(id):
                if state.revealedEpisodes.contains(id) {
                    state.revealedEpisodes.remove(id)
                } else {
                    state.revealedEpisodes.insert(id)
                }
                return .none

            case let .episodeWatchedToggled(episode):
                let series = state.series
                if state.isWatched(episode) {
                    // Un-marking only changes this device's history; the backend keeps an
                    // append-only log of viewing events.
                    state.$viewingHistory.withLock { history in
                        history.removeAll {
                            $0.title.id == series.id && $0.season == episode.season && $0.episode == episode.number
                        }
                    }
                    return .none
                }
                let event = ViewingEvent(id: uuid(), title: series, watchedAt: now, season: episode.season, episode: episode.number)
                state.$viewingHistory.withLock { $0.insert(event, at: 0) }
                let change = LibraryChange.watched(series.id, at: now, season: episode.season, episode: episode.number)
                return .run { [librarySync] _ in await librarySync.record(change) }
            }
        }
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        state.errorMessage = nil
        let seriesID = state.series.id
        let number = state.summary.number
        return .run { [catalogClient] send in
            do {
                await send(.loaded(try await catalogClient.season(seriesID, number)))
            } catch is CancellationError {
                return
            } catch {
                await send(.failed(userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
