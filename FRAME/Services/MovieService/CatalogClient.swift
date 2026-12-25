import ComposableArchitecture
import Foundation

/// Read access to the film and series catalog.
///
/// This is the only catalog API features see. It speaks FRAME's own models; the live value is the
/// TMDB adapter (`TMDBCatalog`) behind FRAME's backend proxy. Moving to another provider means
/// writing a new adapter that returns these same types — reducers and views don't change.
@DependencyClient
struct CatalogClient: Sendable {
    /// Titles and people matching a query, one page at a time.
    var search: @Sendable (_ query: SearchQuery, _ page: Int) async throws -> Page<SearchHit>
    /// A browsable list: trending, genre, recommendations for a title, a director's films…
    var list: @Sendable (_ query: CatalogQuery, _ page: Int) async throws -> Page<Title>
    /// Full details for a title, including credits, trailers and related titles.
    var details: @Sendable (_ id: MediaID) async throws -> TitleDetails
    /// One season of a series, with its episodes.
    var season: @Sendable (_ series: MediaID, _ number: Int) async throws -> SeasonDetails
    /// A person with their filmography.
    var person: @Sendable (_ id: PersonID) async throws -> PersonDetails
    /// The catalog's best match for a title named in a taste profile.
    var findTitle: @Sendable (_ reference: TitleReference) async throws -> Title?
    /// The catalog's best match for a person's name.
    var findPerson: @Sendable (_ name: String) async throws -> PersonSummary?
}

extension CatalogClient: DependencyKey {
    static let liveValue: CatalogClient = {
        guard let transport = CatalogTransport.live else { return .unconfigured }
        return TMDBCatalog.client(transport: transport, region: CatalogRegion.current)
    }()

    #if DEBUG
    /// Previews run on built-in fixture titles, offline.
    static let previewValue = CatalogClient.sample
    #endif

    /// Every call reports that no catalog is configured.
    static let unconfigured = CatalogClient(
        search: { _, _ in throw BackendError.notConfigured },
        list: { _, _ in throw BackendError.notConfigured },
        details: { _ in throw BackendError.notConfigured },
        season: { _, _ in throw BackendError.notConfigured },
        person: { _ in throw BackendError.notConfigured },
        findTitle: { _ in throw BackendError.notConfigured },
        findPerson: { _ in throw BackendError.notConfigured }
    )
}

extension DependencyValues {
    var catalogClient: CatalogClient {
        get { self[CatalogClient.self] }
        set { self[CatalogClient.self] = newValue }
    }
}

/// The viewer's country, for regional lists (in theaters, coming soon) and certifications.
enum CatalogRegion {
    static var current: String {
        let code = Locale.current.region?.identifier ?? "US"
        return code.count == 2 && code.allSatisfy(\.isLetter) ? code.uppercased() : "US"
    }
}
