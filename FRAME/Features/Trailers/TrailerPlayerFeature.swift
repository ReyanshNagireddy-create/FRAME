import ComposableArchitecture
import Foundation

/// The in-app trailer screen: YouTube's official player, the film's other trailers, and honest
/// errors. YouTube itself is offered only when a trailer can't play inside FRAME.
@Reducer
struct TrailerPlayerFeature {
    @ObservableState
    struct State: Equatable {
        var filmName: String
        var trailers: [Trailer]
        var selectedID: Trailer.ID
        var playerState: TrailerPlayerState = .loading
        /// Bumped to load the player again.
        var reloadToken = 0

        init(filmName: String, trailers: [Trailer], selectedID: Trailer.ID) {
            self.filmName = filmName
            self.trailers = trailers
            self.selectedID = selectedID
        }

        var selected: Trailer? { trailers.first { $0.id == selectedID } }
    }

    enum Action: Equatable {
        case playerStateChanged(TrailerPlayerState)
        case trailerSelected(Trailer.ID)
        case retryTapped
        case watchOnYouTubeTapped
        case closeTapped
    }

    @Dependency(\.openURL) var openURL
    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .playerStateChanged(playerState):
                state.playerState = playerState
                return .none

            case let .trailerSelected(id):
                guard id != state.selectedID, state.trailers.contains(where: { $0.id == id }) else { return .none }
                state.selectedID = id
                state.playerState = .loading
                return .none

            case .retryTapped:
                state.reloadToken += 1
                state.playerState = .loading
                return .none

            case .watchOnYouTubeTapped:
                // Only when the trailer can't play here: otherwise the viewer stays in FRAME.
                guard case let .failed(error) = state.playerState, error.offersYouTube, let url = state.selected?.url else { return .none }
                return .run { [openURL] _ in await openURL(url) }

            case .closeTapped:
                return .run { [dismiss] _ in await dismiss() }
            }
        }
    }
}
