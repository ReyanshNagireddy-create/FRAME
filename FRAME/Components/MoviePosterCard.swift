import SwiftUI

/// Portrait poster with a compact caption: title, year and audience rating.
struct MoviePosterCard: View {
    let title: Title
    /// Fixed width for carousels; `nil` fills the proposed width (grids).
    var width: CGFloat? = FrameLayout.carouselPosterWidth
    var showsCaption = true

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xs) {
            PosterArtwork(title: title)
                .aspectRatio(FrameLayout.posterAspect, contentMode: .fit)
                .frame(width: width)
                .clipShape(.frameRounded(FrameRadius.sm))
                .overlay {
                    RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.28), radius: 8, y: 5)

            if showsCaption {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.name)
                        .scaledFont(size: 14, weight: .semibold)
                        .foregroundStyle(FrameColor.textPrimary)
                        // Grid rows can grow; a carousel's cards all keep one height.
                        .lineLimit(width == nil || typeSize.isAccessibilitySize ? 2 : 1, reservesSpace: width != nil && typeSize.isAccessibilitySize)
                    TitleMetaLine(title: title)
                }
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(title: title))
        .accessibilityAddTraits(.isButton)
    }
}

/// "2021 · ★ 8.2". Unknown parts are left out.
struct TitleMetaLine: View {
    let title: Title

    var body: some View {
        HStack(spacing: 5) {
            Group {
                if title.isSeries, let year = title.yearText {
                    ViewThatFits(in: .horizontal) {
                        Text("Series · \(year)")
                        Text("TV · \(year)")
                    }
                } else {
                    Text(title.isSeries ? "Series" : (title.yearText ?? "Film"))
                }
            }
            .foregroundStyle(FrameColor.textSecondary)
            if let rating = title.rating, rating.isMeaningful {
                HStack(spacing: 2) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(FrameColor.star)
                    Text(rating.averageText)
                        .foregroundStyle(FrameColor.textSecondary)
                        .monospacedDigit()
                }
                .fixedSize()
            }
        }
        .scaledFont(size: 12, weight: .medium, relativeTo: .caption)
        .lineLimit(1)
    }
}

/// Wide backdrop card with the title set on the image.
struct LandscapeTitleCard: View {
    let recommendation: Recommendation
    var width: CGFloat = FrameLayout.landscapeCardWidth

    private var title: Title { recommendation.title }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PosterArtwork(title: title, composition: .backdrop)
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0), location: 0.35),
                    .init(color: .black.opacity(0.78), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(title.name)
                    .scaledFont(size: 17, weight: .bold, relativeTo: .headline)
                    .tracking(-0.3)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                TitleMetaLine(title: title)
                    .environment(\.colorScheme, .dark)
            }
            .padding(FrameSpacing.sm + 2)
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(.frameRounded(FrameRadius.md))
        .overlay {
            RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(title: title))
        .accessibilityAddTraits(.isButton)
    }
}

/// A top-ten entry: a large rank numeral with the poster set against it.
struct RankedTitleCard: View {
    let rank: Int
    let title: Title
    var posterWidth: CGFloat = 112

    var body: some View {
        HStack(alignment: .bottom, spacing: -22) {
            Text("\(rank)")
                .font(.system(size: 118, weight: .black, design: .rounded))
                .tracking(-8)
                .foregroundStyle(
                    LinearGradient(
                        colors: [FrameColor.ivory, FrameColor.ivory.opacity(0.28)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .frame(minWidth: rank >= 10 ? 104 : 58, alignment: .trailing)
                .offset(y: 18)
                .accessibilityHidden(true)
            PosterArtwork(title: title)
                .frame(width: posterWidth, height: posterWidth / FrameLayout.posterAspect)
                .clipShape(.frameRounded(FrameRadius.sm))
                .overlay {
                    RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(rank): \(accessibilityText(title: title))")
        .accessibilityAddTraits(.isButton)
    }
}

private func accessibilityText(title: Title) -> String {
    var text = title.accessibilitySummary
    if let rating = title.rating, rating.isMeaningful {
        text += ", rated \(rating.averageText) out of 10 on \(rating.source)"
    }
    return text
}

#if DEBUG
#Preview {
    ScrollView {
        VStack(alignment: .leading, spacing: 32) {
            MoviePosterCard(title: PlaceholderCatalog.title("arrival"))
            LandscapeTitleCard(recommendation: PlaceholderFeed.discover.sections[2].items[0])
            RankedTitleCard(rank: 1, title: PlaceholderCatalog.title("dune-part-two"))
        }
        .padding()
    }
    .background(FrameColor.canvas)
}
#endif
