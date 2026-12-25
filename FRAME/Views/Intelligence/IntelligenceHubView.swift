import ComposableArchitecture
import SwiftUI

/// FRAME Intelligence: its features, what FRAME has learned on this iPhone and from what, and a reset.
struct IntelligenceHubView: View {
    @Bindable var store: StoreOf<IntelligenceHubFeature>

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.section) {
                ScreenHeader(
                    eyebrow: "FRAME Intelligence",
                    title: "What FRAME has learned",
                    subtitle: "Built on this iPhone from what you love, rate and watch. Your feedback and what FRAME learns stay here."
                )
                features
                noticed
                sources
                privacy
            }
            .padding(.horizontal, FrameSpacing.screenMargin)
            .padding(.top, FrameSpacing.md)
            .padding(.bottom, FrameLayout.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .background { CinematicBackground(intensity: .subtle) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { store.send(.task) }
        .alert($store.scope(state: \.alert, action: \.alert))
        .fullScreenCover(item: $store.scope(state: \.blindPremiere, action: \.blindPremiere)) { premiere in
            BlindPremiereView(store: premiere)
        }
    }

    // MARK: Features

    private var features: some View {
        let summary = store.summary
        return HubSection(title: "Features") {
            VStack(spacing: FrameSpacing.sm) {
                NavigationLink(state: CatalogPath.State.aftertaste(AftertasteHistoryFeature.State())) {
                    FeatureCard(
                        symbol: "hourglass",
                        title: "Aftertaste",
                        detail: summary.readyFollowUps > 0
                            ? "A week has passed: see how \(summary.readyFollowUps == 1 ? "a film sits" : "your films sit") now."
                            : summary.aftertasteCount > 0
                                ? "\(summary.aftertasteCount) film\(summary.aftertasteCount == 1 ? "" : "s") tracked: enjoyment right after vs. what lasted."
                                : "Answer a few questions after marking a movie watched, then again a week later.",
                        badge: summary.readyFollowUps > 0 ? "\(summary.readyFollowUps) ready" : nil
                    )
                }
                .buttonStyle(.pressable)
                NavigationLink(state: CatalogPath.State.predictionLab(PredictionLabFeature.State())) {
                    FeatureCard(
                        symbol: "scope",
                        title: "Prediction Lab",
                        detail: summary.predictionsEvaluated > 0
                            ? "\(summary.predictionsEvaluated) checked against your ratings, \(summary.predictionsSealed) still sealed."
                            : summary.predictionsSealed > 0
                                ? "\(summary.predictionsSealed) sealed prediction\(summary.predictionsSealed == 1 ? "" : "s") waiting for your rating."
                                : "Sealed guesses at your rating, checked only after you rate.",
                        badge: nil
                    )
                }
                .buttonStyle(.pressable)
                Button { store.send(.blindPremiereTapped) } label: {
                    FeatureCard(
                        symbol: "eye.slash",
                        title: "Blind Premiere",
                        detail: summary.blindAnswers > 0
                            ? "\(summary.blindAnswers) chosen blind. Pick more by story alone."
                            : "Choose a film by its story alone, then see what it was.",
                        badge: nil
                    )
                }
                .buttonStyle(.pressable)
            }
        }
    }

    // MARK: Noticed

    @ViewBuilder
    private var noticed: some View {
        let likes = store.taste.strongest(6)
        let dislikes = store.taste.strongest(3, positive: false)
        HubSection(title: "Noticed so far") {
            if !store.isLoaded {
                ProgressView()
                    .tint(FrameColor.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else if likes.isEmpty && dislikes.isEmpty {
                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    Text("Nothing learned yet")
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    Text("FRAME learns from your favorites, ratings, the titles you mark watched and your watchlist. Add a few and they'll show up here, with the titles behind each one.")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(FrameSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(likes.enumerated()), id: \.element.key) { index, preference in
                        PreferenceRow(preference: preference, isLast: index == likes.count - 1 && dislikes.isEmpty)
                    }
                    if !dislikes.isEmpty {
                        Text("Less your thing")
                            .frameFont(.eyebrow)
                            .foregroundStyle(FrameColor.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, FrameSpacing.md)
                            .padding(.bottom, FrameSpacing.xxs)
                        ForEach(Array(dislikes.enumerated()), id: \.element.key) { index, preference in
                            PreferenceRow(preference: preference, isLast: index == dislikes.count - 1)
                        }
                    }
                }
                .padding(.horizontal, FrameSpacing.md)
                .padding(.vertical, FrameSpacing.xs)
                .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)

                if !store.taste.excluded.isEmpty {
                    VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                        Text("Never shown")
                            .frameFont(.eyebrow)
                            .foregroundStyle(FrameColor.textTertiary)
                        FlowLayout(spacing: FrameSpacing.xs - 2) {
                            ForEach(store.taste.excluded.sorted(), id: \.self) { key in
                                TagChip(text: FeatureKey.label(for: key), systemImage: "nosign")
                            }
                        }
                    }
                    .padding(.top, FrameSpacing.xs)
                }

                Text("Learned by fixed, explainable rules from your own activity. Strength describes how many titles back each one — it isn't a score of the films.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Sources

    private var sources: some View {
        let picks = store.tasteProfile.favoriteGenres.count + store.tasteProfile.favoriteDirectors.count + store.tasteProfile.favoriteActors.count
        let watched = Set(store.viewingHistory.map(\.title.id)).count
        return HubSection(title: "What FRAME learns from") {
            VStack(spacing: 0) {
                HubRow(symbol: "heart.fill", label: "Favorites", value: "\(store.favorites.count)")
                HubRow(symbol: "star.fill", label: "Ratings", value: "\(store.ratings.count)")
                HubRow(symbol: "checkmark.circle.fill", label: "Watched titles", value: "\(watched)")
                HubRow(symbol: "bookmark.fill", label: "Watchlist", value: "\(store.watchlist.count)")
                HubRow(symbol: "person.crop.circle", label: "Profile picks", value: "\(picks)")
                HubRow(symbol: "hand.thumbsup.fill", label: "Feedback", value: "\(store.feedbackCount)", isLast: true)
            }
            .padding(.horizontal, FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }

    // MARK: Privacy

    private var privacy: some View {
        HubSection(title: "Privacy") {
            VStack(alignment: .leading, spacing: FrameSpacing.md) {
                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    PrivacyLine(symbol: "iphone", text: "Everything here is computed on this iPhone.")
                    PrivacyLine(symbol: "icloud.slash", text: "Nothing is sent to AI services: not your viewing, not your feedback.")
                    PrivacyLine(symbol: "person.2.slash", text: "Each profile on this iPhone keeps its own.")
                }
                Button(role: .destructive) {
                    store.send(.resetTapped)
                } label: {
                    Label("Reset FRAME Intelligence", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
            }
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }
}

// MARK: - Pieces

private struct HubSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text(title)
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

private struct PreferenceRow: View {
    let preference: Preference
    var isLast = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: FrameSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(FeatureKey.label(for: preference.key))
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    Text(preference.evidenceText)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: FrameSpacing.sm)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(FeatureKey.kindLabel(for: preference.key))
                        .frameFont(.eyebrow)
                        .foregroundStyle(preference.weight > 0 ? FrameColor.rose : FrameColor.textTertiary)
                    Text(preference.strengthLabel)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                }
                .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, FrameSpacing.sm)
            if !isLast {
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HubRow: View {
    let symbol: String
    let label: String
    let value: String
    var isLast = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: FrameSpacing.sm) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FrameColor.rose)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(label)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                Spacer()
                Text(value)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textPrimary)
                    .monospacedDigit()
            }
            .padding(.vertical, FrameSpacing.sm)
            if !isLast {
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PrivacyLine: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: FrameSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(text)
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
