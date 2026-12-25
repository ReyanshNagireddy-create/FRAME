import ComposableArchitecture
import Foundation

/// FRAME's virtual cinema for one film: choose a seat on the chart, sit in the 3D auditorium and
/// watch on its screen, change seats at any time.
///
/// There is no theater, showtime, ticket or price here: it's a typical auditorium. On entering,
/// `TrailerSourceResolver` gathers the film's trailers. An official trailer FRAME may play itself
/// is projected onto the 3D screen (true perspective from every seat; changing seats or looking
/// around never restarts it). If one fails, the next of the same film is tried. Otherwise the
/// screen says why, with a link to the trailer on YouTube; FRAME never opens YouTube by itself.
@Reducer
struct VirtualCinemaFeature {
    @ObservableState
    struct State: Equatable {
        let film: CinemaFilm
        let map: SeatMap
        let room: AuditoriumGeometry
        /// The seat being watched from; `nil` until the viewer first sits down.
        var seat: Seat.ID?
        /// The seat picked on the chart, before "Enter Cinema" or "Sit Here".
        var pendingSeat: Seat.ID
        /// The chart shown over the auditorium, to change seats mid-trailer.
        var isChangingSeat = false
        /// Bumped to turn the viewer back to face the screen.
        var cameraResetCount = 0
        /// Quick picks: centre seats at the front, middle and back.
        let quickPicks: [QuickPick]
        /// What the 3D screen shows.
        var screen: Screen = .finding
        /// The film's trailers, once found.
        var resolution: TrailerResolution?
        /// Which of `resolution.direct` is on the screen.
        var directIndex = 0
        /// Bumped to load the projected trailer again (after a passing failure).
        var loadAttempt = 0

        enum Screen: Equatable {
            case finding
            /// An official trailer on the 3D screen.
            case projecting(DirectTrailer)
            /// Why nothing can be projected; the screen offers YouTube or Retry.
            case unavailable(CinemaTrailerIssue)
        }

        /// A video on the 3D screen.
        struct ProjectedVideo: Equatable {
            var url: URL
            var title: String
            /// Where it's from and its licence, shown with it.
            var credit: String
        }

        struct QuickPick: Equatable, Identifiable {
            let seat: Seat.ID
            let name: String
            var id: Seat.ID { seat }
        }

        init(film: CinemaFilm, room: AuditoriumGeometry = .representative) {
            self.film = film
            self.room = room
            let map = AuditoriumLayout.map
            self.map = map
            let picks = AuditoriumLayout.quickPicks(in: map).map { QuickPick(seat: $0.id, name: $0.name) }
            quickPicks = picks
            pendingSeat = picks.first { $0.name == "Middle" }?.seat ?? map.seats.first?.id ?? ""
        }

        var isSeated: Bool { seat != nil }

        /// What's projected on the 3D screen now, if anything.
        var projectedVideo: ProjectedVideo? {
            guard case let .projecting(trailer) = screen else { return nil }
            let credit = [trailer.provider, trailer.license, trailer.credit].compactMap { $0 }.joined(separator: " · ")
            return ProjectedVideo(url: trailer.url, title: trailer.title, credit: credit)
        }

        var isProjecting: Bool { projectedVideo != nil }

        /// The reason shown on the screen when nothing can be projected.
        var unavailableIssue: CinemaTrailerIssue? {
            guard case let .unavailable(issue) = screen else { return nil }
            return issue
        }

        /// Where "Watch on YouTube" (or "Search on YouTube") goes.
        var watchLink: WatchLink? {
            resolution?.watch ?? .search(title: film.name, year: film.year)
        }

        var directTrailers: [DirectTrailer] { resolution?.direct ?? [] }

        var viewingSeat: Seat? { seat.flatMap(map.seat) }
        var pendingSeatDetails: Seat? { map.seat(pendingSeat) }

        /// How a seat sees the screen, for the chart's summary.
        func viewing(from id: Seat.ID) -> ViewingGeometry? {
            map.seat(id).map { room.viewing(for: $0, in: map) }
        }
    }

    enum Action {
        /// A seat or quick pick tapped on the chart.
        case seatPicked(Seat.ID)
        /// "Enter Cinema" (first time) or "Sit Here" (changing seats).
        case sitTapped
        case changeSeatTapped
        case changeSeatDismissed
        case resetCameraTapped
        case exitTapped
        case returnToMovieTapped
        case task
        case resolved(TrailerResolution)
        case resolveFailed(CinemaTrailerIssue)
        /// The projected trailer couldn't play.
        case projectionFailed(CinemaTrailerIssue)
        case directTrailerPicked(Int)
        case retryTapped
        case watchOnYouTubeTapped
    }

    @Dependency(\.dismiss) var dismiss
    @Dependency(\.trailerSourceResolver) var resolver
    @Dependency(\.openURL) var openURL

    private func resolve(_ state: inout State) -> Effect<Action> {
        state.screen = .finding
        let film = state.film
        return .run { [resolver] send in
            do {
                await send(.resolved(try await resolver.resolve(film)))
            } catch {
                await send(.resolveFailed(TrailerIssueClassifier.issue(for: error)))
            }
        }
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .seatPicked(id):
                guard state.map.seat(id) != nil else { return .none }
                state.pendingSeat = id
                return .none

            case .sitTapped:
                guard state.map.seat(state.pendingSeat) != nil else { return .none }
                if state.seat != state.pendingSeat {
                    state.seat = state.pendingSeat
                    // A new seat faces the screen; the camera glides there.
                    state.cameraResetCount += 1
                }
                state.isChangingSeat = false
                return .none

            case .changeSeatTapped:
                guard let seat = state.seat else { return .none }
                state.pendingSeat = seat
                state.isChangingSeat = true
                return .none

            case .changeSeatDismissed:
                state.isChangingSeat = false
                return .none

            case .resetCameraTapped:
                state.cameraResetCount += 1
                return .none

            case .exitTapped, .returnToMovieTapped:
                return .run { _ in await dismiss() }

            case .task:
                guard state.resolution == nil, state.screen == .finding else { return .none }
                return resolve(&state)

            case let .resolved(resolution):
                state.resolution = resolution
                state.directIndex = 0
                if let first = resolution.direct.first {
                    state.screen = .projecting(first)
                } else {
                    state.screen = .unavailable(resolution.unavailableIssue ?? .noMetadata)
                }
                return .none

            case let .resolveFailed(issue):
                state.screen = .unavailable(issue)
                return .none

            case let .projectionFailed(issue):
                guard case let .projecting(failed) = state.screen else { return .none }
                // A passing failure (offline, a dropped connection): offer Retry on the same trailer.
                guard issue.isPermanent else {
                    state.screen = .unavailable(issue)
                    return .none
                }
                // The trailer itself won't play: forget it and try the film's next one.
                let film = state.film.id
                let forget: Effect<Action> = .run { [resolver] _ in await resolver.markUnplayable(failed.url, film) }
                let next = state.directIndex + 1
                if next < state.directTrailers.count {
                    state.directIndex = next
                    state.screen = .projecting(state.directTrailers[next])
                } else {
                    state.screen = .unavailable(issue)
                }
                return forget

            case let .directTrailerPicked(index):
                guard state.directTrailers.indices.contains(index) else { return .none }
                state.directIndex = index
                state.screen = .projecting(state.directTrailers[index])
                return .none

            case .retryTapped:
                guard let resolution = state.resolution, resolution.directLookupIssue == nil || !resolution.direct.isEmpty else {
                    state.resolution = nil
                    return resolve(&state)
                }
                guard state.directTrailers.indices.contains(state.directIndex) else { return .none }
                state.loadAttempt += 1
                state.screen = .projecting(state.directTrailers[state.directIndex])
                return .none

            case .watchOnYouTubeTapped:
                guard let url = state.watchLink?.url else { return .none }
                return .run { [openURL] _ in await openURL(url) }
            }
        }
    }
}
