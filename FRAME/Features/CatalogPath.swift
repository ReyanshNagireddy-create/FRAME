import ComposableArchitecture
import Foundation

/// Every screen a tab's navigation stack can push. Shared by all tabs so a viewer can move from a
/// title to its director to another film to a season without leaving the stack.
///
/// Written as a struct reducer over case-pathable enums (rather than `@Reducer enum`) because
/// TCA 1.27's enum-reducer expansion trips deprecation warnings in swift-case-paths 1.11.
@Reducer
struct CatalogPath {
    @ObservableState
    @CasePathable
    @dynamicMemberLookup
    enum State: Equatable {
        case title(TitleDetailFeature.State)
        case person(PersonDetailFeature.State)
        case season(SeasonDetailFeature.State)
        case collection(CollectionFeature.State)
        case intelligence(IntelligenceHubFeature.State)
        case aftertaste(AftertasteHistoryFeature.State)
        case predictionLab(PredictionLabFeature.State)
        case watchlist(WatchlistFeature.State)
    }

    @CasePathable
    enum Action {
        case title(TitleDetailFeature.Action)
        case person(PersonDetailFeature.Action)
        case season(SeasonDetailFeature.Action)
        case collection(CollectionFeature.Action)
        case intelligence(IntelligenceHubFeature.Action)
        case aftertaste(AftertasteHistoryFeature.Action)
        case predictionLab(PredictionLabFeature.Action)
        case watchlist(WatchlistFeature.Action)
    }

    // Split in two so the type checker doesn't time out on one long chain.
    var body: some ReducerOf<Self> {
        catalogScreens
        intelligenceScreens
    }

    private var catalogScreens: some ReducerOf<Self> {
        EmptyReducer()
            .ifCaseLet(\.title, action: \.title) { TitleDetailFeature() }
            .ifCaseLet(\.person, action: \.person) { PersonDetailFeature() }
            .ifCaseLet(\.season, action: \.season) { SeasonDetailFeature() }
            .ifCaseLet(\.collection, action: \.collection) { CollectionFeature() }
            .ifCaseLet(\.watchlist, action: \.watchlist) { WatchlistFeature() }
    }

    private var intelligenceScreens: some ReducerOf<Self> {
        EmptyReducer()
            .ifCaseLet(\.intelligence, action: \.intelligence) { IntelligenceHubFeature() }
            .ifCaseLet(\.aftertaste, action: \.aftertaste) { AftertasteHistoryFeature() }
            .ifCaseLet(\.predictionLab, action: \.predictionLab) { PredictionLabFeature() }
    }
}

extension CatalogPath.State {
    static func title(_ title: Title) -> Self {
        .title(TitleDetailFeature.State(title: title))
    }

    static func person(_ person: PersonSummary) -> Self {
        .person(PersonDetailFeature.State(person: person))
    }

    static func collection(_ title: String, _ query: CatalogQuery, subtitle: String? = nil) -> Self {
        .collection(CollectionFeature.State(title: title, subtitle: subtitle, query: query))
    }
}
