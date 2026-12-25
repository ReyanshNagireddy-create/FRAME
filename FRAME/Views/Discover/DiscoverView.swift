import ComposableArchitecture
import SwiftUI

struct DiscoverView: View {
    @Bindable var store: StoreOf<DiscoverFeature>
    @Namespace private var namespace

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            DiscoverFeedView(store: store, namespace: namespace)
                .toolbar(.hidden, for: .navigationBar)
        } destination: { pathStore in
            CatalogDestination(store: pathStore, namespace: namespace)
        }
        .fullScreenCover(item: $store.scope(state: \.blindPremiere, action: \.blindPremiere)) { premiere in
            BlindPremiereView(store: premiere)
        }
    }
}

private struct DiscoverFeedView: View {
    let store: StoreOf<DiscoverFeature>
    let namespace: Namespace.ID

    @State private var headerProgress: CGFloat = 0
    @State private var spotlightSelection: Recommendation.ID?

    var body: some View {
        ZStack(alignment: .top) {
            ArtworkTintBackground(title: currentSpotlight?.title)

            ScrollView {
                content
                    .padding(.top, FrameSpacing.xs)
                    .padding(.bottom, FrameLayout.tabBarClearance)
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.send(.refreshPulled).finish() }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let progress = min(max(offset / 60, 0), 1)
                if progress != headerProgress { headerProgress = progress }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                DiscoverTopBar(
                    progress: headerProgress,
                    filter: store.filter,
                    onFilter: { store.send(.filterTapped($0), animation: FrameMotion.fade) },
                    onCategory: { store.send(.categoryTapped($0)) }
                )
            }
        }
        .animation(FrameMotion.reveal, value: store.feed == nil)
        .task { store.send(.task) }
        .task { store.send(.cinemaCollectionTask) }
        .onChange(of: store.personalization) { store.send(.personalizationChanged) }
        .onChange(of: store.feed?.spotlight.first?.id, initial: true) { _, first in
            spotlightSelection = first
        }
    }

    private var currentSpotlight: Recommendation? {
        guard let feed = store.feed else { return nil }
        return feed.spotlight.first { $0.id == spotlightSelection } ?? feed.spotlight.first
    }

    @ViewBuilder
    private var content: some View {
        if let feed = store.feed {
            VStack(alignment: .leading, spacing: FrameSpacing.section) {
                SpotlightCarousel(
                    items: feed.spotlight,
                    selection: $spotlightSelection,
                    isSaved: { store.state.isSaved($0) },
                    namespace: namespace,
                    onOpen: { item, transitionID in
                        store.send(.recommendationTapped(item, transitionID: transitionID))
                    },
                    onToggleWatchlist: { store.send(.watchlistButtonTapped($0)) }
                )

                ForEach(Array(feed.sections.enumerated()), id: \.element.id) { index, section in
                    MovieCarousel(
                        section: section,
                        namespace: namespace,
                        isLoadingMore: store.loadingRows.contains(section.id),
                        onSeeAll: section.query == nil ? nil : { store.send(.seeAllTapped(section)) },
                        onReachEnd: { store.send(.rowEndReached(section.id)) }
                    ) { item, transitionID in
                        store.send(.recommendationTapped(item, transitionID: transitionID))
                    }
                    // Below the first two rows, so Discover's top stays as it was.
                    if index == min(1, feed.sections.count - 1) {
                        BlindPremiereEntry { store.send(.blindPremiereTapped) }
                            .padding(.horizontal, FrameSpacing.screenMargin)
                    }
                    // Films whose official trailer plays on the virtual cinema's screen.
                    if index == min(2, feed.sections.count - 1), store.filter != .series {
                        TitleRow(
                            title: "Cinema Collection",
                            subtitle: "Official trailers that play on the virtual cinema's screen.",
                            titles: store.cinemaCollection
                        )
                    }
                }

                DiscoverFooter(showsAttribution: feed.featured.title.id.provider == .tmdb)
            }
            .transition(.opacity)
        } else if let message = store.errorMessage {
            EmptyStateView(symbol: "film", title: "Nothing to show yet", message: message) {
                Button("Try Again") { store.send(.retryButtonTapped) }
                    .buttonStyle(.frameGlass)
            }
            .padding(.top, 160)
            .padding(.horizontal, FrameSpacing.screenMargin)
        } else {
            DiscoverSkeleton()
                .transition(.opacity)
        }
    }
}

/// The wordmark and the All / Movies / TV Shows / Categories filters. Clear over the artwork at the
/// top; a glass bar once the page scrolls.
private struct DiscoverTopBar: View {
    let progress: CGFloat
    let filter: DiscoverFilter
    let onFilter: (DiscoverFilter) -> Void
    let onCategory: (Genre) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            FrameWordmark(size: 14)
            ScrollView(.horizontal) {
                HStack(spacing: FrameSpacing.xs) {
                    ForEach(DiscoverFilter.allCases) { option in
                        Button { onFilter(option) } label: {
                            FilterPill(text: option.label, isSelected: option == filter)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(option == filter ? .isSelected : [])
                    }
                    Menu {
                        ForEach(categories, id: \.self) { genre in
                            Button(genre.displayName) { onCategory(genre) }
                        }
                    } label: {
                        FilterPill(text: "Categories", isSelected: false, showsChevron: true)
                    }
                    .accessibilityLabel("Browse categories")
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .padding(.horizontal, FrameSpacing.screenMargin)
        .padding(.top, FrameSpacing.xxs)
        .padding(.bottom, FrameSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(FrameColor.canvas.opacity(0.6))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
                }
                .opacity(progress)
                .ignoresSafeArea(edges: .top)
        }
    }

    private var categories: [Genre] {
        filter == .series
            ? [.comedy, .drama, .crime, .scienceFiction, .animation, .mystery, .documentary, .reality, .family, .kids, .western]
            : [.action, .adventure, .animation, .comedy, .crime, .documentary, .drama, .family, .fantasy,
               .history, .horror, .music, .mystery, .romance, .scienceFiction, .thriller, .war, .western]
    }
}

private struct FilterPill: View {
    let text: String
    let isSelected: Bool
    var showsChevron = false

    var body: some View {
        HStack(spacing: 4) {
            Text(text)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(isSelected ? FrameColor.ink : FrameColor.textPrimary)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(Capsule().fill(isSelected ? FrameColor.ivory : Color.white.opacity(0.1)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(isSelected ? 0 : 0.12), lineWidth: 0.5))
        .animation(FrameMotion.snappy, value: isSelected)
        .tapMargin(5)
    }
}

private struct DiscoverFooter: View {
    var showsAttribution = false

    var body: some View {
        VStack(spacing: FrameSpacing.sm) {
            Text("FRAME learns from what you save, watch and rate.")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textTertiary)
                .multilineTextAlignment(.center)
            if showsAttribution {
                CatalogAttribution()
                    .padding(.top, FrameSpacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, FrameSpacing.xl)
    }
}

#if DEBUG
#Preview {
    DiscoverView(
        store: Store(initialState: DiscoverFeature.State(feed: PlaceholderFeed.discover)) {
            DiscoverFeature()
        } withDependencies: {
            $0.catalogClient = .sample
        }
    )
}
#endif

/// Discover's way into Blind Premiere.
private struct BlindPremiereEntry: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: FrameSpacing.md) {
                VStack(alignment: .leading, spacing: FrameSpacing.xxs) {
                    Text("Blind Premiere")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.rose)
                    Text("Pick a film by its story alone")
                        .frameFont(.title2)
                        .foregroundStyle(FrameColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("No titles, posters or stars until you choose.")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                }
                Spacer(minLength: FrameSpacing.xs)
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(FrameColor.ink)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(FrameColor.ivory))
                    .accessibilityHidden(true)
            }
            .padding(FrameSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    GeneratedArtwork(artwork: .generated(seed: "blind-premiere-entry"), seed: "blind-premiere-entry", isWide: true)
                        .opacity(0.4)
                    LinearGradient(colors: [FrameColor.canvas.opacity(0.92), FrameColor.canvas.opacity(0.55)], startPoint: .leading, endPoint: .trailing)
                }
                .clipShape(RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous))
            }
            .overlay(RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous).strokeBorder(FrameColor.hairlineStrong, lineWidth: 0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Choose a film from its story, then see what it was")
    }
}
