import ComposableArchitecture
import SwiftUI

struct UpcomingView: View {
    @Bindable var store: StoreOf<UpcomingFeature>

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            ZStack {
                CinematicBackground(intensity: .subtle)
                ScrollView {
                    VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                        ScreenHeader(
                            eyebrow: "Release calendar",
                            title: "Upcoming",
                            subtitle: "Theatrical releases in your region, series premieres and new episodes of shows you saved. Dates as listed by TMDB."
                        )
                        FilterPills(options: MediaFilter.allCases, selection: $store.filter) { $0.label }

                        if store.isEmpty, store.isLoading || !store.hasLoaded {
                            SectionLoadingPlaceholder(height: 260)
                        } else if store.isEmpty, let message = store.errorMessage {
                            EmptyStateView(symbol: "calendar.badge.exclamationmark", title: "The calendar didn't load", message: message) {
                                Button("Try Again") { store.send(.refreshPulled) }
                                    .buttonStyle(.frameGlass)
                            }
                            .padding(.top, FrameSpacing.xl)
                        } else if store.isEmpty {
                            emptyState
                        } else {
                            timeline
                            CatalogAttribution()
                                .padding(.top, FrameSpacing.md)
                        }
                    }
                    .padding(.horizontal, FrameSpacing.screenMargin)
                    .padding(.top, FrameSpacing.md)
                    .padding(.bottom, FrameLayout.tabBarClearance)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.send(.refreshPulled).finish() }
            }
            .frameTopEdgeFade()
            .toolbar(.hidden, for: .navigationBar)
        } destination: { pathStore in
            CatalogDestination(store: pathStore)
        }
        .task { store.send(.task) }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !store.visibleEpisodes.isEmpty {
                Text("New episodes")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                    .padding(.bottom, FrameSpacing.sm)
                ForEach(store.visibleEpisodes) { episode in
                    Button {
                        store.send(.episodeTapped(episode))
                    } label: {
                        EpisodeCard(episode: episode)
                    }
                    .buttonStyle(.pressable)
                    .padding(.bottom, FrameSpacing.sm)
                }
            }
            if !store.visibleReleases.isEmpty {
                Text("Premieres")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                    .padding(.vertical, FrameSpacing.sm)
                ForEach(store.visibleReleases) { release in
                    Button {
                        store.send(.releaseTapped(release))
                    } label: {
                        ReleaseTimelineCard(release: release, showsRailBelow: release.id != store.visibleReleases.last?.id)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: FrameSpacing.xl) {
            EmptyStateView(
                symbol: "calendar.badge.clock",
                title: "Nothing dated yet",
                message: "When the catalog lists a release date for a film in your region, or a new episode of a show you saved, it appears here. FRAME never guesses dates."
            )
            .padding(.top, FrameSpacing.xl)

            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                if store.following.isEmpty {
                    Text("Follow actors & directors")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                    Text("Tap Follow on a director's or actor's page, and their dated upcoming films will appear here.")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Including upcoming films from")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                    FlowLayout(spacing: FrameSpacing.xs - 2) {
                        ForEach(store.following, id: \.self) { name in
                            TagChip(text: name, systemImage: "person.fill")
                        }
                    }
                }
            }
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.5)
        }
    }
}

#Preview {
    UpcomingView(store: Store(initialState: UpcomingFeature.State()) { UpcomingFeature() })
}
