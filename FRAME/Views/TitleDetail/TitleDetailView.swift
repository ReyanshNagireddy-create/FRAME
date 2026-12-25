import ComposableArchitecture
import Kingfisher
import SwiftUI

/// Film or series page. Shows the tapped summary at once, then fills in credits, trailers,
/// seasons and related titles as details arrive. Anything the catalog doesn't have is omitted,
/// never guessed.
struct TitleDetailView: View {
    @Bindable var store: StoreOf<TitleDetailFeature>
    @Environment(\.openURL) private var openURL

    private var title: Title { store.title }

    private var details: TitleDetails? { store.details }
    private static let artworkHeight: CGFloat = 440

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ParallaxArtwork(title: title, height: Self.artworkHeight)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FrameSpacing.xl) {
                    header
                    // Films with a verified trailer lead with the cinema; everything else leads with
                    // the regular trailer.
                    if store.isCinemaAvailable {
                        CinemaEntryCard { store.send(.cinemaButtonTapped) }
                            .transition(.opacity)
                    } else if let trailer = details?.trailers.first {
                        WatchTrailerCard(trailer: trailer) { store.send(.playTrailerTapped) }
                            .transition(.opacity)
                    }
                    if let recommendation = store.recommendation {
                        whyCard(recommendation)
                    }
                    theatricalSection
                    storySection
                    if let details, !details.trailers.isEmpty {
                        trailersSection(details.trailers)
                    }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.top, -150)

                VStack(alignment: .leading, spacing: FrameSpacing.xl) {
                    if let details {
                        if !details.cast.isEmpty {
                            castSection(details.cast)
                        }
                        if !details.seasons.isEmpty {
                            seasonsSection(details)
                                .padding(.horizontal, FrameSpacing.screenMargin)
                        }
                        factsSection(details)
                            .padding(.horizontal, FrameSpacing.screenMargin)
                        yourActivitySection
                            .padding(.horizontal, FrameSpacing.screenMargin)
                        TitleRow(
                            title: "More like this",
                            subtitle: "Recommended by TMDB for fans of \(title.name).",
                            titles: details.recommendations,
                            seeAll: details.recommendations.count >= 10 ? .collection("More like \(title.name)", .recommendations(title.id)) : nil
                        )
                        TitleRow(
                            title: "Similar \(title.isSeries ? "series" : "films")",
                            subtitle: "Shares genres and keywords on TMDB.",
                            titles: details.similar,
                            seeAll: details.similar.count >= 10 ? .collection("Similar to \(title.name)", .similar(title.id)) : nil
                        )
                    } else if let message = store.errorMessage {
                        EmptyStateView(symbol: "exclamationmark.triangle", title: "Details didn't load", message: message) {
                            Button("Try Again") { store.send(.retryButtonTapped) }
                                .buttonStyle(.frameGlass)
                        }
                        .padding(.horizontal, FrameSpacing.screenMargin)
                    } else {
                        SectionLoadingPlaceholder()
                            .padding(.horizontal, FrameSpacing.screenMargin)
                    }

                    if !title.accolades.isEmpty {
                        honorsSection
                            .padding(.horizontal, FrameSpacing.screenMargin)
                    }
                    if title.id.provider == .tmdb {
                        CatalogAttribution()
                    }
                }
                .padding(.top, FrameSpacing.xl)
            }
            .padding(.bottom, FrameSpacing.xxl)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background { ArtworkTintBackground(title: title, height: 900) }
        .frameTopEdgeFade()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { EmptyView() }
        }
        .task { store.send(.task) }
        .task(id: title.id) { store.send(.cinemaCheckTask) }
        .animation(FrameMotion.smooth, value: store.isCinemaAvailable)
        .fullScreenCover(item: $store.scope(state: \.trailerPlayer, action: \.trailerPlayer)) { player in
            TrailerPlayerView(store: player)
        }
        .sheet(item: $store.scope(state: \.aftertaste, action: \.aftertaste)) { aftertaste in
            AftertasteView(store: aftertaste)
        }
        .fullScreenCover(item: $store.scope(state: \.cinema, action: \.cinema)) { cinemaStore in
            VirtualCinemaView(store: cinemaStore)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.lg) {
            HStack(alignment: .bottom, spacing: FrameSpacing.md) {
                PosterArtwork(title: title, showsTypography: false)
                    .frame(width: 104, height: 156)
                    .clipShape(.frameRounded(FrameRadius.sm))
                    .overlay {
                        RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                            .strokeBorder(FrameColor.hairlineStrong, lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 20, y: 12)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    Text(title.name)
                        .frameFont(.title1)
                        .foregroundStyle(FrameColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let original = title.distinctOriginalName {
                        Text(original)
                            .frameFont(.callout)
                            .foregroundStyle(FrameColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 6) {
                        if let certification = details?.certification {
                            Text(certification)
                                .frameFont(.caption)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(FrameColor.textTertiary, lineWidth: 0.75))
                                .foregroundStyle(FrameColor.textSecondary)
                        }
                        Text(title.metaLine)
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                    }
                }
            }

            if !title.genres.isEmpty || title.rating?.isMeaningful == true {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    if let rating = title.rating, rating.isMeaningful {
                        CommunityRatingChip(rating: rating)
                    }
                    ForEach(title.genres.prefix(3), id: \.self) { genre in
                        Text(genre.displayName)
                            .scaledFont(size: 12, weight: .semibold, relativeTo: .caption)
                            .foregroundStyle(FrameColor.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                    }
                }
            }

            // One row when it fits; stacked at the largest text sizes instead of breaking words.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FrameSpacing.sm) { headerActions }
                VStack(alignment: .leading, spacing: FrameSpacing.sm) { headerActions }
            }
        }
    }

    @ViewBuilder
    private var headerActions: some View {
        Button {
            store.send(.watchlistButtonTapped, animation: FrameMotion.snappy)
        } label: {
            Label(store.isSaved ? "In Watchlist" : "Watchlist", systemImage: store.isSaved ? "checkmark" : "plus")
                .contentTransition(.symbolEffect(.replace))
                .fixedSize()
        }
        .buttonStyle(.framePrimary)
        .sensoryFeedback(trigger: store.isSaved) { _, saved in saved ? .success : .impact(weight: .light) }
        .accessibilityLabel(store.isSaved ? "Remove from Watchlist" : "Add to Watchlist")
        // When the cinema leads the page; otherwise the Watch Trailer card is right below.
        if let trailer = details?.trailers.first, store.isCinemaAvailable {
            Button {
                store.send(.playTrailerTapped)
            } label: {
                Label("Trailer", systemImage: "play.fill")
                    .fixedSize()
            }
            .buttonStyle(.frameGlass)
            .accessibilityLabel("Play trailer: \(trailer.name)")
        }
        Button {
            store.send(.favoriteButtonTapped, animation: FrameMotion.snappy)
        } label: {
            Image(systemName: store.isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(store.isFavorite ? FrameColor.rose : FrameColor.textPrimary)
                .frame(width: 48, height: 48)
                .glassSurface(in: Circle(), tintOpacity: 0.35)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(store.isFavorite ? "Remove from favorites" : "Add to favorites")
    }

    private func whyCard(_ recommendation: Recommendation) -> some View {
        GlassCard(padding: FrameSpacing.md + 2, cornerRadius: FrameRadius.lg) {
            VStack(alignment: .leading, spacing: FrameSpacing.xs - 2) {
                Text("Why FRAME picked this")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text(recommendation.reason)
                    .frameFont(.body)
                    .foregroundStyle(FrameColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Theatrical date

    /// The regional theatrical date as TMDB lists it, when it's recent or still to come.
    @ViewBuilder
    private var theatricalSection: some View {
        if let line = theatricalLine {
            HStack(spacing: FrameSpacing.sm) {
                Image(systemName: "popcorn")
                    .foregroundStyle(FrameColor.rose)
                    .accessibilityHidden(true)
                Text(line)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.5)
        }
    }

    private var theatricalLine: String? {
        switch store.theatricalStatus {
        case let .opened(date): "Opened in theaters \(date.formatted(.dateTime.month(.wide).day())) (via TMDB)."
        case let .opening(date): "Opens in theaters \(date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())) (via TMDB)."
        case .unlisted: nil
        }
    }

    // MARK: Story

    private var storySection: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "The story")
                TagChip(text: "Spoiler-free", systemImage: "eye.slash")
            }
            if let tagline = details?.tagline {
                Text(tagline)
                    .font(.system(.body, design: .serif).italic())
                    .foregroundStyle(FrameColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if title.synopsis.isEmpty {
                Text(store.isLoading ? " " : "No synopsis is available for this title yet.")
                    .frameFont(.body)
                    .foregroundStyle(FrameColor.textTertiary)
            } else {
                Text(title.synopsis)
                    .frameFont(.body)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !title.genres.isEmpty {
                FlowLayout(spacing: FrameSpacing.xs - 2) {
                    ForEach(title.genres) { genre in
                        NavigationLink(state: CatalogPath.State.collection(genre.displayName, .genres([genre], title.kind))) {
                            TagChip(text: genre.displayName)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.top, FrameSpacing.xxs)
            }
        }
    }

    private func trailersSection(_ trailers: [Trailer]) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            SectionHeader(title: trailers.count == 1 ? "Trailer" : "Trailers")
            ScrollView(.horizontal) {
                HStack(spacing: FrameSpacing.sm) {
                    ForEach(trailers) { trailer in
                        Button {
                            store.send(.trailerTapped(trailer.id))
                        } label: {
                            TrailerCard(trailer: trailer)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    // MARK: People

    private func castSection(_ cast: [CastCredit]) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            SectionHeader(title: "Cast")
                .padding(.horizontal, FrameSpacing.screenMargin)
            ScrollView(.horizontal) {
                // Not lazy: a lazy row takes its height from the first few names and clips longer ones.
                HStack(alignment: .top, spacing: FrameSpacing.md) {
                    ForEach(cast.prefix(20)) { credit in
                        NavigationLink(state: CatalogPath.State.person(credit.person)) {
                            VStack(spacing: FrameSpacing.xs) {
                                PersonAvatar(person: credit.person, diameter: 72)
                                Text(credit.person.name)
                                    .frameFont(.caption)
                                    .foregroundStyle(FrameColor.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                if let character = credit.character {
                                    Text(character)
                                        .frameFont(.caption)
                                        .foregroundStyle(FrameColor.textTertiary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(width: 84)
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)
        }
    }

    private func seasonsSection(_ details: TitleDetails) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            SectionHeader(
                title: "Seasons",
                subtitle: details.numberOfEpisodes.map { episodes in
                    let seasons = details.seasons.filter { !$0.isSpecials }.count
                    return "\(seasons) \(seasons == 1 ? "season" : "seasons") · \(episodes) \(episodes == 1 ? "episode" : "episodes")"
                }
            )
            VStack(spacing: FrameSpacing.xs) {
                ForEach(details.seasons) { season in
                    NavigationLink(state: CatalogPath.State.season(SeasonDetailFeature.State(series: title, summary: season))) {
                        SeasonRow(season: season, series: title)
                    }
                    .buttonStyle(.pressable)
                }
            }
            if let next = details.nextEpisode, let airDate = next.airDate {
                HStack(spacing: FrameSpacing.sm) {
                    Image(systemName: "calendar.badge.clock")
                        .foregroundStyle(FrameColor.rose)
                    Text("Next: \(next.codeText) · \(airDate.formatted(.dateTime.month(.abbreviated).day().year())) (via TMDB)")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                }
            }
        }
    }

    // MARK: Facts

    private func factsSection(_ details: TitleDetails) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            SectionHeader(title: "Details")
            VStack(spacing: 0) {
                let rows = factRows(details)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    CreditRow(role: row.role, value: row.value, people: row.people, isLast: index == rows.count - 1)
                }
            }
            .padding(.horizontal, FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        }
    }

    private struct FactRow {
        let role: String
        var value: String? = nil
        var people: [PersonSummary] = []
    }

    private func factRows(_ details: TitleDetails) -> [FactRow] {
        var rows: [FactRow] = []
        if title.isSeries {
            if !details.creators.isEmpty { rows.append(FactRow(role: "Created by", people: details.creators)) }
        } else {
            let directors = details.crew.filter { $0.job == "Director" }.map(\.person)
            if !directors.isEmpty { rows.append(FactRow(role: directors.count == 1 ? "Director" : "Directors", people: directors)) }
            let writers = uniquePeople(details.crew.filter { ["Screenplay", "Writer", "Story", "Novel"].contains($0.job) }.map(\.person))
            if !writers.isEmpty { rows.append(FactRow(role: "Writing", people: Array(writers.prefix(4)))) }
        }
        let camera = details.crew.filter { $0.job == "Director of Photography" }.map(\.person)
        if !camera.isEmpty { rows.append(FactRow(role: "Cinematography", people: uniquePeople(camera))) }
        let music = details.crew.filter { $0.job == "Original Music Composer" }.map(\.person)
        if !music.isEmpty { rows.append(FactRow(role: "Music", people: uniquePeople(music))) }
        let editing = details.crew.filter { $0.job == "Editor" }.map(\.person)
        if !editing.isEmpty { rows.append(FactRow(role: "Editing", people: uniquePeople(editing))) }

        if let release = details.theatricalRelease {
            rows.append(FactRow(role: "In theaters", value: release.date.formatted(.dateTime.month(.wide).day().year())))
        } else if let date = title.releaseDate {
            rows.append(FactRow(role: title.isSeries ? "First aired" : "Released", value: date.formatted(.dateTime.month(.wide).day().year())))
        }
        if title.isSeries, let last = details.lastAirDate {
            rows.append(FactRow(role: "Last aired", value: last.formatted(.dateTime.month(.wide).day().year())))
        }
        if let runtime = title.runtimeText {
            rows.append(FactRow(role: title.isSeries ? "Episode length" : "Runtime", value: runtime))
        }
        if let status = details.status { rows.append(FactRow(role: "Status", value: status)) }
        if let language = title.originalLanguage { rows.append(FactRow(role: "Language", value: language)) }
        if !details.countries.isEmpty {
            rows.append(FactRow(role: details.countries.count == 1 ? "Country" : "Countries", value: details.countries.prefix(4).joined(separator: ", ")))
        }
        return rows
    }

    private func uniquePeople(_ people: [PersonSummary]) -> [PersonSummary] {
        var seen = Set<PersonID>()
        return people.filter { seen.insert($0.id).inserted }
    }

    // MARK: Your activity

    private var yourActivitySection: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            SectionHeader(title: "Your take")
            VStack(alignment: .leading, spacing: FrameSpacing.md) {
                HStack {
                    Text("Your rating")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                    Spacer()
                    if let rating = store.personalRating {
                        Text("\(rating)/10")
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.textPrimary)
                            .monospacedDigit()
                    } else {
                        Text("Tap to rate, 1–10")
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textTertiary)
                    }
                }
                RatingPicker(value: store.personalRating) { value in
                    store.send(.ratingSelected(value), animation: FrameMotion.snappy)
                }
                PredictionLine(sealed: store.isPredictionSealed, revealed: store.revealedPrediction)
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.isSeries ? "Watched episodes are tracked per season" : "Seen it?")
                            .frameFont(.callout)
                            .foregroundStyle(FrameColor.textPrimary)
                        if let last = store.lastWatched {
                            Text("Last watched \(last.formatted(.dateTime.month(.abbreviated).day().year()))")
                                .frameFont(.caption)
                                .foregroundStyle(FrameColor.textTertiary)
                        }
                    }
                    Spacer()
                    if !title.isSeries {
                        Button(store.lastWatched == nil ? "Mark as watched" : "Watched again") {
                            store.send(.markWatchedButtonTapped, animation: FrameMotion.snappy)
                        }
                        .buttonStyle(.frameGlass)
                    }
                }
            }
            .padding(FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        }
    }

    private var honorsSection: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            SectionHeader(title: "Honors")
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                ForEach(title.accolades, id: \.self) { accolade in
                    HStack(spacing: FrameSpacing.sm) {
                        Image(systemName: "laurel.leading")
                            .foregroundStyle(FrameColor.rose)
                        Text(accolade)
                            .frameFont(.callout)
                            .foregroundStyle(FrameColor.textPrimary)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Pieces

private struct CreditRow: View {
    let role: String
    var value: String?
    var people: [PersonSummary] = []
    var isLast = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: FrameSpacing.md) {
                Text(role)
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 124, alignment: .leading)
                if people.isEmpty {
                    Text(value ?? "")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    FlowLayout(spacing: 4) {
                        ForEach(people) { person in
                            NavigationLink(state: CatalogPath.State.person(person)) {
                                Text(person.name)
                                    .frameFont(.callout)
                                    .foregroundStyle(FrameColor.textPrimary)
                                    .underline(color: FrameColor.rose.opacity(0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, FrameSpacing.sm + 2)
            if !isLast {
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
            }
        }
    }
}

private struct TrailerCard: View {
    let trailer: Trailer

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // Thumbnails are 4:3. As an overlay the picture fills the card without stretching it,
            // which would push the name below the edge.
            Rectangle().fill(FrameColor.surfaceRaised)
                .overlay {
                    if let url = trailer.thumbnailURL {
                        KFImage(url)
                            .resizable()
                            .cancelOnDisappear(true)
                            .aspectRatio(contentMode: .fill)
                    }
                }
                .clipped()
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            Image(systemName: "play.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(FrameColor.textPrimary)
                .frame(width: 46, height: 46)
                .glassSurface(in: Circle(), tintOpacity: 0.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 2) {
                Text(trailer.kind.uppercased())
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text(trailer.name)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(1)
            }
            .padding(FrameSpacing.sm)
        }
        .frame(width: 240, height: 135)
        .clipShape(.frameRounded(FrameRadius.md))
        .overlay {
            RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                .strokeBorder(FrameColor.hairline, lineWidth: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Play \(trailer.name)")
        .accessibilityAddTraits(.isLink)
    }
}

private struct SeasonRow: View {
    let season: SeasonSummary
    let series: Title

    var body: some View {
        HStack(spacing: FrameSpacing.md) {
            ZStack {
                PosterArtwork(title: series, showsTypography: false)
                if let url = season.poster?.small {
                    KFImage(url).resizable().cancelOnDisappear(true).aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: 46, height: 69)
            .clipShape(.frameRounded(FrameRadius.xs))
            VStack(alignment: .leading, spacing: 3) {
                Text(season.name)
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                Text(seasonMeta)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.textTertiary)
        }
        .padding(FrameSpacing.sm)
        .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.5)
        .accessibilityElement(children: .combine)
    }

    private var seasonMeta: String {
        var parts: [String] = []
        if let year = season.airDate.map({ Calendar.current.component(.year, from: $0) }) { parts.append(String(year)) }
        if let count = season.episodeCount { parts.append("\(count) \(count == 1 ? "episode" : "episodes")") }
        return parts.isEmpty ? "Dates not announced" : parts.joined(separator: " · ")
    }
}

/// Ten tappable pips; tapping the current value clears it.
private struct RatingPicker: View {
    let value: Int?
    let onSelect: (Int?) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(PersonalRating.range, id: \.self) { score in
                let isFilled = (value ?? 0) >= score
                Button {
                    onSelect(value == score ? nil : score)
                } label: {
                    Capsule()
                        .fill(isFilled ? AnyShapeStyle(FrameColor.rose) : AnyShapeStyle(Color.white.opacity(0.08)))
                        .frame(height: 24)
                        .overlay(Capsule().strokeBorder(FrameColor.hairline, lineWidth: 0.5))
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(score) out of 10")
                .accessibilityAddTraits(value == score ? .isSelected : [])
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        TitleDetailView(
            store: Store(
                initialState: TitleDetailFeature.State(
                    title: PlaceholderCatalog.title("blade-runner-2049"),
                    recommendation: PlaceholderFeed.discover.featured
                )
            ) {
                TitleDetailFeature()
            } withDependencies: {
                $0.catalogClient = .sample
            }
        )
    }
}
#endif

/// The way into the virtual cinema from a film's page. Shown only once the film's official trailer
/// is confirmed to play on the cinema's 3D screen.
private struct CinemaEntryCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: FrameSpacing.md) {
                AuditoriumGlyph()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    CinemaAvailableBadge()
                        .padding(.bottom, 2)
                    HStack(spacing: 6) {
                        Text("Experience in Cinema")
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.textPrimary)
                        Text("3D")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(FrameColor.ink)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(FrameColor.ivory))
                    }
                    Text("The official trailer plays on the cinema screen, from the seat you choose.")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(FrameColor.textTertiary)
            }
            .padding(FrameSpacing.sm + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.5)
            .contentShape(.rect(cornerRadius: FrameRadius.lg))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Experience in Cinema, 3D. The official trailer plays on the cinema screen")
        .accessibilityHint("Opens a virtual theater you can watch from different seats")
    }
}

/// The title's trailer, leading the page unless the virtual cinema can show it.
private struct WatchTrailerCard: View {
    let trailer: Trailer
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: FrameSpacing.md) {
                ZStack {
                    Rectangle().fill(Color.white.opacity(0.06))
                    if let thumbnail = trailer.thumbnailURL {
                        KFImage(thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                    Circle()
                        .fill(.black.opacity(0.45))
                        .frame(width: 30, height: 30)
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Watch Trailer")
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    Text(trailer.name)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(FrameColor.textTertiary)
            }
            .padding(FrameSpacing.sm + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.5)
            .contentShape(.rect(cornerRadius: FrameRadius.lg))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Watch Trailer: \(trailer.name)")
    }
}

/// "Cinema available": a quiet rose mark that the trailer plays on the 3D screen.
struct CinemaAvailableBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(FrameColor.rose)
                .frame(width: 6, height: 6)
            Text("Cinema available")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(FrameColor.rose)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A tiny drawn auditorium: a glowing curved screen above rows of seats, the middle one lit.
private struct AuditoriumGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(
                    colors: [FrameColor.burgundy, FrameColor.burgundyDeep],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            Canvas { context, size in
                let w = size.width, h = size.height
                // The screen: a shallow arc with a soft glow below it.
                var screen = Path()
                screen.move(to: CGPoint(x: w * 0.2, y: h * 0.3))
                screen.addQuadCurve(to: CGPoint(x: w * 0.8, y: h * 0.3), control: CGPoint(x: w * 0.5, y: h * 0.2))
                context.stroke(screen, with: .color(FrameColor.ivory), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                let glow = Path(ellipseIn: CGRect(x: w * 0.22, y: h * 0.28, width: w * 0.56, height: h * 0.16))
                context.fill(glow, with: .color(FrameColor.ivory.opacity(0.12)))
                // Seats: three rows, widening toward the back; the middle row's center seat is "yours".
                let rows: [(y: CGFloat, count: Int)] = [(0.52, 4), (0.66, 5), (0.80, 6)]
                for (rowIndex, row) in rows.enumerated() {
                    let span = w * (0.42 + CGFloat(rowIndex) * 0.1)
                    let seat = CGSize(width: w * 0.075, height: h * 0.07)
                    for index in 0..<row.count {
                        let t = row.count == 1 ? 0.5 : CGFloat(index) / CGFloat(row.count - 1)
                        let x = (w - span) / 2 + span * t - seat.width / 2
                        let rect = CGRect(x: x, y: h * row.y, width: seat.width, height: seat.height)
                        let isYours = rowIndex == 1 && index == row.count / 2
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: seat.width * 0.3),
                            with: .color(isYours ? FrameColor.star : FrameColor.ivory.opacity(0.55))
                        )
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }
}

/// FRAME's prediction for this title: sealed until the viewer rates it, then shown beside their rating.
private struct PredictionLine: View {
    let sealed: Bool
    let revealed: PredictionRecord?

    var body: some View {
        if let revealed, let actual = revealed.actual {
            let miss = abs(Double(actual) - revealed.predicted)
            HStack(alignment: .firstTextBaseline, spacing: FrameSpacing.xs) {
                Image(systemName: "scope")
                    .foregroundStyle(FrameColor.rose)
                    .accessibilityHidden(true)
                Text("FRAME predicted \(revealed.predicted.formatted(.number.precision(.fractionLength(1)))) (±\(revealed.uncertainty.formatted(.number.precision(.fractionLength(1))))) before you watched.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                Spacer(minLength: 0)
                Text(miss < 0.5 ? "Spot on" : "Off by \(miss.formatted(.number.precision(.fractionLength(1))))")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
            }
            .accessibilityElement(children: .combine)
        } else if sealed {
            HStack(spacing: FrameSpacing.xs) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(FrameColor.rose)
                    .accessibilityHidden(true)
                Text("FRAME has sealed a prediction of your rating. It opens when you rate, so it can't sway you.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
