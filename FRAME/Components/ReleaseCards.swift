import SwiftUI

/// One entry on the release timeline: a date column, the rail, and the release.
///
/// The date column only shows a day when the release date is known to the day; an estimate is
/// always labeled with its source.
struct ReleaseTimelineCard: View {
    let release: UpcomingRelease
    var showsRailBelow = true

    private var title: Title { release.title }

    var body: some View {
        HStack(alignment: .top, spacing: FrameSpacing.sm) {
            dateColumn
                .frame(width: 44)

            rail

            HStack(alignment: .top, spacing: FrameSpacing.sm) {
                PosterArtwork(title: title, showsTypography: false)
                    .frame(width: 54, height: 81)
                    .clipShape(.frameRounded(FrameRadius.xs))

                VStack(alignment: .leading, spacing: FrameSpacing.xxs) {
                    Text(title.name)
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    if !title.directors.isEmpty {
                        Text("\(title.creditRole) \(title.directorLine)")
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                    } else if let genre = title.primaryGenre {
                        Text(genre.displayName)
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                    }
                    if !title.cast.isEmpty {
                        Text(title.cast.prefix(2).joined(separator: ", "))
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textTertiary)
                    }
                    FlowLayout(spacing: FrameSpacing.xs - 2) {
                        TagChip(text: release.venue.label, systemImage: venueSymbol)
                        ReleaseConfidenceChip(release: release.release)
                    }
                    .padding(.top, FrameSpacing.xxs)
                }
                Spacer(minLength: 0)
            }
            .padding(FrameSpacing.sm)
            .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
            .padding(.bottom, FrameSpacing.md)
        }
        .accessibilityElement(children: .combine)
    }

    private var venueSymbol: String {
        switch release.venue {
        case .theatrical: "popcorn"
        case .streaming: "play.tv"
        case .seriesPremiere: "tv"
        }
    }

    @ViewBuilder
    private var dateColumn: some View {
        let date = release.release.date
        VStack(spacing: 2) {
            switch release.release.precision {
            case .day:
                Text(date.formatted(.dateTime.month(.abbreviated)))
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text(date.formatted(.dateTime.day()))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(FrameColor.textPrimary)
            case .month:
                Text(date.formatted(.dateTime.month(.abbreviated)))
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text("TBA")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
            case .year:
                Text(date.formatted(.dateTime.year()))
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textSecondary)
            }
        }
        // The column keeps its width: a word shrinks there rather than breaking.
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.top, FrameSpacing.xs)
    }

    private var rail: some View {
        VStack(spacing: 0) {
            Circle()
                .strokeBorder(FrameColor.rose, lineWidth: 1.5)
                .background(Circle().fill(release.release.isConfirmed ? FrameColor.rose : .clear))
                .frame(width: 9, height: 9)
                .padding(.top, FrameSpacing.md)
            if showsRailBelow {
                Rectangle()
                    .fill(FrameColor.hairlineStrong)
                    .frame(width: 1)
            }
        }
        .frame(width: 9)
        .accessibilityHidden(true)
    }
}

/// Where a release date comes from: confirmed, a source's listing, or that source's estimate.
struct ReleaseConfidenceChip: View {
    let release: ReleaseDate

    var body: some View {
        switch release.confidence {
        case .confirmed:
            TagChip(text: "Confirmed", systemImage: "checkmark.seal.fill", isAccent: true)
        case let .reported(source):
            TagChip(text: source, systemImage: "calendar")
                .accessibilityLabel("Date via \(source)")
        case let .estimated(source):
            TagChip(text: "Estimated · \(source)", systemImage: "questionmark.circle")
        }
    }
}

/// An upcoming episode. Unknown details read as unknown — never guessed.
struct EpisodeCard: View {
    let episode: UpcomingEpisode

    var body: some View {
        HStack(alignment: .top, spacing: FrameSpacing.sm) {
            PosterArtwork(title: episode.series, composition: .backdrop)
                .frame(width: 112, height: 66)
                .clipShape(.frameRounded(FrameRadius.xs))
                .overlay(alignment: .bottomLeading) {
                    Text(episode.codeText)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(FrameColor.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: .capsule)
                        .padding(5)
                }

            VStack(alignment: .leading, spacing: FrameSpacing.xxs) {
                Text(episode.series.name)
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                Text(episode.episodeTitle ?? "Episode title not yet announced")
                    .frameFont(.headline)
                    .foregroundStyle(episode.episodeTitle == nil ? FrameColor.textSecondary : FrameColor.textPrimary)
                Text(airLine)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.rose)
                if let summary = episode.summary {
                    Text(summary)
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(FrameSpacing.sm)
        .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        .accessibilityElement(children: .combine)
    }

    private var airLine: String {
        var parts = [episode.airDate.formattedDate()]
        if let time = episode.airDate.formattedTime { parts.append(time) }
        switch episode.airDate.confidence {
        case .confirmed: break
        case let .reported(source): parts.append("via \(source)")
        case let .estimated(source): parts.append("Estimated · \(source)")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Previews (historical, verifiable dates)

#if DEBUG
#Preview("Timeline") {
    let dune = UpcomingRelease(
        title: PlaceholderCatalog.title("dune-part-two"),
        release: ReleaseDate(
            date: DateComponents(calendar: .current, year: 2024, month: 3, day: 1).date!,
            precision: .day,
            confidence: .confirmed
        ),
        venue: .theatrical
    )
    let severance = UpcomingEpisode(
        series: PlaceholderCatalog.title("severance"),
        season: 2,
        episode: 1,
        episodeTitle: "Hello, Ms. Cobel",
        airDate: ReleaseDate(
            date: DateComponents(calendar: .current, year: 2025, month: 1, day: 17).date!,
            precision: .day,
            confidence: .confirmed
        ),
        summary: nil
    )
    VStack(spacing: 12) {
        ReleaseTimelineCard(release: dune)
        EpisodeCard(episode: severance)
    }
    .padding()
    .background(FrameColor.canvas)
}
#endif
