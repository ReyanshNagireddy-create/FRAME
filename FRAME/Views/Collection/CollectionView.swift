import ComposableArchitecture
import SwiftUI

/// A paginated poster grid. The next page loads as the viewer nears the end.
struct CollectionView: View {
    let store: StoreOf<CollectionFeature>

    private let columns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                ScreenHeader(eyebrow: "Collection", title: store.title, subtitle: store.subtitle)

                if store.items.isEmpty, let message = store.errorMessage {
                    EmptyStateView(symbol: "film.stack", title: "Couldn't load this list", message: message) {
                        Button("Try Again") { store.send(.retryButtonTapped) }
                            .buttonStyle(.frameGlass)
                    }
                    .padding(.top, FrameSpacing.xl)
                } else if store.items.isEmpty, !store.isLoading, store.page > 0 {
                    EmptyStateView(symbol: "film.stack", title: "Nothing here yet", message: "The catalog has no titles for this list right now.")
                        .padding(.top, FrameSpacing.xl)
                } else {
                    LazyVGrid(columns: columns, spacing: FrameSpacing.lg) {
                        ForEach(store.items) { title in
                            NavigationLink(state: CatalogPath.State.title(title)) {
                                MoviePosterCard(title: title, width: nil)
                            }
                            .buttonStyle(.pressable)
                            .onAppear { store.send(.itemAppeared(title.id)) }
                        }
                    }

                    if store.isLoading {
                        ProgressView()
                            .tint(FrameColor.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, FrameSpacing.lg)
                    } else if let message = store.errorMessage {
                        VStack(spacing: FrameSpacing.sm) {
                            Text(message)
                                .frameFont(.caption)
                                .foregroundStyle(FrameColor.textSecondary)
                                .multilineTextAlignment(.center)
                            Button("Load more") { store.send(.retryButtonTapped) }
                                .buttonStyle(.frameGlass)
                        }
                        .frame(maxWidth: .infinity)
                    } else if store.page >= store.totalPages, !store.items.isEmpty {
                        CatalogAttribution()
                            .padding(.top, FrameSpacing.md)
                    }
                }
            }
            .padding(.horizontal, FrameSpacing.screenMargin)
            .padding(.top, FrameSpacing.md)
            .padding(.bottom, FrameSpacing.xxl)
        }
        .scrollIndicators(.hidden)
        .background { CinematicBackground(intensity: .subtle) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { store.send(.task) }
    }
}
