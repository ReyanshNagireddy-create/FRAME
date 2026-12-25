import ComposableArchitecture
import Kingfisher
import SwiftUI

/// Routes a pushed catalog screen to its view. Used by every tab's navigation stack.
struct CatalogDestination: View {
    let store: StoreOf<CatalogPath>
    var namespace: Namespace.ID?

    var body: some View {
        switch store.state {
        case .title:
            if let store = store.scope(state: \.title, action: \.title) {
                if let namespace {
                    TitleDetailView(store: store)
                        .frameZoomTransition(sourceID: store.transitionID, in: namespace)
                } else {
                    TitleDetailView(store: store)
                }
            }
        case .person:
            if let store = store.scope(state: \.person, action: \.person) {
                PersonDetailView(store: store)
            }
        case .season:
            if let store = store.scope(state: \.season, action: \.season) {
                SeasonDetailView(store: store)
            }
        case .collection:
            if let store = store.scope(state: \.collection, action: \.collection) {
                CollectionView(store: store)
            }
        case .intelligence:
            if let store = store.scope(state: \.intelligence, action: \.intelligence) {
                IntelligenceHubView(store: store)
            }
        case .aftertaste:
            if let store = store.scope(state: \.aftertaste, action: \.aftertaste) {
                AftertasteHistoryView(store: store)
            }
        case .predictionLab:
            if let store = store.scope(state: \.predictionLab, action: \.predictionLab) {
                PredictionLabView(store: store)
            }
        case .watchlist:
            if let store = store.scope(state: \.watchlist, action: \.watchlist) {
                WatchlistView(store: store)
            }
        }
    }
}

/// A round headshot, or initials when the catalog has no photo.
struct PersonAvatar: View {
    let person: PersonSummary
    var diameter: CGFloat = 64
    var prefersLarge = false

    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [FrameColor.burgundyDeep, FrameColor.surfaceRaised],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            Text(initials)
                .font(.system(size: diameter * 0.34, weight: .semibold, design: .rounded))
                .foregroundStyle(FrameColor.textSecondary)
            if let url = prefersLarge ? person.profile?.large : person.profile?.small {
                KFImage(url)
                    .resizable()
                    .fade(duration: 0.25)
                    .cancelOnDisappear(true)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: diameter, height: diameter)
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(FrameColor.hairline, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }

    private var initials: String {
        person.name
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
    }
}

/// A titled, horizontally scrolling row of posters that push the title's page.
struct TitleRow: View {
    let title: String
    var subtitle: String?
    let titles: [Title]
    var seeAll: CatalogPath.State?

    var body: some View {
        if !titles.isEmpty {
            VStack(alignment: .leading, spacing: FrameSpacing.md) {
                HStack(alignment: .firstTextBaseline) {
                    SectionHeader(title: title, subtitle: subtitle)
                    if let seeAll {
                        NavigationLink(state: seeAll) {
                            SeeAllLabel()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(titles) { item in
                            NavigationLink(state: CatalogPath.State.title(item)) {
                                MoviePosterCard(title: item, width: 116)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.bottom, FrameSpacing.md)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)
            }
        }
    }
}

struct SeeAllLabel: View {
    var body: some View {
        HStack(spacing: 3) {
            Text("See All")
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
        }
        .scaledFont(size: 14, weight: .medium)
        .foregroundStyle(FrameColor.textSecondary)
        .padding(.vertical, FrameSpacing.xs)
        .contentShape(Rectangle())
    }
}

/// An audience score with its source and vote count, e.g. "★ 8.1 TMDB · 12K votes".
struct CommunityRatingChip: View {
    let rating: CommunityRating

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "star.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FrameColor.star)
            Text(rating.averageText)
                .foregroundStyle(FrameColor.textPrimary)
                .monospacedDigit()
            Text("\(rating.source) · \(rating.voteCountText) votes")
                .foregroundStyle(FrameColor.textTertiary)
        }
        .frameFont(.caption)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(FrameColor.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rated \(rating.averageText) out of 10 by \(rating.voteCountText) \(rating.source) members")
    }
}

/// A quiet loading row for sections that arrive after the page opens.
struct SectionLoadingPlaceholder: View {
    var height: CGFloat = 160

    var body: some View {
        RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
            .fill(Color.white.opacity(0.04))
            .frame(height: height)
            .overlay { ProgressView().tint(FrameColor.textTertiary) }
            .accessibilityLabel("Loading")
    }
}

/// The attribution TMDB's terms require wherever its data appears.
struct CatalogAttribution: View {
    var body: some View {
        Text("Film and series data from TMDB. FRAME uses the TMDB API but is not endorsed or certified by TMDB.")
            .frameFont(.caption)
            .foregroundStyle(FrameColor.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, FrameSpacing.lg)
    }
}
