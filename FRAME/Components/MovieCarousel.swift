import SwiftUI

/// A horizontally scrolling Discover row. Snaps to cards, asks for more titles as it nears its
/// end, and registers each card as a zoom-transition source.
struct MovieCarousel: View {
    let section: DiscoverSection
    var index: Int?
    let namespace: Namespace.ID
    var isLoadingMore = false
    var onSeeAll: (() -> Void)?
    /// Called when the row scrolls near its last card and more pages exist.
    var onReachEnd: (() -> Void)?
    let onSelect: (Recommendation, _ transitionID: String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(index: index, eyebrow: section.eyebrow, title: section.title)
                    .accessibilityHint(section.reason)
                if let onSeeAll {
                    Button(action: onSeeAll) { SeeAllLabel() }
                        .buttonStyle(.plain)
                        .accessibilityLabel("See all: \(section.title)")
                }
            }
            .padding(.horizontal, FrameSpacing.screenMargin)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(Array(section.items.enumerated()), id: \.element.id) { offset, item in
                        let transitionID = Self.transitionID(section: section, item: item)
                        Button {
                            onSelect(item, transitionID)
                        } label: {
                            card(for: item, rank: offset + 1)
                        }
                        .buttonStyle(.pressable)
                        .matchedTransitionSource(id: transitionID, in: namespace)
                        .onAppear {
                            if offset >= section.items.count - 4, section.nextPage != nil { onReachEnd?() }
                        }
                    }
                    if isLoadingMore {
                        ProgressView()
                            .tint(FrameColor.textTertiary)
                            .frame(width: 60, height: loadingHeight)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, FrameSpacing.xs) // room for card shadows
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)
        }
    }

    private var spacing: CGFloat {
        switch section.style {
        case .poster: 12
        case .landscape: 14
        case .ranked: 6
        }
    }

    private var loadingHeight: CGFloat {
        switch section.style {
        case .poster: FrameLayout.carouselPosterWidth / FrameLayout.posterAspect
        case .landscape: FrameLayout.landscapeCardWidth * 9 / 16
        case .ranked: 168
        }
    }

    @ViewBuilder
    private func card(for item: Recommendation, rank: Int) -> some View {
        switch section.style {
        case .poster:
            MoviePosterCard(title: item.title)
        case .landscape:
            LandscapeTitleCard(recommendation: item)
        case .ranked:
            RankedTitleCard(rank: rank, title: item.title)
        }
    }

    static func transitionID(section: DiscoverSection, item: Recommendation) -> String {
        "\(section.id)/\(item.id)"
    }
}

#if DEBUG
#Preview {
    @Previewable @Namespace var namespace
    ScrollView {
        VStack(spacing: 40) {
            MovieCarousel(section: PlaceholderFeed.directorNolan, index: 1, namespace: namespace) { _, _ in }
            MovieCarousel(section: PlaceholderFeed.frameRecommends, index: 2, namespace: namespace) { _, _ in }
        }
    }
    .background(FrameColor.canvas)
}
#endif
