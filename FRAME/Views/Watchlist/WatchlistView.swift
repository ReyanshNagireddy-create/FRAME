import ComposableArchitecture
import SwiftUI

/// The watchlist, opened from Profile → My Library. Titles open in the surrounding navigation stack.
struct WatchlistView: View {
    @Bindable var store: StoreOf<WatchlistFeature>

    private let columns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
    ]

    var body: some View {
        ZStack {
            CinematicBackground(intensity: .subtle)
            ScrollView {
                VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                    ScreenHeader(eyebrow: countLabel, title: "Watchlist")

                    if store.items.isEmpty {
                        EmptyStateView(
                            symbol: "bookmark",
                            title: "Nothing saved yet",
                            message: "Tap + on anything in Discover and it will wait for you here."
                        ) {
                            Button("Explore Discover") { store.send(.exploreButtonTapped) }
                                .buttonStyle(.frameGlass)
                        }
                        .padding(.top, FrameSpacing.xxl)
                    } else {
                        FilterPills(options: MediaFilter.allCases, selection: $store.filter) { $0.label }
                        grid
                    }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.top, FrameSpacing.md)
                .padding(.bottom, FrameLayout.tabBarClearance)
            }
            .scrollIndicators(.hidden)
        }
        .frameTopEdgeFade()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { store.send(.task) }
    }

    private var countLabel: String? {
        guard !store.items.isEmpty else { return nil }
        let count = store.items.count
        return "\(count) \(count == 1 ? "title" : "titles") saved"
    }

    @ViewBuilder
    private var grid: some View {
        if store.visibleItems.isEmpty {
            Text(store.filter == .series ? "No TV shows saved yet." : "No movies saved yet.")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, FrameSpacing.xl)
        } else {
            LazyVGrid(columns: columns, spacing: FrameSpacing.lg) {
                ForEach(store.visibleItems) { item in
                    NavigationLink(state: CatalogPath.State.title(item.title)) {
                        MoviePosterCard(title: item.title, width: nil)
                    }
                    .buttonStyle(.pressable)
                    .contextMenu {
                        Button(role: .destructive) {
                            store.send(.removeButtonTapped(item.id), animation: FrameMotion.smooth)
                        } label: {
                            Label("Remove from Watchlist", systemImage: "minus.circle")
                        }
                    }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
    }
}

#Preview {
    WatchlistView(store: Store(initialState: WatchlistFeature.State()) { WatchlistFeature() })
}
