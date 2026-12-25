import ComposableArchitecture
import Foundation

/// Release calendar, built from the catalog.
///
/// Film dates come from the catalog's regional theatrical release listing; series dates from the
/// next scheduled episode of shows the viewer saved, and from upcoming series premieres. Every
/// date is shown as reported by the catalog (labeled with its source), to the day — never with a
/// time unless one is published, and never invented.
@Reducer
struct UpcomingFeature {
    @ObservableState
    struct State: Equatable {
        var filter: MediaFilter = .all
        var releases: [UpcomingRelease] = []
        var episodes: [UpcomingEpisode] = []
        var isLoading = false
        var hasLoaded = false
        var errorMessage: String?
        /// The calendar on screen may be out of date: the catalog couldn't be reached.
        var isSavedCopy = false
        /// The saved shows and followed people the calendar was last loaded for.
        var loadedFor: Inputs?
        var path = StackState<CatalogPath.State>()
        @Shared(.tasteProfile) var tasteProfile: TasteProfile
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @Shared(.followedPeople) var followedPeople: IdentifiedArrayOf<FollowedPerson>

        struct Inputs: Equatable {
            var series: [MediaID]
            var people: [PersonID]
        }

        var inputs: Inputs {
            Inputs(series: watchlist.map(\.title).filter(\.isSeries).map(\.id), people: followedPeople.map(\.person.id))
        }

        /// People whose upcoming films the calendar includes.
        var following: [String] { followedPeople.map(\.person.name) }

        var visibleReleases: [UpcomingRelease] {
            switch filter {
            case .all: releases
            case .movies: releases.filter { !$0.title.isSeries }
            case .series: releases.filter { $0.title.isSeries }
            }
        }

        var visibleEpisodes: [UpcomingEpisode] {
            filter == .movies ? [] : episodes
        }

        var isEmpty: Bool { visibleReleases.isEmpty && visibleEpisodes.isEmpty }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case task
        case refreshPulled
        /// The tab was opened: loads again when the viewer has since saved a show or followed someone.
        case shown
        /// The catalog can be asked again: loads a calendar that couldn't, or is out of date.
        case connectionRestored
        case loaded(releases: [UpcomingRelease], episodes: [UpcomingEpisode], isSavedCopy: Bool)
        case failed(String)
        case releaseTapped(UpcomingRelease)
        case episodeTapped(UpcomingEpisode)
        case path(StackActionOf<CatalogPath>)
    }

    private enum CancelID { case load }

    /// How many upcoming films to look up regional dates for.
    static let filmLimit = 14
    static let seriesPremiereLimit = 8
    static let followedSeriesLimit = 10
    static let followedPeopleLimit = 6

    @Dependency(\.catalogClient) var catalogClient
    @Dependency(\.date.now) var now
    @Dependency(\.calendar) var calendar

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                guard !state.hasLoaded, !state.isLoading else { return .none }
                return load(&state)

            case .refreshPulled:
                return load(&state)

            case let .loaded(releases, episodes, isSavedCopy):
                state.isLoading = false
                state.hasLoaded = true
                state.errorMessage = nil
                state.isSavedCopy = isSavedCopy
                state.releases = releases
                state.episodes = episodes
                return .none

            case let .failed(message):
                state.isLoading = false
                state.hasLoaded = true
                state.errorMessage = message
                return .none

            case let .releaseTapped(release):
                state.path.append(.title(release.title))
                return .none

            case let .episodeTapped(episode):
                state.path.append(.title(episode.series))
                return .none

            case .shown:
                guard !state.isLoading, state.loadedFor != state.inputs || state.errorMessage != nil else { return .none }
                return load(&state)

            case .connectionRestored:
                guard state.errorMessage != nil || state.isSavedCopy || state.isLoading else { return .none }
                return load(&state)

            case .path:
                return .none
            }
        }
        .forEach(\.path, action: \.path) { CatalogPath() }
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        state.errorMessage = nil
        state.loadedFor = state.inputs
        let savedSeries = state.watchlist.map(\.title).filter(\.isSeries).prefix(Self.followedSeriesLimit)
        let followed = state.followedPeople.map(\.person.id).prefix(Self.followedPeopleLimit)
        let today = calendar.startOfDay(for: now)
        return .run { [catalogClient] send in
            do {
                let (calendar, isSavedCopy) = try await SavedCopies.tracking {
                    try await Self.calendar(from: catalogClient, savedSeries: Array(savedSeries), followed: Array(followed), today: today)
                }
                await send(.loaded(releases: calendar.releases, episodes: calendar.episodes, isSavedCopy: isSavedCopy))
            } catch is CancellationError {
                return
            } catch {
                await send(.failed(userMessage(for: error)))
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    private static func calendar(
        from catalogClient: CatalogClient, savedSeries: [Title], followed: [PersonID], today: Date
    ) async throws -> (releases: [UpcomingRelease], episodes: [UpcomingEpisode]) {
        async let films = catalogClient.list(.upcoming, 1)
        async let premieres = catalogClient.list(.seriesPremieres, 1)
        let (filmPage, premierePage) = try await (films, premieres)

        // Unreleased films by people the viewer follows.
        let fromFollowed = await withTaskGroup(of: [Title].self) { group in
            for id in followed {
                group.addTask {
                    guard let person = try? await catalogClient.person(id) else { return [] }
                    return person.credits
                        .map(\.title)
                        .filter { !$0.isSeries && ($0.releaseDate.map { $0 >= today } ?? false) }
                }
            }
            var titles: [Title] = []
            for await batch in group { titles += batch }
            return titles
        }
        var seen = Set<MediaID>()
        let candidates = (Array(fromFollowed.prefix(filmLimit)) + filmPage.items.prefix(filmLimit))
            .filter { seen.insert($0.id).inserted }

        // Regional theatrical dates need each film's release listing.
        let filmReleases = await withTaskGroup(of: UpcomingRelease?.self) { group in
            for title in candidates {
                group.addTask {
                    guard let details = try? await catalogClient.details(title.id),
                          let release = details.theatricalRelease,
                          release.date >= today
                    else { return nil }
                    return UpcomingRelease(
                        title: details.title,
                        release: ReleaseDate(date: release.date, precision: .day, confidence: .reported(source: TMDBMapper.source)),
                        venue: .theatrical
                    )
                }
            }
            var results: [UpcomingRelease] = []
            for await release in group { if let release { results.append(release) } }
            return results
        }

        let seriesReleases = premierePage.items.prefix(seriesPremiereLimit).compactMap { title -> UpcomingRelease? in
            guard let date = title.releaseDate, date >= today else { return nil }
            return UpcomingRelease(
                title: title,
                release: ReleaseDate(date: date, precision: .day, confidence: .reported(source: TMDBMapper.source)),
                venue: .seriesPremiere
            )
        }

        // Next episodes of series the viewer saved.
        let episodes = await withTaskGroup(of: UpcomingEpisode?.self) { group in
            for series in savedSeries {
                group.addTask {
                    guard let details = try? await catalogClient.details(series.id),
                          let next = details.nextEpisode,
                          let airDate = next.airDate, airDate >= today
                    else { return nil }
                    return UpcomingEpisode(
                        series: details.title,
                        season: next.season,
                        episode: next.number,
                        episodeTitle: next.name,
                        airDate: ReleaseDate(date: airDate, precision: .day, confidence: .reported(source: TMDBMapper.source)),
                        summary: nil
                    )
                }
            }
            var results: [UpcomingEpisode] = []
            for await episode in group { if let episode { results.append(episode) } }
            return results
        }

        // Answers arrive in any order. Within a day, keep the lists' own order, so the
        // calendar reads the same every time.
        let position = Dictionary((candidates.map(\.id) + savedSeries.map(\.id)).enumerated().map { ($1, $0) }) { first, _ in first }
        let releases = (filmReleases + seriesReleases)
            .sorted { ($0.release.date, position[$0.title.id] ?? .max) < ($1.release.date, position[$1.title.id] ?? .max) }
        let nextEpisodes = episodes
            .sorted { ($0.airDate.date, position[$0.series.id] ?? .max) < ($1.airDate.date, position[$1.series.id] ?? .max) }
        return (releases, nextEpisodes)
    }
}
