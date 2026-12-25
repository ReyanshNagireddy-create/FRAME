import ComposableArchitecture
import Foundation

/// Produces the Discover feed for a taste profile.
@DependencyClient
struct RecommendationClient: Sendable {
    /// - Parameters:
    ///   - profile: The viewer's taste profile.
    ///   - favorites: Titles the viewer has marked as favorites in FRAME.
    ///   - filter: All titles, films only or series only.
    var discoverFeed: @Sendable (_ profile: TasteProfile, _ favorites: [Title], _ filter: DiscoverFilter) async throws -> DiscoverFeed
    /// The next page of a Discover row and the page after it, if any.
    var moreForSection: @Sendable (_ section: DiscoverSection, _ profile: TasteProfile) async throws -> MorePage
}

/// One more page of a Discover row.
struct MorePage: Equatable, Sendable {
    var items: [Recommendation]
    var nextPage: Int?
}

extension RecommendationClient: DependencyKey {
    static let liveValue = RecommendationClient(
        discoverFeed: { profile, favorites, filter in
            @Dependency(\.catalogClient) var catalog
            @Dependency(\.date.now) var now
            return try await DiscoverFeedBuilder(catalog: catalog, now: now).build(profile: profile, favorites: favorites, filter: filter)
        },
        moreForSection: { section, profile in
            @Dependency(\.catalogClient) var catalog
            @Dependency(\.date.now) var now
            let more = try await DiscoverFeedBuilder(catalog: catalog, now: now).more(for: section, profile: profile)
            return MorePage(items: more.items, nextPage: more.nextPage)
        }
    )

    #if DEBUG
    /// A fixture feed, for previews and tests.
    static let previewValue = RecommendationClient(
        discoverFeed: { _, _, _ in PlaceholderFeed.discover },
        moreForSection: { _, _ in MorePage(items: [], nextPage: nil) }
    )
    #endif
}

extension DependencyValues {
    var recommendationClient: RecommendationClient {
        get { self[RecommendationClient.self] }
        set { self[RecommendationClient.self] = newValue }
    }
}
