import Foundation
import Supabase

/// FRAME's one Supabase client (the official Supabase Swift SDK), built from the app's public
/// backend settings in Info.plist.
///
/// The client carries only the publishable key. Private credentials (the TMDB token,
/// `sb_secret_` keys) live in Edge Function secrets and never reach the app. The SDK keeps
/// the viewer's session in the Keychain and refreshes it; row level security limits every table to
/// the signed-in viewer's own rows.
enum FRAMESupabase {
    /// The shared client, or `nil` in builds with no backend configured.
    static let client: SupabaseClient? = BackendConfig.main.map { makeClient(config: $0) }

    /// Keychain service for the viewer's session.
    static let keychainService = "app.frame.supabase"

    static func makeClient(
        config: BackendConfig,
        session: URLSession = .frameCatalog,
        storage: any AuthLocalStorage = KeychainLocalStorage(service: keychainService)
    ) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: config.baseURL,
            supabaseKey: config.publishableKey,
            options: SupabaseClientOptions(
                auth: .init(storage: storage, autoRefreshToken: true, emitLocalSessionAsInitialSession: true),
                global: .init(session: session)
            )
        )
    }
}

/// The signed-in viewer's backend identity, for syncing their library.
///
/// Only a signed-in account syncs: with no session, sync reports `signedOut` and changes stay on
/// the device. (FRAME no longer creates anonymous accounts.)
struct BackendAuth: Sendable {
    /// The signed-in viewer's id.
    var userID: @Sendable () async throws -> String
    /// Refreshes the session after the backend rejected it. Never signs the viewer out.
    var reset: @Sendable () async -> Void

    static func supabase(_ client: SupabaseClient) -> BackendAuth {
        BackendAuth(
            userID: {
                guard client.auth.currentSession != nil else { throw BackendError.signedOut }
                do {
                    // A valid session, refreshed by the SDK when it's near expiry.
                    return try await client.auth.session.user.id.uuidString.lowercased()
                } catch AuthError.sessionMissing {
                    throw BackendError.signedOut
                } catch {
                    throw BackendError.fromSupabase(error)
                }
            },
            reset: {
                _ = try? await client.auth.refreshSession()
            }
        )
    }
}

extension BackendError {
    /// Maps an error from the Supabase SDK (auth, database or functions) to FRAME's errors.
    static func fromSupabase(_ error: Error) -> BackendError {
        switch error {
        case let error as BackendError:
            return error
        case let AuthError.api(_, errorCode, data, response):
            // The code is also checked in the raw body, which older API versions shape differently.
            if errorCode == .anonymousProviderDisabled
                || String(decoding: data, as: UTF8.self).contains("anonymous_provider_disabled") {
                return .anonymousSignInDisabled
            }
            switch response.statusCode {
            case 401, 403: return .unauthorized
            case 429: return .rateLimited
            default: return .server(status: response.statusCode)
            }
        case AuthError.sessionMissing, AuthError.refreshDiscarded:
            return .unauthorized
        case let error as PostgrestError:
            // Expired or rejected tokens, and row-level-security refusals, mean the session is
            // no longer valid for these rows.
            if let code = error.code, code.hasPrefix("PGRST30") || code == "42501" { return .unauthorized }
            return .server(status: -1)
        case let error as HTTPError:
            switch error.response.statusCode {
            case 401, 403: return .unauthorized
            case 429: return .rateLimited
            default: return .server(status: error.response.statusCode)
            }
        case let FunctionsError.httpError(code, data):
            return CatalogTransport.classify(status: code, body: data)
        case FunctionsError.relayError:
            return .server(status: 502)
        default:
            return BackendError.from(error)
        }
    }
}

extension CatalogTransport {
    /// The app's catalog transport through the shared Supabase client; `nil` without a backend.
    static let live: CatalogTransport? = FRAMESupabase.client.map { client in
        let cache = ResponseCache(directory: URL.cachesDirectory.appending(component: "Catalog"))
        Task.detached(priority: .background) { await cache.prune() }
        return CatalogTransport.supabase(client, cache: cache)
    }
}
