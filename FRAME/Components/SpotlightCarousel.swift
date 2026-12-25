import SwiftUI

/// The top of Discover: swipeable poster cards for what's trending, each with its genres, rating
/// and the two actions that matter — details and the watchlist. The next card peeks in so the
/// carousel invites a swipe.
struct SpotlightCarousel: View {
    let items: [Recommendation]
    @Binding var selection: Recommendation.ID?
    let isSaved: (Title) -> Bool
    let namespace: Namespace.ID
    let onOpen: (Recommendation, _ transitionID: String) -> Void
    let onToggleWatchlist: (Title) -> Void

    static func transitionID(for item: Recommendation) -> String { "spotlight/\(item.id)" }

    var body: some View {
        VStack(spacing: FrameSpacing.sm) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: FrameSpacing.sm) {
                    ForEach(items) { item in
                        SpotlightCard(
                            recommendation: item,
                            isSaved: isSaved(item.title),
                            onOpen: { onOpen(item, Self.transitionID(for: item)) },
                            onToggleWatchlist: { onToggleWatchlist(item.title) }
                        )
                        .matchedTransitionSource(id: Self.transitionID(for: item), in: namespace)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            min(width * 0.64, 280)
                        }
                        .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection)
            .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)

            if items.count > 1 {
                PageDots(count: items.count, current: items.firstIndex { $0.id == selection } ?? 0)
            }
        }
    }
}

private struct SpotlightCard: View {
    let recommendation: Recommendation
    let isSaved: Bool
    let onOpen: () -> Void
    let onToggleWatchlist: () -> Void

    private var title: Title { recommendation.title }

    var body: some View {
        VStack(spacing: 0) {
            PosterArtwork(title: title)
                .aspectRatio(FrameLayout.posterAspect, contentMode: .fit)
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)

            VStack(spacing: FrameSpacing.sm) {
                Text(detailLine)
                    .scaledFont(size: 13, weight: .semibold)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(FrameColor.textSecondary)
                    .lineLimit(1)
                AdaptiveRow(spacing: FrameSpacing.xs) {
                    Button(action: onOpen) {
                        Label("Details", systemImage: "info.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.framePrimary)
                    Button(action: onToggleWatchlist) {
                        Label(isSaved ? "Saved" : "Save", systemImage: isSaved ? "checkmark" : "plus")
                            .contentTransition(.symbolEffect(.replace))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.frameGlass)
                    .sensoryFeedback(trigger: isSaved) { _, saved in saved ? .success : .impact(weight: .light) }
                    .accessibilityLabel(isSaved ? "Remove \(title.name) from Watchlist" : "Add \(title.name) to Watchlist")
                }
                .controlSize(.small)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .padding(FrameSpacing.sm)
            .background(.ultraThinMaterial)
            .background(FrameColor.surface.opacity(0.55))
        }
        .clipShape(.frameRounded(FrameRadius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title.accessibilitySummary)
    }

    /// "Action · Adventure · ★ 8.2"
    private var detailLine: String {
        var parts = title.genres.prefix(2).map(\.displayName)
        if parts.isEmpty, let year = title.yearText { parts.append(year) }
        if let rating = title.rating, rating.isMeaningful { parts.append("★ \(rating.averageText)") }
        return parts.joined(separator: " · ")
    }
}

/// Small page indicators under a carousel.
struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? FrameColor.ivory : FrameColor.ivory.opacity(0.28))
                    .frame(width: index == current ? 16 : 6, height: 6)
            }
        }
        .animation(FrameMotion.snappy, value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}
