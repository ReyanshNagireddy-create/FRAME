import ComposableArchitecture
import XCTest
@testable import FRAME

/// Guards the data rules from the spec: every recommendation has a reason, favorites are never re-recommended, and dates never claim more certainty than they have.
final class ModelAndDataTests: XCTestCase {
    func testCatalogIDsAreUnique() {
        let ids = PlaceholderCatalog.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    func testEveryRecommendationHasAReason() {
        let feed = PlaceholderFeed.discover
        let all = [feed.featured] + feed.sections.flatMap(\.items)
        for recommendation in all {
            XCTAssertFalse(recommendation.reason.trimmingCharacters(in: .whitespaces).isEmpty, "\(recommendation.id)")
        }
        for section in feed.sections {
            XCTAssertFalse(section.reason.isEmpty, "Section \(section.id) needs a reason")
            XCTAssertEqual(section.items.count, Set(section.items.map(\.id)).count, "Duplicate in \(section.id)")
        }
    }

    func testFavoritesAreNeverRecommendedBack() {
        let favorites = Set(TasteProfile.sample.favoriteTitles.map(\.name))
        let feed = PlaceholderFeed.discover
        let recommended = Set(([feed.featured] + feed.sections.flatMap(\.items)).map(\.title.name))
        XCTAssertTrue(favorites.isDisjoint(with: recommended))
    }

    func testSampleFavoritesAreNamedPreciselyAndNeverGuessed() async throws {
        for reference in TasteProfile.sample.favoriteTitles {
            // Name and year, so the live catalog resolves the exact title.
            XCTAssertFalse(reference.name.isEmpty)
            XCTAssertNotNil(reference.year, reference.name)
            // The offline sample catalog matches exactly or not at all — it never substitutes.
            if let title = try await CatalogClient.sample.findTitle(reference) {
                XCTAssertEqual(title.name, reference.name)
                XCTAssertEqual(title.year, reference.year)
            }
        }
        XCTAssertTrue(TasteProfile.sample.favoriteTitles.contains { $0.kind == .series }, "Series favorites feed the TV filter")
    }

    func testMissingMetadataIsOmittedNotInvented() {
        let bare = Title(id: .tmdb(.movie, 1), name: "Untitled Project", artwork: .generated(seed: "1"))
        XCTAssertNil(bare.year)
        XCTAssertNil(bare.yearText)
        XCTAssertNil(bare.runtimeText)
        XCTAssertNil(bare.rating)
        XCTAssertEqual(bare.metaLine, "Film")
        XCTAssertEqual(bare.accessibilitySummary, "Untitled Project")

        let series = Title(id: .tmdb(.series, 2), name: "Pilot", artwork: .generated(seed: "2"))
        XCTAssertEqual(series.metaLine, "Series")
    }

    func testFewVotesAreNotPresentedAsAScore() {
        XCTAssertFalse(CommunityRating(average: 9.8, voteCount: 4, source: "TMDB").isMeaningful)
        XCTAssertTrue(CommunityRating(average: 7.1, voteCount: 2_400, source: "TMDB").isMeaningful)
    }

    func testMediaIDsAreProviderScoped() {
        XCTAssertNotEqual(MediaID.tmdb(.movie, 603), MediaID.tmdb(.series, 603), "A film and a series can share a number")
        XCTAssertEqual(MediaID.tmdb(.series, 1396).description, "tmdb:series:1396")
    }

    func testSavedTitlesGoStaleAfterTheRefreshInterval() {
        let title = Title(id: .tmdb(.movie, 1), name: "A", artwork: .generated(seed: "a"))
        let saved = SavedTitle(title: title, addedAt: Date(timeIntervalSince1970: 0))
        XCTAssertFalse(saved.isStale(now: Date(timeIntervalSince1970: 60)))
        XCTAssertTrue(saved.isStale(now: Date(timeIntervalSince1970: SavedTitle.refreshInterval + 1)))
        let sample = SavedTitle(title: PlaceholderCatalog.title("arrival"), addedAt: Date(timeIntervalSince1970: 0))
        XCTAssertFalse(sample.isStale(now: .distantFuture), "Sample titles never hit the network")
    }

    func testRuntimeFormatting() {
        var title = PlaceholderCatalog.title("dune-part-two")
        XCTAssertEqual(title.runtimeText, "2h 46m")
        title.runtimeMinutes = 120
        XCTAssertEqual(title.runtimeText, "2h")
        title.runtimeMinutes = 45
        XCTAssertEqual(title.runtimeText, "45m")
        title.runtimeMinutes = nil
        XCTAssertNil(title.runtimeText)
        XCTAssertEqual(title.metaLine, "2024 · Science Fiction")
    }

    func testSeriesMetaLineNeverClaimsARuntime() {
        let severance = PlaceholderCatalog.title("severance")
        XCTAssertEqual(severance.metaLine, "Series · 2022 · Science Fiction")
        XCTAssertEqual(severance.creditRole, "Created by")
    }

    func testReleaseDateNeverShowsMorePrecisionThanKnown() {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(year: 2027, month: 3, day: 12, hour: 21))!

        let monthOnly = ReleaseDate(date: date, precision: .month, confidence: .estimated(source: "Studio"))
        XCTAssertFalse(monthOnly.formattedDate().contains("12"))
        XCTAssertNil(monthOnly.formattedTime, "No time unless officially confirmed")
        XCTAssertFalse(monthOnly.isConfirmed)

        let dayNoTime = ReleaseDate(date: date, precision: .day, confidence: .confirmed)
        XCTAssertNil(dayNoTime.formattedTime)

        let confirmedTime = ReleaseDate(
            date: date,
            precision: .day,
            confidence: .confirmed,
            confirmedTime: .init(timeZoneIdentifier: "America/New_York")
        )
        XCTAssertNotNil(confirmedTime.formattedTime)
    }

    func testWatchlistToggleIsSymmetric() {
        let shared = Shared(value: IdentifiedArrayOf<SavedTitle>())
        let title = PlaceholderCatalog.title("arrival")
        XCTAssertTrue(shared.toggle(title, now: Date()))
        XCTAssertEqual(shared.wrappedValue.ids, [title.id])
        XCTAssertFalse(shared.toggle(title, now: Date()))
        XCTAssertTrue(shared.wrappedValue.isEmpty)
    }
}
