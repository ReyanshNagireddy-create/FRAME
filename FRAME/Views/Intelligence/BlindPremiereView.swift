import ComposableArchitecture
import SwiftUI

/// Blind Premiere: the story without its title, a choice, then the reveal.
struct BlindPremiereView: View {
    @Bindable var store: StoreOf<BlindPremiereFeature>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            CinematicBackground().ignoresSafeArea()
            VStack(spacing: FrameSpacing.md) {
                topBar
                switch store.phase {
                case .loading:
                    Spacer()
                    ProgressView().tint(FrameColor.textSecondary)
                    Text("Finding films you haven't seen…")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                    Spacer()
                case let .failed(message):
                    Spacer()
                    EmptyStateView(symbol: "film.stack", title: "No premiere right now", message: message) {
                        Button("Try Again") { store.send(.retryTapped) }
                            .buttonStyle(.frameGlass)
                    }
                    Spacer()
                case .choosing, .revealed:
                    if let card = store.current { session(card) }
                case .finished:
                    finished
                }
            }
            .padding(.horizontal, FrameSpacing.screenMargin)
        }
        .task { store.send(.task) }
        .fullScreenCover(item: $store.scope(state: \.cinema, action: \.cinema)) { cinema in
            VirtualCinemaView(store: cinema)
        }
        .fullScreenCover(item: $store.scope(state: \.trailerPlayer, action: \.trailerPlayer)) { player in
            TrailerPlayerView(store: player)
        }
    }

    private var topBar: some View {
        HStack {
            Button { store.send(.closeTapped) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(FrameColor.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.1)))
                    .tapMargin(4)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Close Blind Premiere")
            Spacer()
            VStack(spacing: 0) {
                Text("Blind Premiere")
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                if !store.cards.isEmpty, store.phase != .finished {
                    Text("\(store.index + 1) of \(store.cards.count)")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                        .monospacedDigit()
                }
            }
            Spacer()
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.top, FrameSpacing.xs)
    }

    // MARK: Session

    private func session(_ card: BlindCard) -> some View {
        let isRevealed = store.phase == .revealed
        return ScrollView {
            VStack(spacing: FrameSpacing.lg) {
                ZStack {
                    BlindFace(card: card, index: store.index)
                        .opacity(isRevealed ? 0 : 1)
                        .accessibilityHidden(isRevealed)
                    RevealFace(card: card)
                        .opacity(isRevealed ? 1 : 0)
                        .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                        .accessibilityHidden(!isRevealed)
                }
                // Both sides are as tall as the taller one.
                .fixedSize(horizontal: false, vertical: true)
                .rotation3DEffect(.degrees(isRevealed && !reduceMotion ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(response: 0.7, dampingFraction: 0.82), value: isRevealed)
                .id(card.id)

                if isRevealed { revealedActions(card) } else { choice }
            }
            .padding(.bottom, FrameSpacing.xl)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.impact(weight: .medium), trigger: isRevealed)
    }

    private var choice: some View {
        VStack(spacing: FrameSpacing.sm) {
            Text("Would you watch it?")
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
            AdaptiveRow(spacing: FrameSpacing.xs) {
                ForEach(BlindInterest.allCases, id: \.self) { interest in
                    if interest == .wouldWatch {
                        choiceButton(interest).buttonStyle(.framePrimary)
                    } else {
                        choiceButton(interest).buttonStyle(.frameGlass)
                    }
                }
            }
            .controlSize(.small)
            Text("Choosing reveals the film.")
                .frameFont(.caption)
                .foregroundStyle(FrameColor.textTertiary)
        }
    }

    private func choiceButton(_ interest: BlindInterest) -> some View {
        Button { store.send(.interestChosen(interest)) } label: {
            Text(interest.title)
                .scaledFont(size: 14, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
    }

    private func revealedActions(_ card: BlindCard) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            if let before = store.before {
                ChoiceQuestion(
                    question: "Before you knew: \(before.title). And now?",
                    options: BlindInterest.allCases,
                    label: \.title,
                    selection: Binding(get: { store.after }, set: { store.send(.afterChosen($0 ?? before)) })
                )
            }
            AdaptiveRow(spacing: FrameSpacing.xs) {
                Button { store.send(.watchlistTapped, animation: FrameMotion.snappy) } label: {
                    Label(store.isSaved ? "Saved" : "Save", systemImage: store.isSaved ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
                if store.isCinemaAvailable {
                    Button { store.send(.cinemaTapped) } label: {
                        Label("In Cinema", systemImage: "theatermasks.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.frameGlass)
                } else if card.details?.trailers.isEmpty == false {
                    Button { store.send(.trailerTapped) } label: {
                        Label("Watch Trailer", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.frameGlass)
                }
            }
            Button { store.send(.nextTapped) } label: {
                Text(store.index + 1 < store.cards.count ? "Next film" : "See your results")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.framePrimary)
        }
    }

    // MARK: Finished

    private var finished: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    Text("That's the premiere")
                        .frameFont(.title1)
                        .foregroundStyle(FrameColor.textPrimary)
                    Text("You chose \(store.answered) film\(store.answered == 1 ? "" : "s") by story alone this time.")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                }
                if let insights = store.insights {
                    InsightsCard(insights: insights)
                } else {
                    Text("After \(BlindPremiereService.minimumForInsights) blind choices, FRAME shows how the reveal changed your mind and which genres you pick blind. \(max(0, BlindPremiereService.minimumForInsights - store.totalAnswers)) to go.")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(FrameSpacing.md)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
                }
                Button { store.send(.retryTapped) } label: {
                    Text("Another round").frame(maxWidth: .infinity)
                }
                .buttonStyle(.framePrimary)
                Button { store.send(.closeTapped) } label: {
                    Text("Done").frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
            }
            .padding(.top, FrameSpacing.md)
        }
        .scrollIndicators(.hidden)
    }
}

/// The hidden side: the story without its title, runtime, content rating and the broad experience.
private struct BlindFace: View {
    let card: BlindCard
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            Text("Film \(index + 1)")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.rose)
            Text(card.story)
                .scaledFont(size: 19, weight: .medium, design: .serif, relativeTo: .body)
                .foregroundStyle(FrameColor.textPrimary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: FrameSpacing.xs - 2) {
                if let runtime = card.runtimeText {
                    TagChip(text: runtime, systemImage: "clock")
                }
                TagChip(text: card.hasContentRating ? card.contentRating : "Rating not listed", systemImage: "exclamationmark.shield", isAccent: !card.hasContentRating)
            }
            if !card.hasContentRating {
                Text(card.contentRating)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.rose)
            }
            if !card.experience.isEmpty {
                Facet(title: "The experience", caption: "Estimated from its genres", values: card.experience)
            }
            if !card.themes.isEmpty {
                Facet(title: "Themes", caption: "Found in the story", values: card.themes)
            }
        }
        .padding(FrameSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: 420, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                GeneratedArtwork(artwork: .generated(seed: "blind-premiere-\(index)"), seed: "blind-premiere-\(index)")
                    .opacity(0.35)
                LinearGradient(colors: [FrameColor.canvas.opacity(0.55), FrameColor.canvas.opacity(0.92)], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(RoundedRectangle(cornerRadius: FrameRadius.xl, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: FrameRadius.xl, style: .continuous).strokeBorder(FrameColor.hairlineStrong, lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }
}

/// The revealed side: what the film actually is.
private struct RevealFace: View {
    let card: BlindCard

    private var cast: [String] { card.details?.cast.prefix(3).map(\.person.name) ?? Array(card.title.cast.prefix(3)) }
    private var directors: [String] {
        let fromTitle = card.title.directors
        return fromTitle.isEmpty ? (card.details?.crew.filter { $0.job == "Director" }.map(\.person.name) ?? []) : fromTitle
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PosterArtwork(title: card.title)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 468, idealHeight: 468, maxHeight: .infinity)
                .clipped()
            LinearGradient(colors: [.clear, FrameColor.canvas.opacity(0.75), FrameColor.canvas], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                Text("Revealed")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text(card.title.name)
                    .frameFont(.title1)
                    .foregroundStyle(FrameColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text([card.title.yearText, card.title.primaryGenre?.displayName, card.title.runtimeText, card.details?.certification].compactMap { $0 }.joined(separator: " · "))
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                if !directors.isEmpty {
                    Text("Directed by \(directors.prefix(2).joined(separator: ", "))")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                }
                if !cast.isEmpty {
                    Text("With \(cast.joined(separator: ", "))")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .lineLimit(2)
                }
                if let rating = card.title.rating, rating.isMeaningful {
                    Label("\(rating.averageText) on \(rating.source) · \(rating.voteCountText)", systemImage: "star.fill")
                        .scaledFont(size: 12, weight: .semibold, relativeTo: .caption)
                        .foregroundStyle(FrameColor.star)
                }
            }
            .padding(FrameSpacing.lg)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
        .clipShape(RoundedRectangle(cornerRadius: FrameRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: FrameRadius.xl, style: .continuous).strokeBorder(FrameColor.hairlineStrong, lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }
}

private struct Facet: View {
    let title: String
    let caption: String
    let values: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xxs) {
            HStack(spacing: FrameSpacing.xs) {
                Text(title).frameFont(.eyebrow).foregroundStyle(FrameColor.textTertiary)
                Text(caption).frameFont(.caption).foregroundStyle(FrameColor.textTertiary.opacity(0.8))
            }
            FlowLayout(spacing: FrameSpacing.xs - 2) {
                ForEach(values, id: \.self) { TagChip(text: $0) }
            }
        }
    }
}

private struct InsightsCard: View {
    let insights: BlindInsights

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            Text("Across \(insights.total) blind choices")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            line("arrow.left.arrow.right", "The reveal changed your answer \(insights.changedMind) time\(insights.changedMind == 1 ? "" : "s"): \(insights.warmedUp) up, \(insights.cooledOff) down.")
            if !insights.unexpectedGenres.isEmpty {
                line("sparkle.magnifyingglass", "You'd watch these blind, though they aren't among your favorite genres: " + insights.unexpectedGenres.prefix(3).map { "\($0.genre.displayName) (\($0.count))" }.joined(separator: ", ") + ".")
            }
            if !insights.favoriteGenresNotChosen.isEmpty {
                line("heart.slash", "None of the films you'd watch blind were " + insights.favoriteGenresNotChosen.prefix(3).map { $0.displayName.lowercased() }.joined(separator: " or ") + ", which you listed as favorites.")
            }
            Text("Counts from your own answers only.")
                .frameFont(.caption)
                .foregroundStyle(FrameColor.textTertiary)
        }
        .padding(FrameSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: FrameSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text)
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
