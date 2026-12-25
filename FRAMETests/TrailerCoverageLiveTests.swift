import AVFoundation
import Supabase
import XCTest
@testable import FRAME

/// Live coverage run for the virtual cinema's trailer sources: how many real films can have their
/// official trailer projected on the 3D screen. Uses the production resolver, FRAME's real catalog
/// backend and Wikimedia's public APIs, and checks that each direct trailer actually loads in
/// AVPlayer. Only runs when asked (it makes a few hundred requests):
///
///     TEST_RUNNER_FRAME_TRAILER_COVERAGE=1 xcodebuild test ... -only-testing:FRAMETests/TrailerCoverageLiveTests
final class TrailerCoverageLiveTests: XCTestCase {
    struct Film {
        let title: String
        let year: Int
        let group: String
    }

    static let films: [Film] = [
        ("Hollywood blockbusters", [("Titanic", 1997), ("Jurassic Park", 1993), ("Avatar", 2009), ("Top Gun: Maverick", 2022), ("Star Wars", 1977), ("The Matrix", 1999)]),
        ("Marvel", [("Iron Man", 2008), ("The Avengers", 2012), ("Avengers: Endgame", 2019), ("Black Panther", 2018), ("Guardians of the Galaxy", 2014), ("Spider-Man: No Way Home", 2021)]),
        ("Christopher Nolan", [("Inception", 2010), ("Interstellar", 2014), ("The Dark Knight", 2008), ("Oppenheimer", 2023), ("Memento", 2000), ("Tenet", 2020)]),
        ("Animated", [("Toy Story", 1995), ("Spirited Away", 2001), ("Coco", 2017), ("The Lion King", 1994), ("Spider-Man: Into the Spider-Verse", 2018), ("Snow White and the Seven Dwarfs", 1937)]),
        ("Telugu", [("RRR", 2022), ("Baahubali: The Beginning", 2015), ("Pushpa: The Rise - Part 1", 2021), ("Kalki 2898-AD", 2024), ("Eega", 2012)]),
        ("Bollywood", [("3 Idiots", 2009), ("Dangal", 2016), ("Lagaan: Once Upon a Time in India", 2001), ("Sholay", 1975), ("Jawan", 2023)]),
        ("International", [("Parasite", 2019), ("Amélie", 2001), ("Pan's Labyrinth", 2006), ("Cinema Paradiso", 1988), ("Seven Samurai", 1954), ("City of God", 2002)]),
        ("Older classics", [("Casablanca", 1942), ("Citizen Kane", 1941), ("The Wizard of Oz", 1939), ("Gone with the Wind", 1939), ("It's a Wonderful Life", 1946), ("Night of the Living Dead", 1968), ("Psycho", 1960), ("Metropolis", 1927), ("Nosferatu", 1922), ("Charade", 1963), ("His Girl Friday", 1940), ("Sunset Boulevard", 1950), ("Vertigo", 1958), ("Singin' in the Rain", 1952), ("King Kong", 1933), ("Frankenstein", 1931), ("Dracula", 1931)]),
        ("Recent", [("Dune: Part Two", 2024), ("Wicked", 2024), ("Barbie", 2023), ("Sinners", 2025), ("Avengers: Doomsday", 2026), ("Dune: Part Three", 2026), ("Spider-Man: Brand New Day", 2026)]),
        ("Independent and open", [("Sintel", 2010), ("Big Buck Bunny", 2008), ("Tears of Steel", 2012), ("Elephants Dream", 2006), ("Cosmos Laundromat", 2015), ("Moonlight", 2016), ("Whiplash", 2014), ("Everything Everywhere All at Once", 2022)]),
    ].flatMap { group, films in films.map { Film(title: $0.0, year: $0.1, group: group) } }

    enum Outcome: String {
        case projected = "3D projection"
        case youtubeOnly = "YouTube only"
        case noTrailer = "No verified trailer"
        case temporaryError = "Temporary error"
        case directUnplayable = "Direct trailer found, not playable"
        case notFound = "Film not found on TMDB"
    }

    func testCoverage() async throws {
        guard ProcessInfo.processInfo.environment["FRAME_TRAILER_COVERAGE"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_FRAME_TRAILER_COVERAGE=1 to run the live coverage report")
        }
        guard let config = BackendConfig.main else { throw XCTSkip("No backend configured") }
        let supabase = FRAMESupabase.makeClient(config: config, session: URLSession(configuration: .ephemeral), storage: InMemoryAuthStorage())
        let catalog = TMDBCatalog.client(transport: .supabase(supabase), region: "US")
        let resolver = TrailerSourceResolver.live(details: { try await catalog.details($0) }, get: WikimediaHTTP.get, cache: TrailerSourceCache(fileURL: nil))

        var rows: [String] = []
        var counts: [Outcome: Int] = [:]
        for film in Self.films {
            var outcome: Outcome
            var detail = ""
            do {
                func search(year: Int?) async throws -> [Title] {
                    try await catalog.search(SearchQuery(text: film.title, scope: .movies, year: year), 1).items.compactMap {
                        if case let .title(title) = $0 { return title }
                        return nil
                    }
                }
                // TMDB dates some films by a later release (Casablanca: January 1943), so fall back
                // to a search without the year and allow a year either side.
                var results = try await search(year: film.year)
                if results.isEmpty { results = try await search(year: nil) }
                let match = results.first(where: { $0.year == film.year })
                    ?? results.first(where: { abs(($0.year ?? 0) - film.year) <= 1 })
                    ?? (results.first?.year == nil ? results.first : nil)
                guard let match else {
                    outcome = .notFound
                    record(&rows, &counts, film, outcome, "")
                    continue
                }
                let cinemaFilm = CinemaFilm(id: match.id, name: match.name, year: match.year)
                let resolution = try await resolver.resolve(cinemaFilm)
                if let playable = await firstPlayable(resolution.direct) {
                    outcome = .projected
                    detail = "\(playable.provider) · \(playable.license) · \(playable.title) · \(playable.kind)"
                } else if !resolution.direct.isEmpty {
                    outcome = .directUnplayable
                    detail = resolution.direct.map(\.title).joined(separator: "; ")
                } else if let issue = resolution.directLookupIssue {
                    outcome = .temporaryError
                    detail = "\(issue)" + (resolution.watch.isVerified ? " (YouTube trailer listed)" : "")
                } else if resolution.watch.isVerified {
                    outcome = .youtubeOnly
                    detail = resolution.watch.url.absoluteString
                } else {
                    outcome = .noTrailer
                    detail = "search link only"
                }
                detail = "TMDB \(match.id.value) · " + detail
            } catch {
                outcome = .temporaryError
                detail = "\(TrailerIssueClassifier.issue(for: error))"
            }
            record(&rows, &counts, film, outcome, detail)
            // Gentle on the providers.
            try await Task.sleep(for: .milliseconds(400))
        }
        let summary = [Outcome.projected, .youtubeOnly, .noTrailer, .directUnplayable, .temporaryError, .notFound]
            .map { "\($0.rawValue): \(counts[$0, default: 0])" }.joined(separator: " | ")
        print("COVERAGE-SUMMARY|total \(Self.films.count) | \(summary)")
        for row in rows { print("COVERAGE|\(row)") }
    }

    private func record(_ rows: inout [String], _ counts: inout [Outcome: Int], _ film: Film, _ outcome: Outcome, _ detail: String) {
        counts[outcome, default: 0] += 1
        rows.append("\(film.group)|\(film.title) (\(film.year))|\(outcome.rawValue)|\(detail)")
    }

    /// The first direct trailer AVPlayer can open, within 15 s each.
    private func firstPlayable(_ trailers: [DirectTrailer]) async -> DirectTrailer? {
        for trailer in trailers {
            let asset = AVURLAsset(url: trailer.url)
            let playable = await withTaskGroup(of: Bool.self) { group in
                group.addTask { (try? await asset.load(.isPlayable)) ?? false }
                group.addTask { try? await Task.sleep(for: .seconds(15)); return false }
                let first = await group.next() ?? false
                group.cancelAll()
                return first
            }
            if playable { return trailer }
        }
        return nil
    }
}
