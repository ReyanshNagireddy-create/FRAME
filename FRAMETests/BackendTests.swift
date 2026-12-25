import Supabase
import XCTest
@testable import FRAME

/// The response cache, the library sync operations and the Supabase SDK wiring.
final class BackendTests: XCTestCase {
    // MARK: Cache

    @MainActor func testOfficialArtworkIsPreferredEverywhere() {
        let poster = RemoteImage(small: URL(string: "https://image.tmdb.org/t/p/w342/p.jpg")!, large: URL(string: "https://image.tmdb.org/t/p/w780/p.jpg")!)
        let backdrop = RemoteImage(small: URL(string: "https://image.tmdb.org/t/p/w780/b.jpg")!, large: URL(string: "https://image.tmdb.org/t/p/w1280/b.jpg")!)
        var title = PlaceholderCatalog.title("interstellar")

        title.artwork.poster = poster
        title.artwork.backdrop = backdrop
        XCTAssertEqual(PosterArtwork.officialImage(for: title, composition: .poster), poster)
        XCTAssertEqual(PosterArtwork.officialImage(for: title, composition: .backdrop), backdrop)

        title.artwork.backdrop = nil
        XCTAssertEqual(PosterArtwork.officialImage(for: title, composition: .backdrop), poster, "No backdrop: the official poster, not generated art")

        title.artwork.poster = nil
        XCTAssertNil(PosterArtwork.officialImage(for: title, composition: .poster), "Generated art only when there is no official image")
        XCTAssertNil(PosterArtwork.officialImage(for: title, composition: .backdrop))
    }

    @MainActor func testArtworkIsSharpForItsSizeWithoutDecodingMoreThanItNeeds() throws {
        let poster = try XCTUnwrap(TMDBImages.poster("/p.jpg")), backdrop = try XCTUnwrap(TMDBImages.backdrop("/b.jpg"))
        func pick(_ image: RemoteImage, _ kind: PosterArtwork.Composition, _ width: CGFloat) -> String {
            let rendition = PosterArtwork.rendition(of: image, kind: kind, width: width)
            let size = rendition.url.pathComponents.dropLast().last ?? ""
            return rendition.decodedWidth.map { "\(size) at \(Int($0))pt" } ?? size
        }
        XCTAssertEqual(pick(poster, .poster, 42), "w342 at 60pt", "Small rows don't hold full posters in memory")
        XCTAssertEqual(pick(poster, .poster, 108), "w342")
        XCTAssertEqual(pick(poster, .poster, 126), "w342", "Within a tenth of the ideal size, at half the memory")
        XCTAssertEqual(pick(poster, .poster, 170), "w500", "Grid cards need more than 342 pixels")
        XCTAssertEqual(pick(poster, .poster, 390), "w780")
        XCTAssertEqual(pick(backdrop, .backdrop, 260), "w780")
        XCTAssertEqual(pick(backdrop, .backdrop, 440), "w1280")
    }

    func testConcurrentIdenticalRequestsShareOneLoad() async throws {
        let cache = ResponseCache()
        let loads = LockedBox(0)
        try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    try await cache.data(for: "k", ttl: 60) {
                        loads.value += 1
                        try await Task.sleep(for: .milliseconds(50))
                        return Data("v".utf8)
                    }
                }
            }
            for try await data in group { XCTAssertEqual(data, Data("v".utf8)) }
        }
        XCTAssertEqual(loads.value, 1)
    }

    func testEntriesExpireAfterTheirTimeToLive() async throws {
        let clock = LockedBox(Date(timeIntervalSince1970: 0))
        let cache = ResponseCache(now: { clock.value })
        let loads = LockedBox(0)
        let load: @Sendable () async throws -> Data = { loads.value += 1; return Data() }

        _ = try await cache.data(for: "k", ttl: 600, load: load)
        clock.value = Date(timeIntervalSince1970: 599)
        _ = try await cache.data(for: "k", ttl: 600, load: load)
        XCTAssertEqual(loads.value, 1)
        clock.value = Date(timeIntervalSince1970: 601)
        _ = try await cache.data(for: "k", ttl: 600, load: load)
        XCTAssertEqual(loads.value, 2)
    }

    func testFailuresAreNotCached() async {
        let cache = ResponseCache()
        let loads = LockedBox(0)
        for _ in 0..<2 {
            _ = try? await cache.data(for: "k", ttl: 600) {
                loads.value += 1
                throw BackendError.offline
            }
        }
        XCTAssertEqual(loads.value, 2)
    }

    func testCacheEvictsTheLeastRecentlyUsed() async throws {
        let cache = ResponseCache(capacity: 2)
        _ = try await cache.data(for: "a", ttl: 600) { Data() }
        _ = try await cache.data(for: "b", ttl: 600) { Data() }
        _ = try await cache.data(for: "a", ttl: 600) { Data() } // touch a
        _ = try await cache.data(for: "c", ttl: 600) { Data() } // evicts b
        let count = await cache.count
        XCTAssertEqual(count, 2)
        let reloaded = LockedBox(false)
        _ = try await cache.data(for: "b", ttl: 600) { reloaded.value = true; return Data() }
        XCTAssertTrue(reloaded.value)
    }

    // MARK: Offline

    private func temporaryFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(component: "responses-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testASavedAnswerIsUsedWhenTheConnectionIsGone() async throws {
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        let cache = ResponseCache(now: { clock.value })
        _ = try await cache.data(for: "k", ttl: 600) { Data("saved".utf8) }
        clock.value += 86_400
        let offline = try await cache.data(for: "k", ttl: 600) { throw BackendError.offline }
        XCTAssertEqual(offline, Data("saved".utf8))
        let busy = try await cache.data(for: "k", ttl: 600) { throw BackendError.server(status: 502) }
        XCTAssertEqual(busy, Data("saved".utf8), "A server that's down is no different")
        let back = try await cache.data(for: "k", ttl: 600) { Data("new".utf8) }
        XCTAssertEqual(back, Data("new".utf8), "Asked again as soon as it can be")
    }

    func testAnswersSurviveARelaunch() async throws {
        let folder = temporaryFolder()
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        _ = try await ResponseCache(directory: folder, now: { clock.value }).data(for: "catalog/trending?page=1", ttl: 600) { Data("feed".utf8) }

        clock.value += 60
        let asked = LockedBox(false)
        let relaunched = ResponseCache(directory: folder, now: { clock.value })
        let fresh = try await relaunched.data(for: "catalog/trending?page=1", ttl: 600) { asked.value = true; return Data() }
        XCTAssertEqual(fresh, Data("feed".utf8))
        XCTAssertFalse(asked.value, "Still fresh: no request at all")

        clock.value += 86_400
        let stale = try await ResponseCache(directory: folder, now: { clock.value }).data(for: "catalog/trending?page=1", ttl: 600) { throw BackendError.offline }
        XCTAssertEqual(stale, Data("feed".utf8), "A day later and offline, the saved feed still opens")
    }

    func testASavedAnswerNeverHidesARealRefusal() async throws {
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        let cache = ResponseCache(now: { clock.value })
        _ = try await cache.data(for: "k", ttl: 600) { Data("saved".utf8) }
        clock.value += 86_400
        for refusal in [BackendError.notFound, .unauthorized, .catalogNotConnected] {
            do {
                _ = try await cache.data(for: "k", ttl: 600) { throw refusal }
                XCTFail("\(refusal) should be reported")
            } catch { XCTAssertEqual(error as? BackendError, refusal) }
        }
    }

    func testVeryOldAnswersAreGone() async throws {
        let folder = temporaryFolder()
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        _ = try await ResponseCache(directory: folder, now: { clock.value }).data(for: "k", ttl: 600) { Data("old".utf8) }
        clock.value += ResponseCache.keepFor + 1
        let cache = ResponseCache(directory: folder, now: { clock.value })
        do {
            _ = try await cache.data(for: "k", ttl: 600) { throw BackendError.offline }
            XCTFail("Too old to show")
        } catch { XCTAssertEqual(error as? BackendError, .offline) }
        await cache.prune()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)), [])
    }

    func testSavedAnswersStayWithinTheirSpace() async throws {
        let folder = temporaryFolder()
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        let cache = ResponseCache(directory: folder, diskLimit: 2_500, now: { clock.value })
        for index in 0..<5 {
            clock.value += 1
            _ = try await cache.data(for: "k\(index)", ttl: 600) { Data(repeating: 1, count: 1_000) }
        }
        await cache.prune()
        clock.value += 86_400
        let relaunched = ResponseCache(directory: folder, now: { clock.value })
        let newest = try await relaunched.data(for: "k4", ttl: 600) { throw BackendError.offline }
        XCTAssertEqual(newest.count, 1_000)
        let oldest = try? await relaunched.data(for: "k0", ttl: 600) { throw BackendError.offline }
        XCTAssertNil(oldest, "The oldest go first")
    }

    func testAScreenIsToldWhenItsAnswerIsASavedCopy() async throws {
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        let cache = ResponseCache(now: { clock.value })
        let fetched = try await SavedCopies.tracking { try await cache.data(for: "k", ttl: 600) { Data("saved".utf8) } }
        XCTAssertFalse(fetched.usedSavedCopy)
        let recent = try await SavedCopies.tracking { try await cache.data(for: "k", ttl: 600) { throw BackendError.offline } }
        XCTAssertFalse(recent.usedSavedCopy, "Still fresh, so nothing to say")

        clock.value += 86_400
        let old = try await SavedCopies.tracking {
            // As feeds load: many requests side by side, a layer or two down.
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask { try await cache.data(for: "k", ttl: 600) { throw BackendError.server(status: 502) } }
                group.addTask { try await cache.data(for: "other", ttl: 600) { Data() } }
                return try await group.reduce(into: 0) { count, _ in count += 1 }
            }
        }
        XCTAssertEqual(old.value, 2)
        XCTAssertTrue(old.usedSavedCopy)
    }

    /// Lists of what's coming ask for "from today on", so their address changes every day.
    func testADatedListStillOpensOfflineTheNextDay() async throws {
        let folder = temporaryFolder()
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        let isOnline = LockedBox(true)
        let asked = LockedBox<[String]>([])
        func transport() -> CatalogTransport {
            .cached(by: ResponseCache(directory: folder, now: { clock.value })) { _, query in
                guard isOnline.value else { throw BackendError.offline }
                let day = query.first { $0.name == "release_date.gte" }?.value ?? ""
                asked.value.append(day)
                return Data("from \(day)".utf8)
            }
        }
        func upcoming(from day: String, page: Int = 1) async throws -> String {
            let data = try await transport().get("/discover/movie", [
                URLQueryItem(name: "release_date.gte", value: day), URLQueryItem(name: "release_date.lte", value: "2027-07-15"),
                URLQueryItem(name: "page", value: "\(page)"),
            ]) { _ in true }
            return String(decoding: data, as: UTF8.self)
        }
        let monday = try await upcoming(from: "2027-01-15")
        XCTAssertEqual(monday, "from 2027-01-15")

        clock.value += 86_400
        isOnline.value = false
        let offline = try await upcoming(from: "2027-01-16")
        XCTAssertEqual(offline, "from 2027-01-15", "Yesterday's list, rather than nothing")
        let nextPage = try? await upcoming(from: "2027-01-16", page: 2)
        XCTAssertNil(nextPage, "Another page is another list")

        isOnline.value = true
        let tuesday = try await upcoming(from: "2027-01-16")
        XCTAssertEqual(tuesday, "from 2027-01-16")
        XCTAssertEqual(asked.value, ["2027-01-15", "2027-01-16"], "Online, a new day is always asked for")
    }

    func testAnAnswerThatCannotBeReadDoesNotReplaceAGoodOne() async throws {
        let clock = LockedBox(Date(timeIntervalSince1970: 1_000_000))
        let answer = LockedBox("good")
        let transport = CatalogTransport.cached(by: ResponseCache(now: { clock.value })) { _, _ in Data(answer.value.utf8) }
        func ask() async throws -> String {
            String(decoding: try await transport.get("/movie/1", []) { String(decoding: $0, as: UTF8.self) != "garbled" }, as: UTF8.self)
        }
        _ = try await ask()
        clock.value += 86_400
        answer.value = "garbled"
        let kept = try await ask()
        XCTAssertEqual(kept, "good")
        answer.value = "new"
        let retried = try await ask()
        XCTAssertEqual(retried, "new", "Try Again really asks again")
    }

    func testTimeToLiveFollowsHowFastDataChanges() {
        XCTAssertEqual(CatalogTransport.timeToLive(forPath: "/search/multi"), 600)
        XCTAssertEqual(CatalogTransport.timeToLive(forPath: "/trending/all/week"), 1_800)
        XCTAssertEqual(CatalogTransport.timeToLive(forPath: "/movie/now_playing"), 3_600)
        XCTAssertEqual(CatalogTransport.timeToLive(forPath: "/movie/603"), 21_600)
        // Far inside TMDB's six-month caching limit.
        XCTAssertLessThan(CatalogTransport.timeToLive(forPath: "/movie/603"), 180 * 24 * 3_600)
    }

    // MARK: Sync operations

    private let config = BackendConfig(baseURL: URL(string: "https://example.supabase.co")!, publishableKey: "sb_publishable_test")
    private let at = Date(timeIntervalSince1970: 1_800_000_000)
    private let user = "6f1c7a52-2d3e-4b8f-9a10-3c4d5e6f7a8b"

    private func row(_ operation: LibraryOperation) throws -> [String: AnyJSON] {
        switch operation {
        case let .upsert(_, _, row), let .insert(_, row): return row
        case .delete: throw XCTSkip("Deletes have no row")
        }
    }

    func testSavingUpsertsOnlyIDs() throws {
        let operation = LibraryOperation.make(for: .watchlist(.tmdb(.series, 1396), added: true, at: at), userID: user)
        guard case let .upsert(table, conflict, row) = operation else { return XCTFail("Expected an upsert") }
        XCTAssertEqual(table, "watchlist_items")
        XCTAssertEqual(conflict, "user_id,provider,media_type,provider_id")
        XCTAssertEqual(Set(row.keys), ["user_id", "provider", "media_type", "provider_id", "added_at"], "No catalog metadata is stored")
        XCTAssertEqual(row["user_id"], .string(user))
        XCTAssertEqual(row["media_type"], .string("tv"))
        XCTAssertEqual(row["provider_id"], .string("1396"))
        XCTAssertEqual(row["provider"], .string("tmdb"))
    }

    func testRemovingDeletesByKey() {
        let operation = LibraryOperation.make(for: .favorite(.tmdb(.movie, 27205), added: false, at: at), userID: user)
        XCTAssertEqual(operation, .delete(table: "favorite_titles", matching: [
            .init(column: "provider", value: "tmdb"),
            .init(column: "media_type", value: "movie"),
            .init(column: "provider_id", value: "27205"),
        ]))
    }

    func testRatingsUpsertAndClear() throws {
        let set = LibraryOperation.make(for: .rating(.tmdb(.movie, 1), value: 8, at: at), userID: user)
        XCTAssertEqual(try row(set)["rating"], .integer(8))
        let cleared = LibraryOperation.make(for: .rating(.tmdb(.movie, 1), value: nil, at: at), userID: user)
        guard case .delete(table: "title_ratings", _) = cleared else { return XCTFail("Clearing deletes the rating") }
    }

    func testViewingHistoryRecordsEpisodesOnlyForSeries() throws {
        let episode = LibraryOperation.make(for: .watched(.tmdb(.series, 1), at: at, season: 2, episode: 3), userID: user)
        XCTAssertEqual(episode.table, "viewing_history")
        XCTAssertEqual(try row(episode)["season_number"], .integer(2))
        XCTAssertEqual(try row(episode)["episode_number"], .integer(3))

        let film = LibraryOperation.make(for: .watched(.tmdb(.movie, 1), at: at, season: 2, episode: 3), userID: user)
        XCTAssertNil(try row(film)["season_number"], "The schema allows episode numbers only for series")
    }

    func testFollowingAPerson() throws {
        let operation = LibraryOperation.make(for: .follow(.tmdb(137427), role: .director, followed: true, at: at), userID: user)
        guard case let .upsert(table, conflict, row) = operation else { return XCTFail("Expected an upsert") }
        XCTAssertEqual(table, "followed_people")
        XCTAssertEqual(conflict, "user_id,provider,provider_person_id")
        XCTAssertEqual(row["role"], .string("director"))
        XCTAssertEqual(row["provider_person_id"], .string("137427"))
    }

    func testPreferencesSendOnlyWhatIsKnown() throws {
        let operation = LibraryOperation.make(for: .preferences(region: "US", favoriteGenres: nil, languages: nil), userID: user)
        guard case let .upsert(table, conflict, row) = operation else { return XCTFail("Expected an upsert") }
        XCTAssertEqual(table, "user_preferences")
        XCTAssertEqual(conflict, "user_id")
        XCTAssertEqual(Set(row.keys), ["user_id", "region"], "Unknown preferences are left untouched")
        XCTAssertFalse(LibraryChange.preferences(region: nil, favoriteGenres: nil, languages: nil).isSyncable)
    }

    func testLaterChangesReplaceEarlierOnesInTheQueue() {
        let id = MediaID.tmdb(.movie, 1)
        XCTAssertEqual(LibraryChange.watchlist(id, added: true, at: at).coalescingKey, LibraryChange.watchlist(id, added: false, at: at).coalescingKey)
        XCTAssertNil(LibraryChange.watched(id, at: at, season: nil, episode: nil).coalescingKey, "Every viewing is kept")
        XCTAssertFalse(LibraryChange.watchlist(PlaceholderCatalog.title("arrival").id, added: true, at: at).isSyncable)
    }

    // MARK: Supabase SDK

    /// A client whose requests go to `StubURLProtocol` and whose session lives in memory.
    private func stubbedClient() -> SupabaseClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return FRAMESupabase.makeClient(config: config, session: URLSession(configuration: configuration), storage: InMemoryAuthStorage())
    }

    private func engine(_ client: SupabaseClient) -> LibrarySyncEngine {
        LibrarySyncEngine(auth: .supabase(client), store: .supabase(client), outboxURL: nil, defaults: nil)
    }

    func testSignedOutViewersKeepChangesOnTheDevice() async {
        StubURLProtocol.handler = { request in
            XCTFail("Nothing is sent without an account: \(request.url?.path() ?? "")")
            return (500, "")
        }
        let engine = engine(stubbedClient())

        await engine.record(.watchlist(.tmdb(.movie, 1), added: true, at: at))
        let status = await engine.flush()
        XCTAssertEqual(status, .localOnly(BackendError.signedOut.message))
        let pending = await engine.pendingCount
        XCTAssertEqual(pending, 1, "The change waits on the device")

        await engine.reset()
        let afterReset = await engine.pendingCount
        XCTAssertEqual(afterReset, 0, "Signing out drops changes that belonged to the account")
    }

    func testASignedInAccountSyncsAsItself() async throws {
        let sent = LockedBox<[String]>([])
        let user = self.user
        StubURLProtocol.handler = { request in
            sent.value.append("\(request.httpMethod ?? "") \(request.url?.path() ?? "")")
            if request.url?.path() == "/auth/v1/token" {
                return (200, Self.sessionJSON(userID: user))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer access-token", "Writes go out as the signed-in viewer")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "sb_publishable_test", "Only the publishable key is sent")
            XCTAssertEqual(request.url?.query()?.removingPercentEncoding, "on_conflict=user_id,provider,media_type,provider_id")
            return (201, "")
        }
        let client = stubbedClient()
        _ = try await client.auth.signIn(email: "viewer@example.com", password: "fixture-only-1")
        let engine = engine(client)

        await engine.record(.favorite(.tmdb(.movie, 9), added: true, at: at))
        let pending = await engine.pendingCount
        XCTAssertEqual(pending, 0)
        XCTAssertEqual(sent.value, ["POST /auth/v1/token", "POST /rest/v1/favorite_titles"])
    }

    // MARK: Email accounts (production)

    private var emailAccount: Account {
        Account(
            id: user, provider: .supabase, email: "viewer@example.com",
            profile: UserProfile(displayName: "Test Viewer", username: "taken"),
            onboardingCompleted: true, createdAt: at
        )
    }

    func testATakenUsernameInTheBackendReadsAsTaken() async {
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path(), "/rest/v1/profiles")
            return (409, #"{"code":"23505","details":"Key (username)=(taken) already exists.","hint":null,"message":"duplicate key value violates unique constraint \"profiles_username_key\""}"#)
        }
        do {
            _ = try await AccountClient.supabase(stubbedClient()).save(emailAccount)
            XCTFail("The conflict should be reported")
        } catch {
            XCTAssertEqual(error as? AccountError, .usernameTaken)
        }
    }

    func testSavingTasteReplacesTheViewersFavoritePeople() async throws {
        let sent = LockedBox<[String]>([])
        let bodies = LockedBox<[String]>([])
        StubURLProtocol.handler = { request in
            sent.value.append("\(request.httpMethod ?? "") \(request.url?.path() ?? "")\(request.url?.query().map { "?\($0)" } ?? "")")
            if let body = request.httpBody ?? request.httpBodyStream.map(Self.read) {
                bodies.value.append(String(decoding: body, as: UTF8.self))
            }
            return (201, "")
        }
        var taste = TasteProfile.empty
        taste.favoriteGenres = [.comedy]
        taste.discovery = .adventurous
        taste.setFavoritePeople([FavoritePerson(person: PersonSummary(id: .tmdb(7), name: "Fixture Director"), role: .director)])

        try await AccountClient.supabase(stubbedClient()).saveTaste(emailAccount, taste)

        XCTAssertEqual(sent.value.count, 3)
        XCTAssertTrue(sent.value[0].hasPrefix("POST /rest/v1/user_preferences"))
        XCTAssertEqual(sent.value[1], "DELETE /rest/v1/favorite_people?user_id=eq.\(user)", "Only the viewer's own rows are cleared")
        XCTAssertTrue(sent.value[2].hasPrefix("POST /rest/v1/favorite_people"))
        XCTAssertTrue(bodies.value.contains { $0.contains("\"discovery\":\"adventurous\"") })
        XCTAssertTrue(bodies.value.contains { $0.contains("\"provider_person_id\":\"7\"") && $0.contains("\"role\":\"director\"") })
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    func testAnEmptyQueueNeverClaimsASync() async {
        let status = await engine(stubbedClient()).flush()
        XCTAssertEqual(status, .idle, "Nothing has been confirmed by the backend")
    }

    func testCatalogCallsGoThroughTheCatalogFunction() async throws {
        let seen = LockedBox<URLRequest?>(nil)
        StubURLProtocol.handler = { request in
            seen.value = request
            return (200, #"{"page":1,"results":[],"total_pages":1,"total_results":0}"#)
        }
        let transport = CatalogTransport.supabase(stubbedClient())
        _ = try await transport.get("/search/multi", [URLQueryItem(name: "query", value: "heat"), URLQueryItem(name: "page", value: "1")]) { _ in true }

        let request = try XCTUnwrap(seen.value)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path(), "/functions/v1/catalog/search/multi")
        XCTAssertEqual(request.url?.query(), "page=1&query=heat")
        XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "sb_publishable_test")
    }

    func testCatalogCredentialProblemsReadAsNotConnected() async {
        for (status, body) in [(503, #"{"error":"catalog_not_configured"}"#), (502, #"{"error":"catalog_auth_failed"}"#)] {
            StubURLProtocol.handler = { _ in (status, body) }
            do {
                _ = try await CatalogTransport.supabase(stubbedClient()).get("/trending/all/day", []) { _ in true }
                XCTFail("Expected an error for \(status)")
            } catch {
                XCTAssertEqual(error as? BackendError, .catalogNotConnected)
            }
        }
    }

    /// A session response in the shape Supabase Auth returns.
    private static func sessionJSON(userID: String) -> String {
        let expiresAt = Int(Date().timeIntervalSince1970) + 3600
        return """
        {"access_token":"access-token","token_type":"bearer","expires_in":3600,"expires_at":\(expiresAt),
         "refresh_token":"refresh-token","user":{"id":"\(userID)","aud":"authenticated","role":"authenticated",
         "email":"viewer@example.com","app_metadata":{},"user_metadata":{},"is_anonymous":false,
         "created_at":"2026-12-18T21:00:00.000000Z","updated_at":"2026-12-18T21:00:00.000000Z"}}
        """
    }
}

/// Keeps a test client's session in memory instead of the Keychain.
struct InMemoryAuthStorage: AuthLocalStorage {
    private let items = LockedBox<[String: Data]>([:])

    func store(key: String, value: Data) throws { items.value[key] = value }
    func retrieve(key: String) throws -> Data? { items.value[key] }
    func remove(key: String) throws { items.value[key] = nil }
}

/// Answers URL requests in tests without the network.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, String))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLProtocol strips httpBody into a stream; tests only inspect headers and paths.
        let (status, body) = Self.handler?(request) ?? (500, "")
        // Supabase stamps every response with the API version the SDK asked for.
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": "application/json",
            "X-Supabase-Api-Version": "2024-01-01",
        ])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
