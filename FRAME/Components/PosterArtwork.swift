import Kingfisher
import SwiftUI

/// Artwork for a title: the official poster or backdrop whenever TMDB has one.
///
/// While official art downloads, a neutral shimmer holds its place. Generated art (an abstract
/// one-sheet with typeset credits) appears only when official art is genuinely unavailable: the
/// title has none, or its image failed to download. A backdrop slot whose title has no backdrop
/// uses the official poster before falling back to generated art.
struct PosterArtwork: View {
    enum Composition {
        case poster
        case backdrop
    }

    let title: Title
    var composition: Composition = .poster
    /// Typeset title/credit on generated posters. Ignored for real artwork and tiny sizes.
    var showsTypography = true

    /// An image that failed to download (not merely cancelled by scrolling away).
    @State private var failedURL: URL?
    @Environment(\.artworkReloads) private var artworkReloads
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            let rendition = rendition(forWidth: proxy.size.width)
            ZStack {
                if let rendition, rendition.url != failedURL {
                    let url = rendition.url
                    KFImage(url)
                        .setProcessor(rendition.processor(scale: displayScale))
                        .placeholder { ArtworkLoadingPlaceholder() }
                        .onFailure { error in
                            // Scrolling away cancels downloads; only a real failure means the art is unavailable.
                            guard !error.isTaskCancelled else { return }
                            failedURL = url
                        }
                        .resizable()
                        .fade(duration: 0.25)
                        .cancelOnDisappear(true)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    generated(width: proxy.size.width)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        // Back online: the official artwork gets another chance.
        .onChange(of: artworkReloads) { failedURL = nil }
    }

    /// The official image for a slot, if TMDB has one: a backdrop slot falls back to the poster.
    static func officialImage(for title: Title, composition: Composition) -> RemoteImage? {
        switch composition {
        case .poster: title.artwork.poster
        case .backdrop: title.artwork.backdrop ?? title.artwork.poster
        }
    }

    private func rendition(forWidth width: CGFloat) -> Rendition? {
        guard let image = Self.officialImage(for: title, composition: composition) else { return nil }
        // A poster standing in for a missing backdrop is still a poster.
        let kind: Composition = title.artwork.backdrop == nil ? .poster : composition
        return Self.rendition(of: image, kind: kind, width: width)
    }

    /// The file to download for a slot, and how large to decode it.
    struct Rendition: Equatable {
        let url: URL
        /// Set where the slot is much smaller than the file, so lists of thumbnails stay light.
        var decodedWidth: CGFloat?

        func processor(scale: CGFloat) -> any ImageProcessor {
            guard let decodedWidth else { return DefaultImageProcessor.default }
            return DownsamplingImageProcessor(size: CGSize(width: decodedWidth * scale, height: decodedWidth * 1.5 * scale))
        }
    }

    /// Sharp on a 3x screen without downloading or decoding much more than the slot shows. Sizes
    /// come in steps, so a slot that stretches or animates keeps the same image.
    static func rendition(of image: RemoteImage, kind: Composition, width: CGFloat) -> Rendition {
        switch kind {
        case .poster:
            switch width {
            case ...60: Rendition(url: image.small, decodedWidth: 60)
            case ...130: Rendition(url: image.small)
            case ...180: Rendition(url: image.medium)
            default: Rendition(url: image.large)
            }
        case .backdrop:
            Rendition(url: width > 420 ? image.large : image.small)
        }
    }

    @ViewBuilder
    private func generated(width: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            GeneratedArtwork(artwork: title.artwork, seed: title.id.value, isWide: composition == .backdrop)
            FilmGrain(opacity: 0.32)
            if composition == .poster, showsTypography, width >= 90 {
                PosterTypography(title: title, width: width)
            }
        }
    }
}

extension EnvironmentValues {
    /// Changes when the network comes back, so artwork that failed offline is asked for again.
    @Entry var artworkReloads = 0
}

/// A neutral, softly shimmering tile shown while official artwork downloads.
struct ArtworkLoadingPlaceholder: View {
    var body: some View {
        Rectangle()
            .fill(FrameColor.surfaceRaised)
            .shimmering()
            .accessibilityHidden(true)
    }
}

/// Typeset credits on a generated one-sheet, scaled to the poster's width.
private struct PosterTypography: View {
    let title: Title
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [.black.opacity(0), .black.opacity(0.62)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: width * 0.03) {
                Text(title.directors.first ?? "")
                    .font(.system(size: width * 0.05, weight: .semibold))
                    .tracking(width * 0.012)
                    .textCase(.uppercase)
                    .foregroundStyle(FrameColor.textPrimary.opacity(0.72))
                    .lineLimit(1)
                Text(title.name)
                    .font(.system(size: width * 0.118, weight: .regular, design: .serif))
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(width * 0.085)

            Text(title.yearText ?? "")
                .font(.system(size: width * 0.05, weight: .medium).monospacedDigit())
                .tracking(width * 0.01)
                .foregroundStyle(FrameColor.textPrimary.opacity(0.6))
                .padding(width * 0.085)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .dynamicTypeSize(.large)
    }
}

#if DEBUG
#Preview {
    HStack(spacing: 16) {
        PosterArtwork(title: PlaceholderCatalog.title("dune-part-two"))
            .frame(width: 150, height: 225)
            .clipShape(.rect(cornerRadius: 10))
        PosterArtwork(title: PlaceholderCatalog.title("in-the-mood-for-love"))
            .frame(width: 150, height: 225)
            .clipShape(.rect(cornerRadius: 10))
    }
    .padding()
    .background(FrameColor.canvas)
}
#endif
