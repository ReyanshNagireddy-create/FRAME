import Foundation

/// Translates TMDB responses into FRAME's provider-neutral models.
///
/// Missing values stay missing: no defaults are invented for dates, runtimes, credits or scores.
enum TMDBMapper {
    static let source = "TMDB"

    // MARK: Titles

    /// A list/search item as a title. Returns `nil` for people or unknown media types.
    static func title(_ item: TMDBListItem, defaultKind: Title.Kind? = nil) -> Title? {
        let kind: Title.Kind
        switch item.mediaType {
        case "movie": kind = .movie
        case "tv": kind = .series
        case nil:
            guard let defaultKind else { return nil }
            kind = defaultKind
        default: return nil
        }
        guard let name = nonEmpty(kind == .movie ? item.title : item.name) ?? nonEmpty(item.title ?? item.name) else {
            return nil
        }
        let id = MediaID.tmdb(kind, item.id)
        return Title(
            id: id,
            name: name,
            originalName: nonEmpty(kind == .movie ? item.originalTitle : item.originalName),
            releaseDate: date(kind == .movie ? item.releaseDate : item.firstAirDate),
            genres: TMDBGenres.genres(forIDs: item.genreIds ?? []),
            synopsis: item.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            originalLanguage: TMDBLanguages.name(for: item.originalLanguage),
            originalLanguageCode: item.originalLanguage,
            rating: rating(average: item.voteAverage, count: item.voteCount),
            popularity: item.popularity,
            artwork: artwork(id: id, poster: item.posterPath, backdrop: item.backdropPath)
        )
    }

    static func titles(_ items: [TMDBListItem], kind: Title.Kind? = nil) -> [Title] {
        var seen = Set<MediaID>()
        return items.compactMap { title($0, defaultKind: kind) }.filter { seen.insert($0.id).inserted }
    }

    static func person(_ item: TMDBListItem) -> PersonSummary? {
        guard let name = nonEmpty(item.name) else { return nil }
        return PersonSummary(
            id: .tmdb(item.id),
            name: name,
            department: nonEmpty(item.knownForDepartment),
            profile: TMDBImages.profile(item.profilePath),
            knownFor: (item.knownFor ?? []).compactMap { nonEmpty($0.title ?? $0.name) }
        )
    }

    static func searchHit(_ item: TMDBListItem, defaultKind: Title.Kind? = nil) -> SearchHit? {
        if item.mediaType == "person" { return person(item).map(SearchHit.person) }
        return title(item, defaultKind: defaultKind).map(SearchHit.title)
    }

    static func page<Item>(_ page: TMDBPage<TMDBListItem>, items: [Item]) -> Page<Item> {
        Page(
            items: items,
            page: page.page,
            // TMDB serves at most 500 pages of any list.
            totalPages: min(max(page.totalPages, 1), 500),
            totalResults: page.totalResults
        )
    }

    // MARK: Details

    static func movieDetails(_ movie: TMDBMovieDetails, region: String = "US") -> TitleDetails {
        let id = MediaID.tmdb(.movie, movie.id)
        let credits = movie.credits ?? TMDBCredits(cast: [], crew: [])
        let directors = unique(credits.crew.filter { $0.job == "Director" }.map(\.name))
        let cast = castCredits(credits.cast)

        let title = Title(
            id: id,
            name: movie.title,
            originalName: nonEmpty(movie.originalTitle),
            releaseDate: date(movie.releaseDate),
            runtimeMinutes: movie.runtime.flatMap { $0 > 0 ? $0 : nil },
            genres: TMDBGenres.genres(forIDs: (movie.genres ?? []).map(\.id)),
            directors: directors,
            cast: Array(cast.prefix(8).map(\.person.name)),
            cinematographer: credits.crew.first { $0.job == "Director of Photography" }?.name,
            composer: credits.crew.first { $0.job == "Original Music Composer" }?.name,
            synopsis: movie.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            originalLanguage: TMDBLanguages.name(for: movie.originalLanguage),
            originalLanguageCode: movie.originalLanguage,
            rating: rating(average: movie.voteAverage, count: movie.voteCount),
            popularity: movie.popularity,
            artwork: artwork(id: id, poster: movie.posterPath, backdrop: movie.backdropPath)
        )

        return TitleDetails(
            title: title,
            tagline: nonEmpty(movie.tagline),
            status: nonEmpty(movie.status),
            certification: movieCertification(movie.releaseDates, region: region),
            cast: cast,
            crew: keyCrew(credits.crew),
            creators: [],
            trailers: trailers(movie.videos),
            seasons: [],
            numberOfEpisodes: nil,
            lastAirDate: nil,
            nextEpisode: nil,
            similar: titles(movie.similar?.results ?? [], kind: .movie).filter { $0.id != id },
            recommendations: titles(movie.recommendations?.results ?? [], kind: .movie).filter { $0.id != id },
            countries: (movie.productionCountries ?? []).map(\.name),
            spokenLanguages: unique((movie.spokenLanguages ?? []).compactMap { nonEmpty($0.englishName ?? $0.name) }),
            regionalReleases: regionalReleases(movie.releaseDates, region: region),
            imdbID: nonEmpty(movie.imdbId),
            wikidataID: nonEmpty(movie.externalIds?.wikidataId)
        )
    }

    /// A region's releases with a parseable date and known type, earliest first.
    static func regionalReleases(_ releaseDates: TMDBReleaseDates?, region: String) -> [RegionalRelease] {
        guard let regional = releaseDates?.results.first(where: { $0.iso31661 == region }) else { return [] }
        return regional.releaseDates
            .compactMap { entry -> RegionalRelease? in
                guard let type = entry.type, let kind = RegionalRelease.Kind(rawValue: type),
                      let date = date(String((entry.releaseDate ?? "").prefix(10)))
                else { return nil }
                return RegionalRelease(date: date, kind: kind, certification: nonEmpty(entry.certification))
            }
            .sorted { $0.date < $1.date }
    }

    static func seriesDetails(_ series: TMDBTVDetails, region: String = "US") -> TitleDetails {
        let id = MediaID.tmdb(.series, series.id)
        let creators = (series.createdBy ?? []).map {
            PersonSummary(id: .tmdb($0.id), name: $0.name, department: "Creator", profile: TMDBImages.profile($0.profilePath))
        }
        let aggregate = series.aggregateCredits ?? TMDBAggregateCredits(cast: [], crew: [])
        let cast: [CastCredit] = aggregate.cast
            .sorted { ($0.order ?? .max) < ($1.order ?? .max) }
            .prefix(30)
            .map { member in
                CastCredit(
                    person: PersonSummary(
                        id: .tmdb(member.id),
                        name: member.name,
                        department: member.knownForDepartment,
                        profile: TMDBImages.profile(member.profilePath)
                    ),
                    character: member.roles?.compactMap { nonEmpty($0.character) }.first,
                    episodeCount: member.totalEpisodeCount
                )
            }
        let crew: [CrewCredit] = aggregate.crew.flatMap { member -> [CrewCredit] in
            let person = PersonSummary(
                id: .tmdb(member.id),
                name: member.name,
                department: member.knownForDepartment,
                profile: TMDBImages.profile(member.profilePath)
            )
            return (member.jobs ?? [])
                .filter { seriesCrewJobs.contains($0.job) }
                .map { CrewCredit(person: person, job: $0.job) }
        }

        let title = Title(
            id: id,
            name: series.name,
            originalName: nonEmpty(series.originalName),
            releaseDate: date(series.firstAirDate),
            runtimeMinutes: series.episodeRunTime?.first.flatMap { $0 > 0 ? $0 : nil },
            genres: TMDBGenres.genres(forIDs: (series.genres ?? []).map(\.id)),
            directors: creators.map(\.name),
            cast: Array(cast.prefix(8).map(\.person.name)),
            composer: crew.first { $0.job == "Original Music Composer" }?.person.name,
            synopsis: series.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            originalLanguage: TMDBLanguages.name(for: series.originalLanguage),
            originalLanguageCode: series.originalLanguage,
            rating: rating(average: series.voteAverage, count: series.voteCount),
            popularity: series.popularity,
            artwork: artwork(id: id, poster: series.posterPath, backdrop: series.backdropPath)
        )

        let seasons = (series.seasons ?? [])
            .map { season in
                SeasonSummary(
                    seriesID: id,
                    number: season.seasonNumber,
                    name: nonEmpty(season.name) ?? "Season \(season.seasonNumber)",
                    episodeCount: season.episodeCount,
                    airDate: date(season.airDate),
                    poster: TMDBImages.poster(season.posterPath),
                    overview: season.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                )
            }
            // Regular seasons first, specials last.
            .sorted { lhs, rhs in
                if lhs.isSpecials != rhs.isSpecials { return !lhs.isSpecials }
                return lhs.number < rhs.number
            }

        return TitleDetails(
            title: title,
            tagline: nonEmpty(series.tagline),
            status: nonEmpty(series.status),
            certification: series.contentRatings?.results.first { $0.iso31661 == region }.flatMap { nonEmpty($0.rating) },
            cast: cast,
            crew: crew,
            creators: creators,
            trailers: trailers(series.videos),
            seasons: seasons,
            numberOfEpisodes: series.numberOfEpisodes,
            lastAirDate: date(series.lastAirDate),
            nextEpisode: series.nextEpisodeToAir.map(episode),
            similar: titles(series.similar?.results ?? [], kind: .series).filter { $0.id != id },
            recommendations: titles(series.recommendations?.results ?? [], kind: .series).filter { $0.id != id },
            countries: (series.productionCountries ?? []).map(\.name),
            spokenLanguages: unique((series.spokenLanguages ?? []).compactMap { nonEmpty($0.englishName ?? $0.name) })
        )
    }

    static func season(_ season: TMDBSeasonDetails, seriesID: MediaID) -> SeasonDetails {
        let episodes = (season.episodes ?? []).map(episode)
        return SeasonDetails(
            summary: SeasonSummary(
                seriesID: seriesID,
                number: season.seasonNumber,
                name: nonEmpty(season.name) ?? "Season \(season.seasonNumber)",
                episodeCount: episodes.count,
                airDate: date(season.airDate),
                poster: TMDBImages.poster(season.posterPath),
                overview: season.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            ),
            episodes: episodes
        )
    }

    static func episode(_ episode: TMDBEpisode) -> Episode {
        Episode(
            season: episode.seasonNumber,
            number: episode.episodeNumber,
            name: nonEmpty(episode.name),
            overview: episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            airDate: date(episode.airDate),
            runtimeMinutes: episode.runtime.flatMap { $0 > 0 ? $0 : nil },
            still: TMDBImages.still(episode.stillPath),
            rating: rating(average: episode.voteAverage, count: episode.voteCount)
        )
    }

    static func person(_ person: TMDBPersonDetails) -> PersonDetails {
        let summary = PersonSummary(
            id: .tmdb(person.id),
            name: person.name,
            department: nonEmpty(person.knownForDepartment),
            profile: TMDBImages.profile(person.profilePath)
        )
        let credits = person.combinedCredits ?? TMDBPersonCredits(cast: [], crew: [])
        var result: [PersonCredit] = []
        for item in credits.cast {
            guard let title = title(item) else { continue }
            // Talk and news appearances as "Self" clutter a filmography.
            if title.isSeries, item.character?.localizedCaseInsensitiveContains("self") == true { continue }
            result.append(PersonCredit(title: title, department: .acting, role: nonEmpty(item.character) ?? "Cast"))
        }
        for item in credits.crew {
            guard let title = title(item), let job = nonEmpty(item.job) else { continue }
            let department: PersonCredit.Department
            switch (job, item.department) {
            case ("Director", _): department = .directing
            case ("Creator", _): department = .creating
            case (_, "Writing"): department = .writing
            default: department = .other
            }
            result.append(PersonCredit(title: title, department: department, role: job))
        }
        return PersonDetails(
            summary: summary,
            biography: person.biography?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            birthday: date(person.birthday),
            deathday: date(person.deathday),
            placeOfBirth: nonEmpty(person.placeOfBirth),
            credits: result.sorted { ($0.title.releaseDate ?? .distantFuture) > ($1.title.releaseDate ?? .distantFuture) }
        )
    }

    // MARK: Pieces

    static let movieCrewJobs: [String] = [
        "Director", "Screenplay", "Writer", "Story", "Novel", "Director of Photography",
        "Original Music Composer", "Editor",
    ]

    static let seriesCrewJobs: Set<String> = ["Original Music Composer", "Director of Photography"]

    private static func keyCrew(_ crew: [TMDBCrewMember]) -> [CrewCredit] {
        var seen = Set<String>()
        return crew
            .filter { movieCrewJobs.contains($0.job) }
            .sorted { (movieCrewJobs.firstIndex(of: $0.job) ?? 99) < (movieCrewJobs.firstIndex(of: $1.job) ?? 99) }
            .compactMap { member -> CrewCredit? in
                guard seen.insert("\(member.id)|\(member.job)").inserted else { return nil }
                return CrewCredit(
                    person: PersonSummary(
                        id: .tmdb(member.id),
                        name: member.name,
                        department: member.knownForDepartment,
                        profile: TMDBImages.profile(member.profilePath)
                    ),
                    job: member.job
                )
            }
    }

    private static func castCredits(_ cast: [TMDBCastMember]) -> [CastCredit] {
        cast
            .sorted { ($0.order ?? .max) < ($1.order ?? .max) }
            .prefix(30)
            .map { member in
                CastCredit(
                    person: PersonSummary(
                        id: .tmdb(member.id),
                        name: member.name,
                        department: member.knownForDepartment,
                        profile: TMDBImages.profile(member.profilePath)
                    ),
                    character: nonEmpty(member.character),
                    episodeCount: nil
                )
            }
    }

    /// Embeddable YouTube trailers and teasers, best first (see `TrailerRanking`).
    static func trailers(_ videos: TMDBVideos?) -> [Trailer] {
        let candidates = (videos?.results ?? []).compactMap { video -> Trailer? in
            guard video.site == "YouTube", video.type == "Trailer" || video.type == "Teaser",
                  video.name.caseInsensitiveCompare("NOT AVAILABLE") != .orderedSame, // TMDB's name for a removed video
                  YouTubeEmbed.isValid(video.key),
                  let url = URL(string: "https://www.youtube.com/watch?v=\(video.key)")
            else { return nil }
            return Trailer(
                id: video.id,
                name: video.name,
                kind: video.type,
                url: url,
                thumbnailURL: URL(string: "https://i.ytimg.com/vi/\(video.key)/hqdefault.jpg"),
                isOfficial: video.official ?? false,
                youtubeKey: video.key,
                language: video.iso6391,
                publishedAt: video.publishedAt
            )
        }
        return Array(TrailerRanking.ordered(candidates).prefix(8))
    }

    /// The region's theatrical certification, falling back to any certification it lists.
    static func movieCertification(_ releaseDates: TMDBReleaseDates?, region: String = "US") -> String? {
        guard let regional = releaseDates?.results.first(where: { $0.iso31661 == region }) else { return nil }
        let theatrical = regional.releaseDates.first { $0.type == 3 && nonEmpty($0.certification) != nil }
        return nonEmpty((theatrical ?? regional.releaseDates.first { nonEmpty($0.certification) != nil })?.certification)
    }

    static func rating(average: Double?, count: Int?) -> CommunityRating? {
        guard let average, let count, count > 0 else { return nil }
        return CommunityRating(average: average, voteCount: count, source: source)
    }

    static func artwork(id: MediaID, poster: String?, backdrop: String?) -> Artwork {
        .generated(seed: id.description, poster: TMDBImages.poster(poster), backdrop: TMDBImages.backdrop(backdrop))
    }

    /// TMDB dates are calendar days ("2024-02-27"); they're anchored to local midnight so they
    /// display as the same day everywhere.
    static func date(_ string: String?) -> Date? {
        guard let string, string.count == 10 else { return nil }
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func nonEmpty(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}

// MARK: - Images

enum TMDBImages {
    private static let base = "https://image.tmdb.org/t/p/"

    static func poster(_ path: String?) -> RemoteImage? { image(path, small: "w342", large: "w780") }
    static func backdrop(_ path: String?) -> RemoteImage? { image(path, small: "w780", large: "w1280") }
    static func profile(_ path: String?) -> RemoteImage? { image(path, small: "w185", large: "h632") }
    static func still(_ path: String?) -> RemoteImage? { image(path, small: "w300", large: "original") }

    private static func image(_ path: String?, small: String, large: String) -> RemoteImage? {
        guard let path = TMDBMapper.nonEmpty(path), path.hasPrefix("/"),
              let smallURL = URL(string: base + small + path),
              let largeURL = URL(string: base + large + path)
        else { return nil }
        return RemoteImage(small: smallURL, large: largeURL)
    }
}

// MARK: - Genres

enum TMDBGenres {
    private static let byID: [Int: [Genre]] = [
        // Film genres
        28: [.action], 12: [.adventure], 16: [.animation], 35: [.comedy], 80: [.crime],
        99: [.documentary], 18: [.drama], 10751: [.family], 14: [.fantasy], 36: [.history],
        27: [.horror], 10402: [.music], 9648: [.mystery], 10749: [.romance], 878: [.scienceFiction],
        10770: [.tvMovie], 53: [.thriller], 10752: [.war], 37: [.western],
        // Series-only genres
        10759: [.action, .adventure], 10762: [.kids], 10763: [.news], 10764: [.reality],
        10765: [.scienceFiction, .fantasy], 10766: [.soap], 10767: [.talk], 10768: [.war],
    ]

    /// Genre ids TMDB uses only for series.
    private static let seriesOnlyIDs: Set<Int> = [10759, 10762, 10763, 10764, 10765, 10766, 10767, 10768]

    static func genres(forIDs ids: [Int]) -> [Genre] {
        var seen = Set<Genre>()
        return ids.flatMap { byID[$0] ?? [] }.filter { seen.insert($0).inserted }
    }

    /// The provider genre id to filter by, or `nil` when the provider has no such genre for the kind.
    static func id(for genre: Genre, kind: Title.Kind) -> Int? {
        switch kind {
        case .movie:
            return byID.first { key, value in !seriesOnlyIDs.contains(key) && value == [genre] }?.key
        case .series:
            switch genre {
            case .action, .adventure: return 10759
            case .scienceFiction, .fantasy: return 10765
            case .war: return 10768
            case .animation: return 16
            case .comedy: return 35
            case .crime: return 80
            case .documentary: return 99
            case .drama: return 18
            case .family: return 10751
            case .kids: return 10762
            case .mystery: return 9648
            case .news: return 10763
            case .reality: return 10764
            case .soap: return 10766
            case .talk: return 10767
            case .western: return 37
            case .history, .horror, .music, .romance, .thriller, .tvMovie: return nil
            }
        }
    }
}

// MARK: - Languages

enum TMDBLanguages {
    private static let english = Locale(identifier: "en_US")

    /// TMDB uses ISO 639-1 codes, plus "cn" for Cantonese and "xx" for no language.
    static func name(for code: String?) -> String? {
        guard let code = TMDBMapper.nonEmpty(code)?.lowercased() else { return nil }
        switch code {
        case "cn": return "Cantonese"
        case "xx": return nil
        default: return english.localizedString(forLanguageCode: code)
        }
    }

    /// The provider code for an English language name, e.g. "Korean" → "ko".
    static func code(forName name: String) -> String? {
        let lowered = name.lowercased()
        if lowered == "cantonese" { return "cn" }
        if lowered == "mandarin" { return "zh" }
        return Locale.LanguageCode.isoLanguageCodes
            .map(\.identifier)
            .filter { $0.count == 2 }
            .first { english.localizedString(forLanguageCode: $0)?.lowercased() == lowered }
    }
}
