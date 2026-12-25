import ComposableArchitecture
import Foundation

/// An actor, director or other filmmaker, with their filmography.
@Reducer
struct PersonDetailFeature {
    @ObservableState
    struct State: Equatable {
        var person: PersonSummary
        var details: PersonDetails?
        var isLoading = false
        var errorMessage: String?
        var isBiographyExpanded = false
        @Shared(.followedPeople) var followedPeople: IdentifiedArrayOf<FollowedPerson>

        var isFollowing: Bool { followedPeople[id: person.id] != nil }

        init(person: PersonSummary) {
            self.person = person
        }
    }

    enum Action {
        case task
        case retryButtonTapped
        case loaded(PersonDetails)
        case failed(String)
        case followButtonTapped
        case biographyToggleTapped
    }

    private enum CancelID { case load }

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.librarySync) var librarySync
    @Dependency(\.date.now) var now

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
                state.person = details.summary
                return .none

            case let .failed(message):
                state.isLoading = false
                state.errorMessage = message
                return .none

            case .followButtonTapped:
                let person = state.person
                let date = now
                let followed = state.$followedPeople.withLock { people -> FollowedPerson? in
                    if people.remove(id: person.id) != nil { return nil }
                    let entry = FollowedPerson(person: person, followedAt: date)
                    people.insert(entry, at: 0)
                    return entry
                }
                let role = followed?.role ?? FollowedPerson(person: person, followedAt: date).role
                return .run { [librarySync] _ in
                    await librarySync.record(.follow(person.id, role: role, followed: followed != nil, at: date))
                }

            case .biographyToggleTapped:
                state.isBiographyExpanded.toggle()
                return .none
            }
        }
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        state.errorMessage = nil
        let id = state.person.id
        return .run { [catalogClient] send in
            do {
                await send(.loaded(try await catalogClient.person(id)))
            } catch is CancellationError {
                return
            } catch {
                await send(.failed(userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
