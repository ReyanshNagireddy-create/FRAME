import ComposableArchitecture
import SnapshotTesting
import SwiftUI
import XCTest
@testable import FRAME

/// Visual regression tests for FRAME's screens and components.
///
/// Rendered through the host app's key window (`drawHierarchyInKeyWindow`) so materials, blur and
/// shape strokes match what ships; plain layer rendering drops the glass blur.
///
/// References live in `TestSnapshots/SnapshotTests/` at the repository root — outside the test
/// target's folder, so they are never copied into the test bundle. A missing reference is recorded
/// on first run (and that run reports a failure, by design). To re-record after an intentional
/// design change, delete the relevant PNGs and run the tests twice.
@MainActor
final class SnapshotTests: XCTestCase {
    override func invokeTest() {
        withSnapshotTesting(record: .missing) {
            super.invokeTest()
        }
    }

    private let device = ViewImageConfig.iPhone13Pro

    // MARK: Screens

    func testDiscoverWithTabBar() {
        let store = Store(initialState: appState()) {
            AppFeature()
        } withDependencies: {
            $0.catalogClient = .sample
        }
        assertScreen(AppView(store: store))
    }

    /// On the narrowest iPhones iOS 18 runs on, both buttons stay readable.
    func testFeaturedCardOnASmallPhone() {
        assertScreen(FeaturedCardHarness(items: PlaceholderFeed.discover.spotlight), size: CGSize(width: 375, height: 560))
    }

    func testOfflineNotice() {
        var state = appState()
        state.isOffline = true
        let store = Store(initialState: state) { AppFeature() } withDependencies: { $0.catalogClient = .sample }
        assertScreen(AppView(store: store))
    }

    func testDiscoverWhileLoading() {
        var state = appState()
        state.discover.feed = nil
        let store = Store(initialState: state) { EmptyReducer<AppFeature.State, AppFeature.Action>() }
        assertScreen(AppView(store: store))
    }

    /// Anything wider than the screen pushes the whole page off to the side.
    func testTheLoadingPageFitsTheScreen() {
        for width: CGFloat in [320, 402, 440] {
            let size = UIHostingController(rootView: DiscoverSkeleton()).sizeThatFits(in: CGSize(width: width, height: 2000))
            XCTAssertLessThanOrEqual(size.width, width)
        }
    }

    func testTitleDetail() {
        assertScreen(pushed(detailState("blade-runner-2049", recommendation: PlaceholderFeed.discover.featured)))
    }

    func testTitleDetailScrolledToCredits() {
        assertScreen(pushed(detailState("arrival")), size: CGSize(width: 390, height: 2400))
    }

    func testTitleDetailAtAccessibilityTextSize() {
        assertScreen(
            pushed(detailState("arrival", recommendation: PlaceholderFeed.similarBladeRunner.items[0])),
            traits: UITraitCollection(preferredContentSizeCategory: .accessibilityLarge)
        )
    }

    func testPersonDetail() {
        var state = PersonDetailFeature.State(person: SampleCatalogLists.summary(for: "Denis Villeneuve", department: "Directing"))
        state.details = SampleCatalogLists.person(named: "Denis Villeneuve")
        assertScreen(pushed(.person(state)))
    }

    func testSeasonDetail() {
        // A fictional series: episode data here is synthetic.
        let series = Title(id: .tmdb(.series, 1), name: "Fixture Series", artwork: Artwork(.blinds, ArtworkPalette(0x0A0806, 0x2E2A22, 0x8A8270, 0xE8E0CC)))
        let calendar = Calendar(identifier: .gregorian)
        let summary = SeasonSummary(seriesID: series.id, number: 1, name: "Season 1", episodeCount: 3,
                                    airDate: calendar.date(from: DateComponents(year: 2022, month: 2, day: 18)), poster: nil, overview: "")
        var state = SeasonDetailFeature.State(series: series, summary: summary)
        state.details = SeasonDetails(summary: summary, episodes: [
            Episode(season: 1, number: 1, name: "Arrival", overview: "Synthetic overview.", airDate: calendar.date(from: DateComponents(year: 2022, month: 2, day: 18)), runtimeMinutes: 57, still: nil, rating: nil),
            Episode(season: 1, number: 2, name: "Departure", overview: "Synthetic overview.", airDate: calendar.date(from: DateComponents(year: 2022, month: 2, day: 25)), runtimeMinutes: 49, still: nil, rating: nil),
            Episode(season: 1, number: 3, name: nil, overview: "", airDate: nil, runtimeMinutes: nil, still: nil, rating: nil),
        ])
        state.revealedEpisodes = ["s1e2"]
        assertScreen(pushed(.season(state)))
    }

    func testCollection() {
        var state = CollectionFeature.State(title: "Science Fiction", subtitle: "Popular science fiction films.", query: .genres([.scienceFiction], .movie))
        state.items = IdentifiedArray(uniqueElements: PlaceholderCatalog.films.filter { $0.genres.contains(.scienceFiction) })
        state.page = 1
        state.totalPages = 1
        assertScreen(pushed(.collection(state)))
    }

    func testTitleDetailWithTheatricalDateAndCinema() {
        guard case var .title(state) = detailState("dune-part-two") else { return XCTFail() }
        state.theatricalStatus = .opening(Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 15))!)
        state.isCinemaAvailable = true
        assertScreen(pushed(.title(state)))
    }

    func testSearchSuggestions() {
        let store = Store(initialState: searchState()) { SearchFeature() } withDependencies: { $0.catalogClient = .sample }
        assertScreen(SearchView(store: store))
    }

    func testSearchResults() {
        var state = searchState()
        state.query = "Villeneuve"
        let query = SearchQuery(text: "Villeneuve", scope: .all, year: nil)
        let hits = [SearchHit.person(SampleCatalogLists.summary(for: "Denis Villeneuve", department: "Directing"))]
            + SampleSearch.hits(for: query, in: PlaceholderCatalog.all)
        state.hits = IdentifiedArray(uniqueElements: hits)
        state.resultsQuery = query
        state.page = 1
        state.totalPages = 1
        state.totalResults = hits.count
        let store = Store(initialState: state) { SearchFeature() } withDependencies: { $0.catalogClient = .sample }
        assertScreen(SearchView(store: store))
    }

    func testWatchlistEmpty() {
        let store = Store(initialState: WatchlistFeature.State()) { WatchlistFeature() }
        assertScreen(WatchlistView(store: store))
    }

    func testUpcomingEmpty() {
        var state = UpcomingFeature.State()
        state.hasLoaded = true
        let store = Store(initialState: state) { UpcomingFeature() }
        assertScreen(UpcomingView(store: store))
    }

    func testProfile() {
        let state = ProfileFeature.State()
        state.account.$account.withLock {
            $0 = Account(
                id: "snapshot", provider: .local, email: nil,
                profile: UserProfile(displayName: "Test Viewer", username: "testviewer"),
                onboardingCompleted: true, createdAt: Date(timeIntervalSince1970: 1_800_000_000)
            )
        }
        state.account.$favorites.withLock {
            $0 = IdentifiedArray(uniqueElements: sampleFavorites().map { SavedTitle(title: $0, addedAt: Date(timeIntervalSince1970: 1_800_000_000)) })
        }
        state.account.$tasteProfile.withLock {
            $0.favoriteGenres = [.comedy, .animation, .scienceFiction]
            $0.languages = ["English", "Japanese"]
            $0.discovery = .adventurous
        }
        let store = Store(initialState: state) { ProfileFeature() } withDependencies: { $0.catalogClient = .sample }
        assertScreen(ProfileView(store: store))
    }

    func testProfileSignedOut() {
        let store = Store(initialState: ProfileFeature.State()) { ProfileFeature() } withDependencies: { $0.catalogClient = .sample }
        assertScreen(ProfileView(store: store))
    }

    // MARK: Components

    func testComponents() {
        let release = UpcomingRelease(
            title: PlaceholderCatalog.title("dune-part-two"),
            release: ReleaseDate(
                date: DateComponents(calendar: Calendar(identifier: .gregorian), year: 2024, month: 3, day: 1).date!,
                precision: .day,
                confidence: .confirmed
            ),
            venue: .theatrical
        )
        let episode = UpcomingEpisode(
            series: PlaceholderCatalog.title("severance"),
            season: 2,
            episode: 1,
            episodeTitle: "Hello, Ms. Cobel",
            airDate: ReleaseDate(
                date: DateComponents(calendar: Calendar(identifier: .gregorian), year: 2025, month: 1, day: 17).date!,
                precision: .day,
                confidence: .confirmed
            ),
            summary: nil
        )

        let gallery = VStack(alignment: .leading, spacing: 28) {
            HStack(alignment: .top, spacing: 14) {
                MoviePosterCard(title: PlaceholderCatalog.title("arrival"))
                MoviePosterCard(title: PlaceholderCatalog.title("in-the-mood-for-love"))
                SkeletonMovieCard(width: 100)
            }
            LandscapeTitleCard(recommendation: PlaceholderFeed.frameRecommends.items[0])
            HStack(spacing: 20) {
                WatchlistButton(isSaved: false) {}
                WatchlistButton(isSaved: true) {}
            }
            ReleaseTimelineCard(release: release, showsRailBelow: false)
            EpisodeCard(episode: episode)
            FrameWordmark(size: 18)
            AnimatedTabBar(selection: .discover) { _ in }
        }
        .padding(20)
        .frame(width: 402)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { CinematicBackground() }

        check(
            host(gallery),
            as: .image(
                on: ViewImageConfig(safeArea: device.safeArea, size: CGSize(width: 402, height: 1200), traits: device.traits),
                drawHierarchyInKeyWindow: true,
                precision: 0.9995,
                perceptualPrecision: 0.98,
                traits: .init(preferredContentSizeCategory: .large)
            )
        )
    }

    /// The two sides of the card are one card: with a long story, the poster fills the taller side.
    func testBlindPremiereRevealAfterALongStory() {
        assertScreen(blindPremiere(.revealed))
    }

    func testBlindPremiereChoice() {
        assertScreen(blindPremiere(.choosing))
    }

    private func blindPremiere(_ phase: BlindPremiereFeature.State.Phase) -> some View {
        let title = PlaceholderCatalog.title("arrival")
        var state = BlindPremiereFeature.State()
        state.phase = phase
        state.cards = [BlindCard(
            title: title,
            details: SampleCatalogLists.details(for: title),
            story: String(repeating: "Twelve mysterious vessels touch down across the globe, and a linguist is recruited to find a way to talk to whatever is inside. ", count: 3),
            runtimeText: "1h 56m",
            contentRating: "Rated PG-13 (US)",
            hasContentRating: true,
            experience: ["Suspense", "Visual spectacle"],
            themes: ["Language", "Isolation"]
        )]
        if phase == .revealed { state.before = .curious; state.after = .curious }
        return BlindPremiereView(store: Store(initialState: state) { EmptyReducer<BlindPremiereFeature.State, BlindPremiereFeature.Action>() })
    }

    // MARK: Helpers

    private func sampleFavorites() -> [Title] {
        TasteProfile.sample.favoriteTitles.compactMap { reference in
            PlaceholderCatalog.all.first { $0.name == reference.name }
        }
    }

    private func detailState(_ slug: String, recommendation: Recommendation? = nil) -> CatalogPath.State {
        let title = PlaceholderCatalog.title(slug)
        var state = TitleDetailFeature.State(title: title, recommendation: recommendation)
        state.details = SampleCatalogLists.details(for: title)
        return .title(state)
    }

    /// A screen pushed onto a store-driven stack, as the app presents it.
    private func pushed(_ screen: CatalogPath.State) -> some View {
        let store = Store(initialState: PathHarness.State(path: StackState([screen]))) {
            PathHarness()
        } withDependencies: {
            $0.catalogClient = .sample
        }
        return PathHarnessView(store: store)
    }

    private func searchState() -> SearchFeature.State {
        var state = SearchFeature.State()
        state.trending = Array(PlaceholderCatalog.films.prefix(8))
        return state
    }

    private func appState() -> AppFeature.State {
        var state = AppFeature.State()
        state.discover.feed = PlaceholderFeed.discover
        state.upcoming.hasLoaded = true
        state.search = searchState()
        return state
    }

    private func assertScreen(
        _ view: some View,
        // The text size iPhones ship with; the library's own default is one step smaller.
        traits: UITraitCollection = .init(preferredContentSizeCategory: .large),
        size: CGSize? = nil,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        let config = size.map { ViewImageConfig(safeArea: device.safeArea, size: $0, traits: device.traits) } ?? device
        check(
            host(view),
            as: .image(on: config, drawHierarchyInKeyWindow: true, precision: 0.9995, perceptualPrecision: 0.98, traits: traits),
            file: file,
            testName: testName,
            line: line
        )
    }

    private func check(
        _ controller: UIViewController,
        as strategy: Snapshotting<UIViewController, UIImage>,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        let directory = URL(fileURLWithPath: "\(file)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(components: "TestSnapshots", "SnapshotTests")
        // The comparison ignores color profiles. Saved files and fresh images only have comparable
        // values once both are plain sRGB; otherwise a one-pixel change fails the whole image.
        let standardRange = Snapshotting<UIViewController, UIImage>(
            pathExtension: strategy.pathExtension,
            diffing: strategy.diffing,
            asyncSnapshot: { strategy.snapshot($0).map(\.inStandardRange) }
        )
        if let failure = verifySnapshot(
            of: controller,
            as: standardRange,
            snapshotDirectory: directory.path(percentEncoded: false),
            file: file,
            testName: testName,
            line: line
        ) {
            XCTFail(failure, file: file, line: line)
        }
    }

    private func host(_ view: some View) -> UIViewController {
        let controller = UIHostingController(
            rootView: view
                .environment(\.isStaticRendering, true)
                .preferredColorScheme(.dark)
        )
        controller.overrideUserInterfaceStyle = .dark
        return controller
    }
}

private struct FeaturedCardHarness: View {
    let items: [Recommendation]
    @Namespace private var namespace

    var body: some View {
        SpotlightCarousel(
            items: items, selection: .constant(items.first?.id), isSaved: { _ in true }, namespace: namespace,
            onOpen: { _, _ in }, onToggleWatchlist: { _ in }
        )
        .frame(maxHeight: .infinity)
        .background(FrameColor.canvas)
    }
}

/// A minimal stack host for snapshotting pushed screens.
@Reducer
struct PathHarness {
    @ObservableState
    struct State: Equatable {
        var path = StackState<CatalogPath.State>()
    }

    enum Action {
        case path(StackActionOf<CatalogPath>)
    }

    var body: some ReducerOf<Self> {
        Reduce { _, _ in .none }
            .forEach(\.path, action: \.path) { CatalogPath() }
    }
}

struct PathHarnessView: View {
    @Bindable var store: StoreOf<PathHarness>

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            FrameColor.canvas
        } destination: { pathStore in
            CatalogDestination(store: pathStore)
        }
    }
}

private extension UIImage {
    /// The same picture in 8-bit sRGB.
    var inStandardRange: UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(at: .zero) }
    }
}
