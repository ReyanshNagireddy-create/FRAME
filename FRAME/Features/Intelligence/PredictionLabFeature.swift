import ComposableArchitecture
import Foundation

/// FRAME Intelligence → Prediction Lab: how FRAME's sealed predictions compare with the ratings
/// the viewer gave afterwards, model by model.
@Reducer
struct PredictionLabFeature {
    @ObservableState
    struct State: Equatable {
        var report = PredictionEvaluator.report([])
        var isLoaded = false
        /// Features the viewer said weren't a factor, this visit.
        var corrected: Set<String> = []
        @SharedReader(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @SharedReader(.currentAccount) var account: Account?

        init() {}

        var profile: IntelligenceProfile { IntelligenceProfile(account: account) }

        /// Ratings still needed before FRAME makes predictions.
        var ratingsNeeded: Int { max(0, PredictionEngine.minimumRatings - ratings.count) }
    }

    enum Action: Equatable {
        case task
        case loaded(PredictionReport)
        case notAFactorTapped(String)
    }

    @Dependency(\.intelligenceClient) var intelligenceClient
    @Dependency(\.date.now) var now
    @Dependency(\.uuid) var uuid

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                let ratings = Array(state.ratings)
                let profile = state.profile
                return .run { [intelligenceClient] send in
                    let records = PredictionEvaluator.reconcile(await intelligenceClient.predictions(profile), ratings: ratings)
                    await send(.loaded(PredictionEvaluator.report(records)))
                }

            case let .loaded(report):
                state.report = report
                state.isLoaded = true
                return .none

            case let .notAFactorTapped(key):
                guard state.corrected.insert(key).inserted else { return .none }
                let event = FeedbackEvent(id: uuid(), titleID: nil, kind: .wrongReason(feature: key), createdAt: now)
                let profile = state.profile
                return .run { [intelligenceClient] _ in try? await intelligenceClient.record(event, profile) }
            }
        }
    }
}
