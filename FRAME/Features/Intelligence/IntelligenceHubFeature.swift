import ComposableArchitecture
import Foundation

/// Profile → FRAME Intelligence: what FRAME has learned, from what, and a reset.
@Reducer
struct IntelligenceHubFeature {
    @ObservableState
    struct State: Equatable {
        @SharedReader(.currentAccount) var account: Account?
        @SharedReader(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @SharedReader(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @SharedReader(.viewingHistory) var viewingHistory: [ViewingEvent]
        @SharedReader(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @SharedReader(.tasteProfile) var tasteProfile: TasteProfile

        var taste: TasteVector = .empty
        var feedbackCount = 0
        var summary = FeatureSummary()
        var isLoaded = false
        @Presents var alert: AlertState<Action.Alert>?
        @Presents var blindPremiere: BlindPremiereFeature.State?

        var profile: IntelligenceProfile { IntelligenceProfile(account: account) }

        init() {}
    }

    /// One line per feature card, from the viewer's own records.
    struct FeatureSummary: Equatable, Sendable {
        var aftertasteCount = 0
        var readyFollowUps = 0
        var predictionsEvaluated = 0
        var predictionsSealed = 0
        var blindAnswers = 0
    }

    enum Action {
        case task
        case loaded(TasteVector, feedbackCount: Int)
        case summaryLoaded(FeatureSummary)
        case blindPremiereTapped
        case blindPremiere(PresentationAction<BlindPremiereFeature.Action>)
        case resetTapped
        case resetFinished
        case alert(PresentationAction<Alert>)

        @CasePathable
        enum Alert: Equatable {
            case confirmReset
        }
    }

    @Dependency(\.intelligenceClient) var intelligenceClient
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                return load(state)

            case let .loaded(taste, feedbackCount):
                state.taste = taste
                state.feedbackCount = feedbackCount
                state.isLoaded = true
                return .none

            case let .summaryLoaded(summary):
                state.summary = summary
                return .none

            case .blindPremiereTapped:
                state.blindPremiere = BlindPremiereFeature.State()
                return .none

            case .blindPremiere(.dismiss):
                return load(state)

            case .blindPremiere:
                return .none

            case .resetTapped:
                state.alert = AlertState {
                    TextState("Reset FRAME Intelligence?")
                } actions: {
                    ButtonState(role: .destructive, action: .confirmReset) { TextState("Reset") }
                    ButtonState(role: .cancel) { TextState("Cancel") }
                } message: {
                    TextState("This deletes the feedback and notes FRAME keeps for this profile on this iPhone. Your favorites, ratings, watchlist and history stay.")
                }
                return .none

            case .alert(.presented(.confirmReset)):
                let profile = state.profile
                return .run { [intelligenceClient] send in
                    try? await intelligenceClient.reset(profile)
                    await send(.resetFinished)
                }

            case .resetFinished:
                return load(state)

            case .alert:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$blindPremiere, action: \.blindPremiere) { BlindPremiereFeature() }
    }

    /// Rebuilds the taste model from the library and this profile's feedback, on device.
    private func load(_ state: State) -> Effect<Action> {
        let favorites = Array(state.favorites)
        let ratings = Array(state.ratings)
        let history = state.viewingHistory
        let watchlist = Array(state.watchlist)
        let tasteProfile = state.tasteProfile
        let profile = state.profile
        let now = now
        return .run { [intelligenceClient] send in
            let feedback = await intelligenceClient.events(profile)
            let cached = await intelligenceClient.traits(profile, now)
            let signals = UserTasteModel.signals(
                favorites: favorites, ratings: ratings, history: history, watchlist: watchlist,
                profile: tasteProfile, feedback: feedback, traits: { cached[$0] }, now: now
            )
            let taste = UserTasteModel.build(signals: signals, exclusions: UserTasteModel.exclusions(from: feedback), now: now)
            await send(.loaded(taste, feedbackCount: feedback.count))

            let aftertaste = await intelligenceClient.aftertaste(profile)
            let predictions = PredictionEvaluator.reconcile(await intelligenceClient.predictions(profile), ratings: ratings)
            let blind = await intelligenceClient.blindResponses(profile)
            await send(.summaryLoaded(FeatureSummary(
                aftertasteCount: aftertaste.count,
                readyFollowUps: aftertaste.filter { AftertasteService.isFollowUpReady($0, now: now) }.count,
                predictionsEvaluated: predictions.filter { $0.actual != nil }.count,
                predictionsSealed: predictions.filter { $0.actual == nil }.count,
                blindAnswers: blind.count
            )))
        }
    }
}
