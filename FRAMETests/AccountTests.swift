import ComposableArchitecture
import Supabase
import XCTest
@testable import FRAME

/// Accounts: validation, local profiles, signing in and out, onboarding and editing, the
/// email sign-in screens, restoring an email account's library, and discovery ordering.
@MainActor
final class AccountTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func title(_ id: Int, _ kind: Title.Kind = .movie, _ name: String = "Fixture") -> Title {
        Title(id: .tmdb(kind, id), name: name, artwork: .generated(seed: "\(id)"))
    }

    private func account(_ id: String = "profile-1", onboarded: Bool = true, username: String = "testviewer") -> Account {
        Account(
            id: id, provider: .local, email: nil,
            profile: UserProfile(displayName: "Test Viewer", username: username),
            onboardingCompleted: onboarded, createdAt: date
        )
    }

    private func temporaryFolder() -> URL {
        URL.temporaryDirectory.appending(component: "FRAMEProfiles-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    // MARK: Validation

    func testProfileFieldsExplainWhatToFix() {
        XCTAssertEqual(AccountValidation.displayNameError("   "), "Enter your name.")
        XCTAssertNil(AccountValidation.displayNameError("Test Viewer"))
        XCTAssertNotNil(AccountValidation.displayNameError(String(repeating: "a", count: 41)))

        XCTAssertEqual(AccountValidation.normalizedUsername("  @Test_Viewer "), "test_viewer")
        XCTAssertNil(AccountValidation.usernameError("@Test_Viewer"), "Case and a leading @ are forgiven")
        XCTAssertEqual(AccountValidation.usernameError(""), "Choose a username.")
        XCTAssertEqual(AccountValidation.usernameError("ab"), "Use at least 3 characters.")
        XCTAssertEqual(AccountValidation.usernameError(String(repeating: "a", count: 21)), "Use 20 characters or fewer.")
        XCTAssertEqual(AccountValidation.usernameError("two words"), "Use only letters, numbers and underscores.")
        XCTAssertEqual(AccountValidation.usernameError("émile"), "Use only letters, numbers and underscores.")
    }

    func testSignInFieldsExplainWhatToFix() {
        XCTAssertNil(AccountValidation.emailError(" viewer@example.com "))
        XCTAssertEqual(AccountValidation.emailError(""), "Enter your email address.")
        XCTAssertEqual(AccountValidation.emailError("viewer@example"), "Enter a valid email address.")
        XCTAssertEqual(AccountValidation.passwordError("short1"), "Use at least 8 characters.")
        XCTAssertEqual(AccountValidation.passwordError("lettersonly"), "Use at least one letter and one number.")
        XCTAssertEqual(AccountValidation.passwordError("12345678"), "Use at least one letter and one number.")
        XCTAssertNil(AccountValidation.passwordError("fixture-only-1"))
    }

    func testANewTasteProfileStartsEmpty() {
        XCTAssertFalse(TasteProfile.empty.hasPreferences, "FRAME never assigns preferences on its own")
        XCTAssertFalse(TasteProfile.empty.isSample)
    }

    // MARK: Local profiles

    func testLocalProfilesEachKeepTheirOwnPictureAndLibrary() async throws {
        let ids = LockedBox(0)
        let store = LocalProfileStore(root: temporaryFolder(), now: { [date] in date }, makeID: {
            ids.value += 1
            return "p\(ids.value)"
        })

        let first = try await store.create(UserProfile(displayName: "First", username: "first"))
        do {
            _ = try await store.create(UserProfile(displayName: "Copy", username: "first"))
            XCTFail("Usernames are unique on the device")
        } catch {
            XCTAssertEqual(error as? AccountError, .usernameTaken)
        }
        let second = try await store.create(UserProfile(displayName: "Second", username: "second"))
        var clash = second
        clash.profile.username = "first"
        do {
            _ = try await store.save(clash)
            XCTFail("Renaming onto a taken username is refused")
        } catch {
            XCTAssertEqual(error as? AccountError, .usernameTaken)
        }

        _ = try await store.saveAvatar(Data([1, 2, 3]), for: first.id)
        let picture = await store.avatar(for: first.id)
        XCTAssertEqual(picture, Data([1, 2, 3]))
        let secondPicture = await store.avatar(for: second.id)
        XCTAssertNil(secondPicture)

        var library = LibrarySnapshot.empty
        library.watchlist = [SavedTitle(title: title(1), addedAt: date)]
        library.tasteProfile.favoriteGenres = [.comedy]
        await store.storeLibrary(library, for: first.id)
        let restored = await store.library(for: first.id)
        XCTAssertEqual(restored, library)
        let secondLibrary = await store.library(for: second.id)
        XCTAssertNil(secondLibrary, "Profiles never share a library")

        await store.delete(first.id)
        let remaining = try await store.profiles()
        XCTAssertEqual(remaining.map(\.id), [second.id])
        let deletedPicture = await store.avatar(for: first.id)
        XCTAssertNil(deletedPicture, "Deleting a profile removes its picture and library")
    }

    // MARK: Session

    func testDeletingAProfileDeletesWhatFRAMELearnedForIt() async throws {
        let account = account()
        let intelligence = IntelligenceClient.store(IntelligenceStore(root: temporaryFolder()))
        let other = IntelligenceProfile(id: "someone-else")
        for profile in [IntelligenceProfile(account: account), other] {
            try await intelligence.record(FeedbackEvent(id: UUID(), titleID: nil, kind: .exclude(feature: "genre:horror"), createdAt: date), profile)
        }
        var state = AccountFeature.State()
        state.$account.withLock { $0 = account }
        state.settings = AccountSettingsFeature.State(account: account)

        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.intelligenceClient = intelligence
            $0.accountClient.savedProfiles = { [] }
        }
        store.exhaustivity = .off

        await store.send(.settings(.presented(.delegate(.deleted))))
        await store.receive(\.signedOut)
        await store.finish()
        let deletedProfile = await intelligence.events(IntelligenceProfile(account: account))
        let otherProfile = await intelligence.events(other)
        XCTAssertTrue(deletedProfile.isEmpty)
        XCTAssertEqual(otherProfile.count, 1, "Other profiles keep theirs")
    }

    func testDeletingAProfileDeletesItsFrillionReels() async {
        let account = account()
        func reel(_ id: String) -> DailyReel { DailyReel(id: "2026-12-21", profileID: id, number: 3, packVersion: 1, movieIDs: [1]) }
        @Shared(.frillionArchive(account.id)) var theirs = FrillionArchive()
        @Shared(.frillionArchive("guest")) var guests = FrillionArchive()
        $theirs.withLock { $0.store(reel(account.id)) }
        $guests.withLock { $0.store(reel("guest")) }
        var state = AccountFeature.State()
        state.$account.withLock { $0 = account }
        state.settings = AccountSettingsFeature.State(account: account)

        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.accountClient.savedProfiles = { [] }
        }
        store.exhaustivity = .off

        await store.send(.settings(.presented(.delegate(.deleted))))
        await store.receive(\.signedOut)
        await store.finish()
        XCTAssertTrue(theirs.reels.isEmpty)
        XCTAssertEqual(guests.reels.count, 1, "Guest reels stay")
    }

    func testSigningOutKeepsTheLibraryWithTheProfileAndClearsTheApp() async {
        let stored = LockedBox<LibrarySnapshot?>(nil)
        let account = account()
        var state = AccountFeature.State()
        state.$account.withLock { $0 = account }
        state.$watchlist.withLock { $0 = [SavedTitle(title: title(1), addedAt: date)] }
        state.$favorites.withLock { $0 = [SavedTitle(title: title(2), addedAt: date)] }
        state.$tasteProfile.withLock { $0.favoriteGenres = [.comedy] }
        state.avatar = Data([9])

        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.accountClient.storeLibrary = { _, library in stored.value = library }
            $0.accountClient.savedProfiles = { [account] }
            $0.accountClient.avatar = { _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.signOutTapped)
        await store.send(.alert(.presented(.confirmSignOut)))
        await store.receive(\.signedOut)

        XCTAssertNil(store.state.account)
        XCTAssertNil(store.state.avatar)
        XCTAssertTrue(store.state.watchlist.isEmpty, "The next person never sees this profile's library")
        XCTAssertTrue(store.state.favorites.isEmpty)
        XCTAssertEqual(store.state.tasteProfile, .empty)
        XCTAssertEqual(store.state.savedProfiles, [account])
        XCTAssertEqual(stored.value?.watchlist.map(\.id), [.tmdb(.movie, 1)])
        XCTAssertEqual(stored.value?.favorites.map(\.id), [.tmdb(.movie, 2)])
        XCTAssertEqual(stored.value?.tasteProfile.favoriteGenres, [.comedy])
    }

    func testContinuingAsAProfileBringsItsLibraryBackAndKeepsGuestSaves() async {
        let account = account()
        var stored = LibrarySnapshot.empty
        stored.watchlist = [SavedTitle(title: title(1), addedAt: date)]
        stored.tasteProfile.favoriteGenres = [.drama]
        let library = stored
        let state = AccountFeature.State()
        state.$watchlist.withLock { $0 = [SavedTitle(title: title(5), addedAt: date.addingTimeInterval(60))] }

        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.accountClient.restoreLibrary = { _ in .snapshot(library) }
            $0.accountClient.avatar = { _ in nil }
            $0.catalogClient = .unconfigured
        }
        store.exhaustivity = .off

        await store.send(.continueAsTapped(account))
        await store.receive(\.signedIn)
        await store.receive(\.avatarLoaded)

        XCTAssertEqual(store.state.account, account)
        XCTAssertEqual(Set(store.state.watchlist.map(\.id)), [.tmdb(.movie, 1), .tmdb(.movie, 5)], "Saves made while signed out are kept")
        XCTAssertEqual(store.state.tasteProfile.favoriteGenres, [.drama])
        XCTAssertNil(store.state.onboarding, "A finished profile goes straight in")
    }

    func testLaunchSignsOutAProfileThatNoLongerExists() async {
        let state = AccountFeature.State()
        state.$account.withLock { $0 = self.account() }
        state.$watchlist.withLock { $0 = [SavedTitle(title: title(1), addedAt: date)] }
        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.accountClient.provider = { .local }
            $0.accountClient.savedProfiles = { [] }
        }
        store.exhaustivity = .off

        await store.send(.appLaunched)
        await store.receive(\.launchChecked)
        XCTAssertNil(store.state.account)
        XCTAssertTrue(store.state.watchlist.isEmpty)
    }

    func testAProfileListThatCannotBeReadKeepsTheLibrary() async {
        let state = AccountFeature.State()
        state.$account.withLock { $0 = self.account() }
        state.$watchlist.withLock { $0 = [SavedTitle(title: title(1), addedAt: date)] }
        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.accountClient.provider = { .local }
            $0.accountClient.savedProfiles = { throw AccountError.storage("Unreadable") }
            $0.accountClient.avatar = { _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.appLaunched)
        await store.receive(\.launchChecked)
        XCTAssertEqual(store.state.account, account())
        XCTAssertEqual(store.state.watchlist.count, 1, "Not being able to read isn't the profile being gone")
    }

    func testADamagedProfileListIsSetAsideNotOverwritten() async throws {
        let root = temporaryFolder()
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let client = AccountClient.local(LocalProfileStore(root: root))
        let empty = try await client.savedProfiles()
        XCTAssertEqual(empty, [], "No list yet isn't a damaged one")
        let profile = try await client.createProfile(UserProfile(displayName: "Test Viewer", username: "testviewer"))
        try Data("{\"profiles\": [".utf8).write(to: root.appending(component: "index.json"))
        do {
            _ = try await client.savedProfiles()
            XCTFail("There are profiles, but they can't be read")
        } catch {}

        // Saving the profile on screen starts a list that works again.
        _ = try await client.save(profile)
        let saved = try await client.savedProfiles()
        XCTAssertEqual(saved, [profile])
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))
        XCTAssertTrue(files.contains { $0.hasPrefix("index-damaged") }, "The damaged one is kept")
    }

    func testUnfinishedSetupResumesAfterTheProfileStep() async {
        let account = account(onboarded: false)
        let state = AccountFeature.State()
        state.$account.withLock { $0 = account }
        let store = TestStore(initialState: state) {
            AccountFeature()
        } withDependencies: {
            $0.accountClient.provider = { .local }
            $0.accountClient.savedProfiles = { [account] }
            $0.accountClient.avatar = { _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.appLaunched)
        await store.receive(\.launchChecked)
        XCTAssertEqual(store.state.onboarding?.steps.first, .genres, "Name and username are already chosen")
    }

    // MARK: Onboarding

    /// TMDB's popular series are mostly daily news, talk shows and soaps: nobody's favorites.
    func testSeriesToPickFromAreTheOnesPeopleAreWatching() async {
        let asked = LockedBox<[CatalogQuery]>([])
        for step in [OnboardingFeature.Step.movies, .shows] {
            let store = TestStore(initialState: OnboardingFeature.State(mode: .edit(account()), steps: [step])) {
                OnboardingFeature()
            } withDependencies: {
                $0.catalogClient.list = { query, _ in asked.value.append(query); return .empty }
            }
            store.exhaustivity = .off
            await store.send(.stepAppeared)
            await store.finish()
        }
        XCTAssertEqual(asked.value, [.popular(.movie), .trending(.series)])
    }

    func testTheWatchlistSummaryNamesOnlyWhatIsSaved() {
        XCTAssertEqual(WatchlistSummary.text(movies: 3, series: 1), "4 saved · 3 movies, 1 TV show")
        XCTAssertEqual(WatchlistSummary.text(movies: 1, series: 0), "1 saved · 1 movie")
        XCTAssertEqual(WatchlistSummary.text(movies: 0, series: 2), "2 saved · 2 TV shows")
    }

    func testOnboardingCreatesTheProfileThenSavesTheChosenTaste() async {
        let savedTaste = LockedBox<TasteProfile?>(nil)
        let created = account(onboarded: false)
        let store = TestStore(initialState: OnboardingFeature.State(mode: .newLocalProfile)) {
            OnboardingFeature()
        } withDependencies: {
            $0.accountClient.createProfile = { profile in
                var account = created
                account.profile = profile
                return account
            }
            $0.accountClient.save = { $0 }
            $0.accountClient.saveTaste = { _, taste in savedTaste.value = taste }
            $0.catalogClient.list = { _, _ in .empty }
            $0.date.now = date
        }
        store.exhaustivity = .off

        await store.send(.continueTapped)
        XCTAssertEqual(store.state.displayNameError, "Enter your name.")
        XCTAssertEqual(store.state.usernameError, "Choose a username.")

        await store.send(.binding(.set(\.displayName, "Test Viewer")))
        await store.send(.binding(.set(\.username, "@TestViewer")))
        await store.send(.continueTapped)
        await store.receive(\.profileSaved)
        await store.receive(\.delegate.profileCreated)
        XCTAssertEqual(store.state.account?.profile.username, "testviewer")
        XCTAssertEqual(store.state.step, .genres)

        await store.send(.genreToggled(.comedy))
        await store.send(.genreToggled(.animation))
        await store.send(.continueTapped)
        for _ in 0..<4 { await store.send(.skipTapped) } // movies, shows, actors, directors
        XCTAssertEqual(store.state.step, .preferences)
        await store.send(.binding(.set(\.discovery, .adventurous)))
        await store.send(.languageToggled("Korean"))
        await store.send(.continueTapped)
        await store.receive(\.finished)
        await store.receive(\.delegate.finished)

        XCTAssertEqual(store.state.tasteProfile.favoriteGenres, [.comedy, .animation])
        XCTAssertEqual(store.state.tasteProfile.discovery, .adventurous)
        XCTAssertEqual(store.state.tasteProfile.languages, ["Korean"])
        XCTAssertEqual(store.state.account?.onboardingCompleted, true)
        XCTAssertEqual(savedTaste.value?.favoriteGenres, [.comedy, .animation])
    }

    func testATakenUsernameShowsUnderTheField() async {
        let store = TestStore(initialState: OnboardingFeature.State(mode: .newLocalProfile)) {
            OnboardingFeature()
        } withDependencies: {
            $0.accountClient.createProfile = { _ in throw AccountError.usernameTaken }
        }
        store.exhaustivity = .off

        await store.send(.binding(.set(\.displayName, "Test Viewer")))
        await store.send(.binding(.set(\.username, "taken")))
        await store.send(.continueTapped)
        await store.receive(\.saveFailed)
        XCTAssertEqual(store.state.usernameError, "That username is taken. Try another.")
        XCTAssertEqual(store.state.step, .profile)
        XCTAssertNil(store.state.account)
    }

    func testManagingFavoriteMoviesLeavesFavoriteShowsAlone() async {
        let kept = title(1, .movie, "Kept")
        let dropped = title(2, .movie, "Dropped")
        let added = title(3, .movie, "Added")
        let show = title(4, .series, "Show")
        let recorded = LockedBox<[LibraryChange]>([])
        var state = OnboardingFeature.State(mode: .edit(account()), steps: [.movies])
        state.$favorites.withLock {
            $0 = [SavedTitle(title: kept, addedAt: date), SavedTitle(title: dropped, addedAt: date), SavedTitle(title: show, addedAt: date)]
        }
        state = OnboardingFeature.State(mode: .edit(account()), steps: [.movies])
        XCTAssertEqual(state.movies.map(\.id), [kept.id, dropped.id], "The editor starts from the current favorites")

        let store = TestStore(initialState: state) {
            OnboardingFeature()
        } withDependencies: {
            $0.accountClient.save = { $0 }
            $0.accountClient.saveTaste = { _, _ in }
            $0.librarySync.record = { change in recorded.value.append(change) }
            $0.date.now = date
        }
        store.exhaustivity = .off

        await store.send(.titleToggled(dropped))
        await store.send(.titleToggled(added))
        await store.send(.continueTapped)
        await store.receive(\.finished)

        XCTAssertEqual(Set(store.state.favorites.map(\.id)), [kept.id, added.id, show.id])
        XCTAssertEqual(recorded.value.count, 2)
        XCTAssertTrue(recorded.value.contains(.favorite(dropped.id, added: false, at: date)))
        XCTAssertTrue(recorded.value.contains(.favorite(added.id, added: true, at: date)))
    }

    func testEditingPeopleKeepsTheirCatalogIDsForRecommendations() async {
        let director = PersonSummary(id: .tmdb(7), name: "Fixture Director", department: "Directing")
        let store = TestStore(initialState: OnboardingFeature.State(mode: .edit(account()), steps: [.directors])) {
            OnboardingFeature()
        } withDependencies: {
            $0.accountClient.save = { $0 }
            $0.accountClient.saveTaste = { _, _ in }
            $0.date.now = date
        }
        store.exhaustivity = .off

        await store.send(.personToggled(director))
        await store.send(.continueTapped)
        await store.receive(\.finished)

        XCTAssertEqual(store.state.tasteProfile.favoriteDirectors, ["Fixture Director"])
        XCTAssertEqual(store.state.tasteProfile.favoritePerson(named: "Fixture Director")?.id, .tmdb(7))
    }

    // MARK: Discover

    func testDiscoveryPreferenceMovesHiddenGemsAndInternationalRows() {
        typealias Plan = DiscoverFeedBuilder.Plan
        let plans = [
            Plan(source: .topTen, query: .trendingToday(nil)),
            Plan(source: .popular, query: .popular(.movie)),
            Plan(source: .hiddenGems, query: .hiddenGems([])),
            Plan(source: .genre(.action), query: .genres([.action], .movie)),
            Plan(source: .international(language: "Korean"), query: .language(code: "ko", kind: .movie)),
        ]
        func sources(_ discovery: DiscoveryPreference) -> [String] {
            DiscoverFeedBuilder.ordered(plans, for: discovery).map { String(describing: $0.source) }
        }
        let original = plans.map { String(describing: $0.source) }
        XCTAssertEqual(sources(.balanced), original)
        XCTAssertEqual(sources(.familiar), [original[0], original[1], original[3], original[2], original[4]])
        XCTAssertEqual(sources(.adventurous), [original[0], original[2], original[4], original[1], original[3]])
    }

    // MARK: Email sign-in

    func testCreatingAnAccountWaitsForEmailConfirmation() async {
        let store = TestStore(initialState: AuthFeature.State(mode: .createAccount)) {
            AuthFeature()
        } withDependencies: {
            $0.authClient.signUp = { email, _ in .confirmationSent(email: email) }
        }
        store.exhaustivity = .off

        await store.send(.binding(.set(\.email, "viewer@example")))
        await store.send(.binding(.set(\.password, "short")))
        await store.send(.submitTapped)
        XCTAssertEqual(store.state.emailError, "Enter a valid email address.")
        XCTAssertEqual(store.state.passwordError, "Use at least 8 characters.")

        await store.send(.binding(.set(\.email, "viewer@example.com")))
        await store.send(.binding(.set(\.password, "fixture-only-1")))
        await store.send(.submitTapped)
        await store.receive(\.signUpFinished)
        XCTAssertEqual(store.state.mode, .checkEmail("viewer@example.com"))
        XCTAssertEqual(store.state.password, "", "The password isn't kept around")

        await store.send(.confirmedTapped)
        await store.receive(\.modeSelected)
        XCTAssertEqual(store.state.mode, .signIn)
        XCTAssertEqual(store.state.email, "viewer@example.com")
    }

    func testSigningInHandsTheSessionToTheApp() async {
        let session = AuthSession(userID: "user-1", email: "viewer@example.com")
        let store = TestStore(initialState: AuthFeature.State(mode: .signIn)) {
            AuthFeature()
        } withDependencies: {
            $0.authClient.signIn = { _, _ in session }
        }
        store.exhaustivity = .off

        await store.send(.binding(.set(\.email, "viewer@example.com")))
        await store.send(.binding(.set(\.password, "fixture-only-1")))
        await store.send(.submitTapped)
        await store.receive(\.signedIn)
        await store.receive(\.delegate.signedIn)
    }

    func testForgotPasswordSendsAResetLink() async {
        let sentTo = LockedBox<String?>(nil)
        let store = TestStore(initialState: AuthFeature.State(mode: .forgotPassword, email: "viewer@example.com")) {
            AuthFeature()
        } withDependencies: {
            $0.authClient.sendPasswordReset = { email in sentTo.value = email }
        }
        store.exhaustivity = .off

        await store.send(.submitTapped)
        await store.receive(\.resetLinkSent)
        XCTAssertEqual(store.state.mode, .resetSent("viewer@example.com"))
        XCTAssertEqual(sentTo.value, "viewer@example.com")
    }

    func testSignInErrorsArePhrasedForPeople() {
        func failure(_ code: ErrorCode, status: Int = 400) -> String {
            let response = HTTPURLResponse(url: URL(string: "https://example.supabase.co")!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return AuthFailure(AuthError.api(message: "raw", errorCode: code, underlyingData: Data(), underlyingResponse: response)).message
        }
        XCTAssertEqual(failure(.invalidCredentials), "That email and password don't match. Check them and try again.")
        XCTAssertEqual(failure(.emailNotConfirmed), "Confirm your email first. Open the link we sent you, then sign in.")
        XCTAssertEqual(failure(.userAlreadyExists, status: 422), "An account with this email already exists. Sign in instead.")
        XCTAssertEqual(failure(.overEmailSendRateLimit, status: 429), "Too many emails were sent. Wait a few minutes, then try again.")
        XCTAssertEqual(AuthFailure(URLError(.notConnectedToInternet)).message, "You appear to be offline. Check your connection and try again.")
    }

    // MARK: Email accounts' libraries

    func testAnEmailAccountsLibraryIsRebuiltFromIDs() async {
        var catalog = CatalogClient.unconfigured
        catalog.details = { id in
            TitleDetails(
                title: Title(id: id, name: "Title \(id.value)", artwork: .generated(seed: id.value)),
                tagline: nil, status: nil, certification: nil, cast: [], crew: [], creators: [], trailers: [], seasons: [],
                numberOfEpisodes: nil, lastAirDate: nil, nextEpisode: nil, similar: [], recommendations: [], countries: [], spokenLanguages: []
            )
        }
        catalog.person = { id in
            PersonDetails(summary: PersonSummary(id: id, name: "Person \(id.value)"), biography: "", birthday: nil, deathday: nil, placeOfBirth: nil, credits: [])
        }
        var remote = RemoteLibrary()
        remote.watchlist = [.init(id: .tmdb(.movie, 1), date: date)]
        remote.favorites = [.init(id: .tmdb(.series, 2), date: date)]
        remote.favoritePeople = [.init(id: .tmdb(3), role: .director)]
        remote.genres = [.comedy]
        remote.languages = ["Korean"]
        remote.discovery = .adventurous

        let library = await LibraryRestorer.resolve(remote, catalog: catalog)
        XCTAssertEqual(library.watchlist.map(\.id), [.tmdb(.movie, 1)])
        XCTAssertEqual(library.watchlist.first?.addedAt, date)
        XCTAssertEqual(library.favorites.map(\.id), [.tmdb(.series, 2)])
        XCTAssertEqual(library.tasteProfile.favoriteDirectors, ["Person 3"])
        XCTAssertEqual(library.tasteProfile.favoriteGenres, [.comedy])
        XCTAssertEqual(library.tasteProfile.languages, ["Korean"])
        XCTAssertEqual(library.tasteProfile.discovery, .adventurous)
    }

    func testAvatarPathsCarryTheirVersion() {
        XCTAssertEqual(AccountClient.avatarVersion(fromPath: "user-1/avatar-1800000000000.jpg"), 1_800_000_000_000)
        XCTAssertNil(AccountClient.avatarVersion(fromPath: "user-1/other.png"))
    }
}
