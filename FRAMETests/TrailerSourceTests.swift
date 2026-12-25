import AVFoundation
import XCTest
@testable import FRAME

/// The virtual cinema's trailer sources: which trailers FRAME may project, how they're matched to
/// the film, and how failures are described.
final class TrailerSourceTests: XCTestCase {
    private let casablanca = CinemaFilm(id: .tmdb(.movie, 289), name: "Casablanca", year: 1942)

    // MARK: Matching and licences

    func testTrailersComeFromTheFilmsOwnWikidataEntry() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let trailers = try await WikimediaTrailers(get: http.get).trailers(tmdbID: "289", wikidataID: "Q132689", title: "Casablanca", year: 1942)
        let first = try XCTUnwrap(trailers.first)
        XCTAssertEqual(first.url.absoluteString, "https://upload.wikimedia.org/transcoded/Casablanca_trailer_(1942).webm.360p.mpeg4.mov")
        XCTAssertEqual(first.kind, .theatrical)
        XCTAssertEqual(first.license, "Public domain")
        XCTAssertEqual(first.provider, "Wikimedia Commons")
        XCTAssertEqual(first.credit, "Warner Bros.")
        XCTAssertEqual(first.title, "Casablanca trailer (1942)")
        XCTAssertEqual(trailers.map(\.kind), [.theatrical, .teaser], "Theatrical first, the teaser after")
        XCTAssertFalse(trailers.contains { $0.title.contains("(1942).webm") && $0.title == "Casablanca (1942)" }, "The full film is never offered as a trailer")
        XCTAssertFalse(trailers.contains { $0.title.contains("1992") }, "A trailer from another year isn't this release's")
    }

    func testAnEntryForAnotherFilmIsNeverUsed() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.entity(tmdb: "999"), members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let trailers = try await WikimediaTrailers(get: http.get).trailers(tmdbID: "289", wikidataID: "Q132689", title: "Casablanca", year: 1942)
        XCTAssertTrue(trailers.isEmpty)
    }

    func testWithoutAWikidataIDTheTitleIsLookedUpAndVerified() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let trailers = try await WikimediaTrailers(get: http.get).trailers(tmdbID: "289", wikidataID: nil, title: "Casablanca", year: 1942)
        XCTAssertFalse(trailers.isEmpty)
        let lookup = try XCTUnwrap(http.requests.first { $0.contains("wbgetentities") })
        XCTAssertTrue(lookup.contains("sites=enwiki"))
        XCTAssertTrue(lookup.contains("Casablanca%20(1942%20film)"))

        let other = FakeWikimedia(entity: SourceFixtures.entity(tmdb: "12345"), members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let none = try await WikimediaTrailers(get: other.get).trailers(tmdbID: "289", wikidataID: nil, title: "Casablanca", year: 1942)
        XCTAssertTrue(none.isEmpty, "A page with the same title but another TMDB id is another film")
    }

    func testOnlyFreeLicencesAreAccepted() {
        for licence in ["Public domain", "CC0", "CC BY 3.0", "CC BY-SA 4.0", "cc-by-sa-3.0", "PD"] {
            XCTAssertTrue(TrailerLicence.allowsProjection(licence), licence)
        }
        for licence in ["CC BY-NC 4.0", "CC BY-ND 4.0", "Fair use", "All rights reserved", ""] {
            XCTAssertFalse(TrailerLicence.allowsProjection(licence), licence)
        }
    }

    func testOnlyFormatsTheCinemaCanPlayAreOffered() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.webmOnlyVideoInfo)
        let trailers = try await WikimediaTrailers(get: http.get).trailers(tmdbID: "289", wikidataID: "Q132689", title: "Casablanca", year: 1942)
        XCTAssertTrue(trailers.isEmpty, "WebM-only files can't play in AVPlayer")
    }

    func testLongVideosAndNonFreeFilesAreNotTrailers() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.longAndNonFreeVideoInfo)
        let trailers = try await WikimediaTrailers(get: http.get).trailers(tmdbID: "289", wikidataID: "Q132689", title: "Casablanca", year: 1942)
        XCTAssertTrue(trailers.isEmpty)
    }

    // MARK: Resolution

    func testResolutionRanksDirectTrailersAndKeepsAVerifiedYouTubeLink() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: ["BkL9l7qovsE"]) }, get: http.get, cache: TrailerSourceCache(fileURL: nil))
        let resolution = try await resolver.resolve(casablanca)
        XCTAssertEqual(resolution.direct.map(\.kind), [.theatrical, .teaser])
        XCTAssertEqual(resolution.watch, WatchLink(url: URL(string: "https://www.youtube.com/watch?v=BkL9l7qovsE")!, isVerified: true))
        XCTAssertNil(resolution.directLookupIssue)
    }

    func testWithNoListedTrailerTheLinkIsASearchNeverCalledVerified() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.entity(tmdb: "157336", trailers: []), members: #"{"query":{"categorymembers":[]}}"#, videoInfo: #"{"query":{"pages":[]}}"#)
        let interstellar = CinemaFilm(id: .tmdb(.movie, 157336), name: "Interstellar", year: 2014)
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q13417189", youtube: []) }, get: http.get, cache: TrailerSourceCache(fileURL: nil))
        let resolution = try await resolver.resolve(interstellar)
        XCTAssertTrue(resolution.direct.isEmpty)
        XCTAssertFalse(resolution.watch.isVerified)
        XCTAssertEqual(resolution.watch.url.absoluteString, "https://www.youtube.com/results?search_query=Interstellar%202014%20official%20trailer")
        XCTAssertEqual(resolution.unavailableIssue, .noMetadata)
    }

    func testYouTubeOnlyFilmsAreUnavailableForImmersivePlayback() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.entity(tmdb: "157336", trailers: []), members: #"{"query":{"categorymembers":[]}}"#, videoInfo: #"{"query":{"pages":[]}}"#)
        let interstellar = CinemaFilm(id: .tmdb(.movie, 157336), name: "Interstellar", year: 2014)
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q13417189", youtube: ["zSWdZVtXT7E"]) }, get: http.get, cache: TrailerSourceCache(fileURL: nil))
        let resolution = try await resolver.resolve(interstellar)
        XCTAssertEqual(resolution.unavailableIssue, .immersiveUnavailable)
        XCTAssertTrue(resolution.watch.isVerified)
    }

    func testCompleteResultsAreCachedButNetworkFailuresAreNot() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let cache = TrailerSourceCache(fileURL: nil)
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: []) }, get: http.get, cache: cache)
        _ = try await resolver.resolve(casablanca)
        let afterFirst = http.requests.count
        _ = try await resolver.resolve(casablanca)
        XCTAssertEqual(http.requests.count, afterFirst, "The second look-up comes from the cache")

        let offline = FakeWikimedia(failure: URLError(.notConnectedToInternet))
        let freshCache = TrailerSourceCache(fileURL: nil)
        let flaky = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: ["BkL9l7qovsE"]) }, get: offline.get, cache: freshCache)
        let partial = try await flaky.resolve(casablanca)
        XCTAssertEqual(partial.directLookupIssue, .offline)
        let cached = await freshCache.resolution(for: "289")
        XCTAssertNil(cached, "An incomplete look-up is tried again next time")
    }

    func testAnUnplayableTrailerIsNotOfferedAgain() async throws {
        let http = FakeWikimedia(entity: SourceFixtures.casablancaEntity, members: SourceFixtures.casablancaMembers, videoInfo: SourceFixtures.casablancaVideoInfo)
        let cache = TrailerSourceCache(fileURL: nil)
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: []) }, get: http.get, cache: cache)
        let first = try await resolver.resolve(casablanca)
        await resolver.markUnplayable(try XCTUnwrap(first.direct.first?.url), casablanca.id)
        let again = try await resolver.resolve(casablanca)
        XCTAssertEqual(again.direct.map(\.kind), [.teaser])
    }

    func testTheCacheExpiresAndSurvivesRelaunch() async throws {
        let file = FileManager.default.temporaryDirectory.appending(component: "trailer-sources-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let start = Date(timeIntervalSince1970: 1_000_000)
        let resolution = TrailerResolution(direct: [], watch: WatchLink(url: URL(string: "https://www.youtube.com/watch?v=BkL9l7qovsE")!, isVerified: true))
        await TrailerSourceCache(fileURL: file, now: { start }).store(resolution, for: "289")
        let relaunched = TrailerSourceCache(fileURL: file, now: { start.addingTimeInterval(3600) })
        let restored = await relaunched.resolution(for: "289")
        XCTAssertEqual(restored, resolution)
        let later = TrailerSourceCache(fileURL: file, now: { start.addingTimeInterval(TrailerSourceCache.lifetime + 1) })
        let expired = await later.resolution(for: "289")
        XCTAssertNil(expired)
    }

    // MARK: Providers

    func testProvidersAreMergedAndRankedTogether() async throws {
        let teaserOnly = FakeProvider(name: "A", trailers: [Self.direct("a-teaser", kind: .teaser)])
        let theatrical = FakeProvider(name: "B", trailers: [Self.direct("b-main", kind: .theatrical)])
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: []) }, providers: [teaserOnly, theatrical], cache: TrailerSourceCache(fileURL: nil))
        let resolution = try await resolver.resolve(casablanca)
        XCTAssertEqual(resolution.direct.map(\.title), ["b-main", "a-teaser"])
    }

    func testOneFailingProviderDoesNotHideAnother() async throws {
        let failing = FakeProvider(name: "Down", failure: URLError(.timedOut))
        let working = FakeProvider(name: "Up", trailers: [Self.direct("main")])
        let cache = TrailerSourceCache(fileURL: nil)
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: []) }, providers: [failing, working], cache: cache)
        let resolution = try await resolver.resolve(casablanca)
        XCTAssertEqual(resolution.direct.map(\.title), ["main"])
        let cached = await cache.resolution(for: "289")
        XCTAssertNil(cached, "Incomplete (one provider down): asked again next time")
    }

    func testProvidersGetTheFilmsFullIdentity() async throws {
        let provider = FakeProvider(name: "Recorder", trailers: [])
        let resolver = TrailerSourceResolver.live(details: { _ in SourceFixtures.details(wikidata: "Q132689", youtube: [], imdb: "tt0034583") }, providers: [provider], cache: TrailerSourceCache(fileURL: nil))
        _ = try await resolver.resolve(casablanca)
        let lookup = try XCTUnwrap(provider.lookups.first)
        XCTAssertEqual(lookup, TrailerLookup(tmdbID: "289", wikidataID: "Q132689", imdbID: "tt0034583", title: "Casablanca", originalTitle: "Casablanca", year: 1942, language: "en"))
    }

    private static func direct(_ name: String, kind: DirectTrailer.Kind = .theatrical) -> DirectTrailer {
        DirectTrailer(url: URL(string: "https://example.org/\(name).mp4")!, title: name, kind: kind, provider: "Test", license: "CC0", credit: nil, pageURL: nil)
    }

    // MARK: Failures

    func testFailuresAreSortedIntoKindsViewersUnderstand() {
        XCTAssertEqual(TrailerIssueClassifier.issue(for: URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: URLError(.timedOut)), .temporaryNetwork)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: URLError(.networkConnectionLost)), .temporaryNetwork)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: URLError(.fileDoesNotExist)), .removed)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: URLError(.unsupportedURL)), .invalidSource)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: AVError(.fileFormatNotRecognized)), .unsupportedFormat)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: AVError(.decoderNotFound)), .unsupportedFormat)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: AVError(.contentIsNotAuthorized)), .restricted)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: AVError(.noLongerPlayable)), .expired)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: TrailerSourceError.http(404)), .removed)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: TrailerSourceError.http(410)), .removed)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: TrailerSourceError.http(403)), .restricted)
        XCTAssertEqual(TrailerIssueClassifier.issue(for: TrailerSourceError.http(503)), .temporaryNetwork)
        // Wrapped errors are unwrapped.
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: -11800, userInfo: [NSUnderlyingErrorKey: URLError(.notConnectedToInternet)])
        XCTAssertEqual(TrailerIssueClassifier.issue(for: wrapped), .offline)
    }

    func testViewersNeverSeeTechnicalCodes() {
        for issue in CinemaTrailerIssue.allCases {
            XCTAssertFalse(issue.message.contains { $0.isNumber }, "\(issue): \(issue.message)")
            XCTAssertFalse(issue.headline.isEmpty)
        }
        XCTAssertTrue(CinemaTrailerIssue.offline.offersRetry)
        XCTAssertTrue(CinemaTrailerIssue.temporaryNetwork.offersRetry)
        XCTAssertFalse(CinemaTrailerIssue.immersiveUnavailable.offersRetry)
        XCTAssertEqual(CinemaTrailerIssue.immersiveUnavailable.message, "This trailer is currently unavailable for immersive playback.")
    }
}

// MARK: - Fakes

private final class FakeProvider: DirectTrailerProvider, @unchecked Sendable {
    let name: String
    let trailers: [DirectTrailer]
    let failure: Error?
    private let lock = NSLock()
    private var recorded: [TrailerLookup] = []

    init(name: String, trailers: [DirectTrailer] = [], failure: Error? = nil) {
        self.name = name
        self.trailers = trailers
        self.failure = failure
    }

    var lookups: [TrailerLookup] { lock.withLock { recorded } }

    func trailers(for lookup: TrailerLookup) async throws -> [DirectTrailer] {
        lock.withLock { recorded.append(lookup) }
        if let failure { throw failure }
        return trailers
    }
}

private final class FakeWikimedia: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    let entity: String
    let members: String
    let videoInfo: String
    let failure: Error?

    init(entity: String = "", members: String = "", videoInfo: String = "", failure: Error? = nil) {
        self.entity = entity
        self.members = members
        self.videoInfo = videoInfo
        self.failure = failure
    }

    var requests: [String] { lock.withLock { log } }

    var get: @Sendable (URL) async throws -> Data {
        { [self] url in
            let text = url.absoluteString
            lock.withLock { log.append(text) }
            if let failure { throw failure }
            if text.contains("wbgetentities") { return Data(entity.utf8) }
            if text.contains("categorymembers") { return Data(members.utf8) }
            if text.contains("videoinfo") { return Data(videoInfo.utf8) }
            throw URLError(.badURL)
        }
    }
}

private enum SourceFixtures {
    static func entity(tmdb: String, trailers: [String] = ["Casablanca trailer (1942).webm"]) -> String {
        let trailerClaims = trailers.map {
            #"{"mainsnak":{"datavalue":{"value":"\#($0)"}},"qualifiers":{"P3831":[{"datavalue":{"value":{"id":"Q622550"}}}]}}"#
        }
        let fullFilm = #"{"mainsnak":{"datavalue":{"value":"Casablanca (1942).webm"}},"qualifiers":{"P3831":[{"datavalue":{"value":{"id":"Q89347362"}}}]}}"#
        return #"""
        {"entities":{"Q132689":{"id":"Q132689","claims":{
          "P4947":[{"mainsnak":{"datavalue":{"value":"\#(tmdb)"}}}],
          "P373":[{"mainsnak":{"datavalue":{"value":"Casablanca (film)"}}}],
          "P10":[\#((trailerClaims + [fullFilm]).joined(separator: ","))]
        }}}}
        """#
    }

    static let casablancaEntity = entity(tmdb: "289")

    static let casablancaMembers = #"""
    {"query":{"categorymembers":[
      {"ns":6,"title":"File:Casablanca trailer (1942).webm"},
      {"ns":6,"title":"File:Casablanca 1992 re-release trailer.webm"},
      {"ns":6,"title":"File:Casablanca, Trailer Screenshot.JPG"},
      {"ns":6,"title":"File:Casablanca teaser (1942).ogv"}
    ]}}
    """#

    static func page(_ title: String, licence: String = "Public domain", duration: Double = 134.3, derivatives: String? = nil, mime: String = "video/webm") -> String {
        let name = title.replacingOccurrences(of: " ", with: "_")
        let derivs = derivatives ?? #"[{"src":"https://upload.wikimedia.org/transcoded/\#(name).240p.vp9.webm","type":"video/webm; codecs=\"vp9, opus\"","width":310},{"src":"https://upload.wikimedia.org/transcoded/\#(name).360p.mpeg4.mov","type":"video/quicktime; codecs=\"mp4v\"","width":464}]"#
        return #"{"title":"File:\#(title)","videoinfo":[{"url":"https://upload.wikimedia.org/\#(name)","descriptionurl":"https://commons.wikimedia.org/wiki/File:\#(name)","mime":"\#(mime)","duration":\#(duration),"derivatives":\#(derivs),"extmetadata":{"LicenseShortName":{"value":"\#(licence)"},"Artist":{"value":"<a href=\"https://example.org\">Warner Bros.</a>"}}}]}"#
    }

    static let casablancaVideoInfo = #"{"query":{"pages":[\#(page("Casablanca trailer (1942).webm")),\#(page("Casablanca teaser (1942).ogv")),{"title":"File:Casablanca 1992 re-release trailer.webm","missing":true}]}}"#

    static let webmOnlyVideoInfo = #"{"query":{"pages":[\#(page("Casablanca trailer (1942).webm", derivatives: #"[{"src":"https://upload.wikimedia.org/x.240p.vp9.webm","type":"video/webm","width":310}]"#))]}}"#

    static let longAndNonFreeVideoInfo = #"{"query":{"pages":[\#(page("Casablanca trailer (1942).webm", duration: 5400)),\#(page("Casablanca teaser (1942).ogv", licence: "Fair use"))]}}"#

    static func details(wikidata: String?, youtube: [String], imdb: String? = nil) -> TitleDetails {
        var film = Title(id: .tmdb(.movie, 289), name: "Casablanca", artwork: .generated(seed: "289"))
        film.originalName = "Casablanca"
        film.year = 1942
        film.originalLanguageCode = "en"
        var details = TitleDetails(
            title: film, tagline: nil, status: nil, certification: nil, cast: [], crew: [], creators: [],
            trailers: youtube.map {
                Trailer(id: "id-\($0)", name: "Trailer", kind: "Trailer", url: URL(string: "https://www.youtube.com/watch?v=\($0)")!,
                        thumbnailURL: nil, isOfficial: true, youtubeKey: $0, language: "en")
            },
            seasons: [], numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil,
            similar: [], recommendations: [], countries: [], spokenLanguages: []
        )
        details.wikidataID = wikidata
        details.imdbID = imdb
        return details
    }
}
