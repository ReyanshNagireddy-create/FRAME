import ComposableArchitecture
import Kingfisher
import SwiftUI

/// A season's episodes with air dates and watch progress. Episode synopses are hidden until the
/// viewer reveals them.
struct SeasonDetailView: View {
    let store: StoreOf<SeasonDetailFeature>

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                ScreenHeader(eyebrow: store.series.name, title: store.summary.name, subtitle: subtitle)

                if let details = store.details {
                    if !details.summary.overview.isEmpty {
                        Text(details.summary.overview)
                            .frameFont(.body)
                            .foregroundStyle(FrameColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if details.episodes.isEmpty {
                        Text("TMDB hasn't listed episodes for this season yet.")
                            .frameFont(.callout)
                            .foregroundStyle(FrameColor.textTertiary)
                    } else {
                        LazyVStack(spacing: FrameSpacing.sm) {
                            ForEach(details.episodes) { episode in
                                EpisodeRow(
                                    episode: episode,
                                    isRevealed: store.revealedEpisodes.contains(episode.id),
                                    isWatched: store.state.isWatched(episode),
                                    onReveal: { store.send(.revealEpisodeTapped(episode.id), animation: FrameMotion.smooth) },
                                    onToggleWatched: { store.send(.episodeWatchedToggled(episode), animation: FrameMotion.snappy) }
                                )
                            }
                        }
                    }
                    CatalogAttribution()
                        .padding(.top, FrameSpacing.lg)
                } else if let message = store.errorMessage {
                    EmptyStateView(symbol: "tv", title: "Episodes didn't load", message: message) {
                        Button("Try Again") { store.send(.retryButtonTapped) }
                            .buttonStyle(.frameGlass)
                    }
                } else {
                    SectionLoadingPlaceholder(height: 240)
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

    private var subtitle: String? {
        var parts: [String] = []
        if let date = store.summary.airDate { parts.append("Premiered \(date.formatted(.dateTime.month(.wide).day().year()))") }
        if let count = store.details?.episodes.count ?? store.summary.episodeCount {
            parts.append("\(count) \(count == 1 ? "episode" : "episodes")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct EpisodeRow: View {
    let episode: Episode
    let isRevealed: Bool
    let isWatched: Bool
    let onReveal: () -> Void
    let onToggleWatched: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            HStack(alignment: .top, spacing: FrameSpacing.sm) {
                ZStack {
                    Rectangle().fill(FrameColor.surfaceRaised)
                    if let url = episode.still?.small {
                        KFImage(url).resizable().cancelOnDisappear(true).aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "film")
                            .foregroundStyle(FrameColor.textTertiary)
                    }
                }
                .frame(width: 112, height: 63)
                .clipShape(.frameRounded(FrameRadius.xs))

                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.codeText)
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.rose)
                    Text(episode.name ?? "Title not announced")
                        .frameFont(.headline)
                        .foregroundStyle(episode.name == nil ? FrameColor.textTertiary : FrameColor.textPrimary)
                        .lineLimit(3)
                    Text(meta)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                }
                Spacer(minLength: 0)
                if isAired {
                    Button(action: onToggleWatched) {
                        Image(systemName: isWatched ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(isWatched ? FrameColor.rose : FrameColor.textTertiary)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isWatched ? "Mark \(episode.codeText) unwatched" : "Mark \(episode.codeText) watched")
                }
            }

            if !episode.overview.isEmpty {
                if isRevealed {
                    Text(episode.overview)
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .onTapGesture(perform: onReveal)
                } else {
                    Button(action: onReveal) {
                        Label("Show synopsis", systemImage: "eye")
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textTertiary)
                            .tapMargin(12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(FrameSpacing.sm)
        .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.5)
    }

    private var isAired: Bool {
        guard let date = episode.airDate else { return false }
        return date <= Date()
    }

    private var meta: String {
        var parts: [String] = []
        if let date = episode.airDate {
            parts.append(date.formatted(.dateTime.month(.abbreviated).day().year()))
        } else {
            parts.append("Air date not announced")
        }
        if let runtime = episode.runtimeMinutes { parts.append("\(runtime)m") }
        return parts.joined(separator: " · ")
    }
}
