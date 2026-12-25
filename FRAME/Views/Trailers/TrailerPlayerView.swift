import ComposableArchitecture
import SwiftUI

/// The in-app trailer screen: YouTube's official player on black, a close button outside it, and
/// the film's other trailers. Rotates to landscape.
struct TrailerPlayerView: View {
    let store: StoreOf<TrailerPlayerFeature>
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if isLandscape {
                ZStack(alignment: .topLeading) {
                    player.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 56)
                    closeButton.padding(FrameSpacing.sm)
                }
            } else {
                VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                    header
                    player
                    if store.trailers.count > 1 { trailerList }
                    Spacer(minLength: 0)
                    Text("Plays from YouTube, in FRAME.")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.vertical, FrameSpacing.sm)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(isLandscape)
        .allowsLandscape()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: FrameSpacing.sm) {
            closeButton
            VStack(alignment: .leading, spacing: 2) {
                Text(store.filmName)
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(1)
                if let selected = store.selected {
                    Text(selected.name)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var closeButton: some View {
        Button { store.send(.closeTapped) } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(FrameColor.textPrimary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.12)))
                .tapMargin(4)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Close trailer")
    }

    /// YouTube's player at 16:9, never covered: the loading spinner shows only until it's ready,
    /// and an error replaces it rather than sitting on top.
    private var player: some View {
        ZStack {
            Color.black
            if let trailer = store.selected {
                YouTubeTrailerPlayer(videoKey: trailer.youtubeKey, autoplay: true, reloadToken: store.reloadToken) { state in
                    store.send(.playerStateChanged(state))
                }
                .opacity(isFailed ? 0 : 1)
            }
            if store.playerState == .loading {
                ProgressView()
                    .tint(FrameColor.textSecondary)
                    .allowsHitTesting(false)
            }
            if case let .failed(error) = store.playerState {
                TrailerErrorView(error: error, onRetry: { store.send(.retryTapped) }, onYouTube: { store.send(.watchOnYouTubeTapped) })
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: isLandscape ? 0 : FrameRadius.md, style: .continuous))
    }

    private var isFailed: Bool {
        if case .failed = store.playerState { true } else { false }
    }

    private var trailerList: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text("More videos")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            ScrollView {
                VStack(spacing: FrameSpacing.xs) {
                    ForEach(store.trailers) { trailer in
                        Button { store.send(.trailerSelected(trailer.id)) } label: {
                            HStack(spacing: FrameSpacing.sm) {
                                AsyncImage(url: trailer.thumbnailURL) { image in
                                    image.resizable().aspectRatio(contentMode: .fill)
                                } placeholder: {
                                    Color.white.opacity(0.06)
                                }
                                .frame(width: 96, height: 54)
                                .clipShape(RoundedRectangle(cornerRadius: FrameRadius.xs, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(trailer.name)
                                        .frameFont(.callout)
                                        .foregroundStyle(FrameColor.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(trailer.kind)
                                        .frameFont(.caption)
                                        .foregroundStyle(FrameColor.textTertiary)
                                }
                                Spacer(minLength: 0)
                                if trailer.id == store.selectedID {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .foregroundStyle(FrameColor.rose)
                                        .accessibilityLabel("Playing")
                                }
                            }
                            .padding(FrameSpacing.xs)
                            .background(
                                RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                                    .fill(trailer.id == store.selectedID ? Color.white.opacity(0.08) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// Why a trailer can't play, with what the viewer can do about it.
struct TrailerErrorView: View {
    let error: TrailerPlaybackError
    let onRetry: () -> Void
    let onYouTube: () -> Void

    var body: some View {
        VStack(spacing: FrameSpacing.sm) {
            Image(systemName: error == .network ? "wifi.slash" : "play.slash")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(FrameColor.textSecondary)
                .accessibilityHidden(true)
            Text(error.title)
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
                .multilineTextAlignment(.center)
            Text(error.message)
                .frameFont(.caption)
                .foregroundStyle(FrameColor.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: FrameSpacing.xs) {
                if error.canRetry {
                    Button("Try Again", action: onRetry).buttonStyle(.frameGlass)
                }
                if error.offersYouTube {
                    Button("Watch on YouTube", action: onYouTube).buttonStyle(.frameGlass)
                }
            }
        }
        .padding(FrameSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}
