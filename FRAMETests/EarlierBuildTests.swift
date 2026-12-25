import XCTest
@testable import FRAME

/// Files an earlier build wrote still open. `saved_by_earlier_build.json` holds what a development
/// build from December 19, 2026 saved for a test profile, shortened but otherwise unchanged.
final class EarlierBuildTests: XCTestCase {
    private struct Saved: Decodable {
        struct Profiles: Decodable { let profiles: [Account] }

        let account: Account
        let profiles: Profiles
        let library: LibrarySnapshot
        let ratings: [PersonalRating]
        let viewingHistory: [ViewingEvent]
        let tasteProfile: TasteProfile
        let outbox: [LibraryChange]
        let aftertaste: [AftertasteRecord]
        let blindPremiere: [BlindPremiereResponse]
    }

    func testWhatAnEarlierBuildSavedStillOpens() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "saved_by_earlier_build", withExtension: "json"))
        let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: url))

        XCTAssertEqual(saved.account.profile.username, "testviewer")
        XCTAssertTrue(saved.account.onboardingCompleted)
        XCTAssertEqual(saved.profiles.profiles.map(\.id), [saved.account.id])
        XCTAssertEqual(saved.library.watchlist.count, 2)
        XCTAssertEqual(saved.library.favorites.count, 2)
        XCTAssertTrue((saved.library.watchlist + saved.library.favorites).allSatisfy { $0.title.artwork.poster != nil })
        XCTAssertEqual(saved.ratings.first?.title.name, "Parasite")
        XCTAssertEqual(saved.viewingHistory.first?.title.id, .tmdb(.movie, 19635))
        XCTAssertEqual(saved.tasteProfile.favoriteGenres, [.comedy, .animation, .scienceFiction])
        XCTAssertEqual(saved.tasteProfile.favoritePeople.map(\.person.name), ["Tom Hanks", "Amy Poehler", "Pete Docter", "Lee Unkrich"])
        XCTAssertEqual(saved.tasteProfile.discovery, .adventurous)
        XCTAssertEqual(saved.outbox.count, 3, "Changes waiting to be sent")
        XCTAssertEqual(saved.aftertaste.count, 1)
        XCTAssertEqual(saved.blindPremiere.count, 5)
    }
}
