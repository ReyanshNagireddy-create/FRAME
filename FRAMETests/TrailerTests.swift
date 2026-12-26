import ComposableArchitecture
import XCTest

@testable import FRAME

final class TrailerTests: XCTestCase {
    private static func video(_ key: String, type: String = "Trailer", site: String = "YouTube", official: Bool = true, language: String? = "en", published: String = "2024-01-01T00:00:00.000Z", name: String? = nil) -> TMDBVideo {
        TMDBVideo(id: "v-\(key)", key: key, site: site, type: type, name: name ?? "Video \(key)", official: official, publishedAt: published, iso6391: language)
    }

    func testOnlyEmbeddableYouTubeTrailersAndTeasersAreKept() {
        let trailers = TMDBMapper.trailers(TMDBVideos(results: [
            Self.video("dQw4w9WgXcQ"),
            Self.video("abcdefghijk", site: "Vimeo"),
            Self.video("featurette1", type: "Featurette"),
            Self.video(""),
            Self.video("not a key!"),
            Self.video("teaser12345", type: "Teaser"),
        ]))
        XCTAssertEqual(trailers.map(\.youtubeKey), ["dQw4w9WgXcQ", "teaser12345"])
        XCTAssertEqual(trailers.first?.language, "en")
    }

    func testOfficialEnglishTrailersComeFirstThenOfficialTeasers() {
        let ordered = TMDBMapper.trailers(TMDBVideos(results: [
            Self.video("frenchTrlr1", language: "fr"),
            Self.video("unofficial1", official: false),
            Self.video("officialTsr", type: "Teaser"),
            Self.video("officialOld", published: "2020-01-01T00:00:00.000Z"),
            Self.video("officialNew", published: "2025-06-01T00:00:00.000Z"),
        ]))
        XCTAssertEqual(ordered.map(\.youtubeKey), ["officialNew", "officialOld", "officialTsr", "unofficial1", "frenchTrlr1"])
    }

    func testSpecialCutsComeAfterTheFilmsRegularTrailers() {
        let ordered = TMDBMapper.trailers(TMDBVideos(results: [
            Self.video("fanEdit0001", published: "2026-06-01T00:00:00.000Z", name: "Official Fan Edit Trailer"),
            Self.video("signLang001", published: "2026-05-01T00:00:00.000Z", name: "Official Trailer (ASL)"),
            Self.video("teaser00001", type: "Teaser", published: "2026-04-01T00:00:00.000Z"),
            Self.video("regular0001", published: "2025-11-01T00:00:00.000Z", name: "Official Trailer"),
        ]))
        XCTAssertEqual(ordered.map(\.youtubeKey), ["regular0001", "fanEdit0001", "signLang001", "teaser00001"])
        let ordinary = TMDBMapper.trailers(TMDBVideos(results: [
            Self.video("islands0001", published: "2026-06-01T00:00:00.000Z", name: "Fantasy Island Official Trailer"),
            Self.video("islands0002", published: "2025-06-01T00:00:00.000Z", name: "Official Trailer"),
        ]))
        XCTAssertEqual(ordinary.first?.youtubeKey, "islands0001", "Only whole words mark a special cut")
    }

    /// TMDB renames a video "NOT AVAILABLE" once YouTube has removed it.
    func testVideosTMDBMarksAsRemovedAreLeftOut() {
        let trailers = TMDBMapper.trailers(TMDBVideos(results: [
            Self.video("removed0001", published: "2025-05-19T17:39:14.000Z", name: "NOT AVAILABLE"),
            Self.video("working0001", official: false, published: "2012-04-13T15:07:35.000Z", name: "Not Available in Stores Official Trailer"),
        ]))
        XCTAssertEqual(trailers.map(\.youtubeKey), ["working0001"])
    }

    func testTeasersAreTheFallbackWhenThereIsNoTrailer() {
        let ordered = TMDBMapper.trailers(TMDBVideos(results: [Self.video("unoffTeaser", type: "Teaser", official: false), Self.video("offclTeaser", type: "Teaser")]))
        XCTAssertEqual(ordered.first?.youtubeKey, "offclTeaser")
    }

    func testTheEmbedAddressUsesYouTubesOfficialFormat() {
        XCTAssertEqual(YouTubeEmbed.url(for: "dQw4w9WgXcQ")?.absoluteString, "https://www.youtube.com/embed/dQw4w9WgXcQ?playsinline=1")
        XCTAssertNil(YouTubeEmbed.url(for: "bad key"))
        XCTAssertTrue(YouTubeEmbed.isValid("a_B-1234567"))
        XCTAssertFalse(YouTubeEmbed.isValid("short"))
        XCTAssertFalse(YouTubeEmbed.isValid("<script>abc"))
    }

    func testTrailersAreCachedPerFilm() async throws {
        let loads = LockedBox<[MediaID]>([])
        let client = TrailerClient.cached { id in
            loads.value.append(id)
            return TMDBMapper.trailers(TMDBVideos(results: [Self.video(id == .tmdb(.movie, 1) ? "filmOne0001" : "filmTwo0002")]))
        }
        let first = try await client.trailers(.tmdb(.movie, 1))
        let again = try await client.trailers(.tmdb(.movie, 1))
        let other = try await client.trailers(.tmdb(.movie, 2))
        XCTAssertEqual(first.map(\.youtubeKey), ["filmOne0001"])
        XCTAssertEqual(again, first)
        XCTAssertEqual(other.map(\.youtubeKey), ["filmTwo0002"], "Each film gets its own trailer")
        XCTAssertEqual(loads.value, [.tmdb(.movie, 1), .tmdb(.movie, 2)], "Fetched once per film")
    }

    func testFailuresAreNotCached() async throws {
        let attempts = LockedBox(0)
        let client = TrailerClient.cached { _ in
            attempts.value += 1
            if attempts.value == 1 { throw BackendError.notConfigured }
            return TMDBMapper.trailers(TMDBVideos(results: [Self.video("recovered01")]))
        }
        do {
            _ = try await client.trailers(.tmdb(.movie, 1))
            XCTFail("The first load fails")
        } catch {}
        let retried = try await client.trailers(.tmdb(.movie, 1))
        XCTAssertEqual(retried.map(\.youtubeKey), ["recovered01"], "A retry after a network failure can succeed")
    }
}
