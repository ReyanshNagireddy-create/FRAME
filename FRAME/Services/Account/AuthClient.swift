import ComposableArchitecture
import Foundation
import Supabase

/// A signed-in Supabase user.
struct AuthSession: Equatable, Sendable {
    var userID: String
    var email: String
}

enum SignUpOutcome: Equatable, Sendable {
    /// The project doesn't require email confirmation: the viewer is signed in.
    case signedIn(AuthSession)
    /// A confirmation link was emailed; the viewer signs in after following it.
    case confirmationSent(email: String)
}

/// What an email link opened in the app means.
enum AuthLink: Equatable, Sendable {
    /// A confirmation link: the email is verified and the viewer is signed in.
    case signedIn(AuthSession)
    /// A password-reset link: the viewer is signed in only to choose a new password.
    case passwordRecovery(AuthSession)
}

/// A sign-in failure, phrased for the viewer.
struct AuthFailure: Error, Equatable, Sendable {
    let message: String
}

/// Email and password accounts in FRAME's Supabase backend (the production sign-in).
///
/// The SDK keeps the session in the Keychain and refreshes it, so viewers stay signed in across
/// launches. Links in confirmation and reset emails open the app at `frame://auth/…`; those URLs
/// must be listed under Authentication → URL Configuration → Redirect URLs in Supabase.
@DependencyClient
struct AuthClient: Sendable {
    var currentSession: @Sendable () async -> AuthSession? = { nil }
    var signUp: @Sendable (_ email: String, _ password: String) async throws -> SignUpOutcome
    var signIn: @Sendable (_ email: String, _ password: String) async throws -> AuthSession
    var signOut: @Sendable () async -> Void
    var sendPasswordReset: @Sendable (_ email: String) async throws -> Void
    var resendConfirmation: @Sendable (_ email: String) async throws -> Void
    var updatePassword: @Sendable (_ password: String) async throws -> Void
    /// Handles a `frame://auth/…` link from an email; `nil` for other URLs.
    var handle: @Sendable (_ url: URL) async throws -> AuthLink?
}

extension AuthClient {
    static let confirmRedirect = URL(string: "frame://auth/confirm")!
    static let resetRedirect = URL(string: "frame://auth/reset")!
}

extension AuthClient: DependencyKey {
    static var liveValue: AuthClient {
        guard AccountProvider.current == .supabase, let client = FRAMESupabase.client else { return .unavailable }
        return .supabase(client)
    }

    static let testValue = AuthClient()

    /// Builds that use local profiles have no email sign-in.
    static let unavailable = AuthClient(
        currentSession: { nil },
        signUp: { _, _ in throw AuthFailure(message: "Email sign-in isn't turned on in this build.") },
        signIn: { _, _ in throw AuthFailure(message: "Email sign-in isn't turned on in this build.") },
        signOut: {},
        sendPasswordReset: { _ in throw AuthFailure(message: "Email sign-in isn't turned on in this build.") },
        resendConfirmation: { _ in throw AuthFailure(message: "Email sign-in isn't turned on in this build.") },
        updatePassword: { _ in throw AuthFailure(message: "Email sign-in isn't turned on in this build.") },
        handle: { _ in nil }
    )

    static func supabase(_ client: SupabaseClient) -> AuthClient {
        AuthClient(
            currentSession: {
                // The stored session (refreshed by the SDK when it's near expiry), so a viewer who
                // is offline stays signed in.
                guard let session = client.auth.currentSession else { return nil }
                return AuthSession(session.user)
            },
            signUp: { email, password in
                do {
                    let response = try await client.auth.signUp(
                        email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                        password: password,
                        redirectTo: confirmRedirect
                    )
                    switch response {
                    case let .session(session):
                        return .signedIn(AuthSession(session.user))
                    case let .user(user):
                        // Supabase answers a sign-up for an existing address with a user that has no
                        // identities (so addresses can't be probed); say so plainly.
                        if user.identities?.isEmpty == true {
                            throw AuthFailure(message: "An account with this email already exists. Sign in instead.")
                        }
                        return .confirmationSent(email: user.email ?? email)
                    }
                } catch {
                    throw AuthFailure(error)
                }
            },
            signIn: { email, password in
                do {
                    let session = try await client.auth.signIn(
                        email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                        password: password
                    )
                    return AuthSession(session.user)
                } catch {
                    throw AuthFailure(error)
                }
            },
            signOut: {
                // Ends the session on this device even when offline.
                try? await client.auth.signOut(scope: .local)
            },
            sendPasswordReset: { email in
                do {
                    try await client.auth.resetPasswordForEmail(
                        email.trimmingCharacters(in: .whitespacesAndNewlines),
                        redirectTo: resetRedirect
                    )
                } catch {
                    throw AuthFailure(error)
                }
            },
            resendConfirmation: { email in
                do {
                    try await client.auth.resend(email: email, type: .signup, emailRedirectTo: confirmRedirect)
                } catch {
                    throw AuthFailure(error)
                }
            },
            updatePassword: { password in
                do {
                    _ = try await client.auth.update(user: UserAttributes(password: password))
                } catch {
                    throw AuthFailure(error)
                }
            },
            handle: { url in
                guard url.scheme == "frame", url.host() == "auth" else { return nil }
                do {
                    let session = try await client.auth.session(from: url)
                    let signedIn = AuthSession(session.user)
                    return url.path() == "/reset" ? .passwordRecovery(signedIn) : .signedIn(signedIn)
                } catch {
                    throw AuthFailure(message: "This link has expired or was already used. Request a new one.")
                }
            }
        )
    }
}

extension AuthSession {
    init(_ user: User) {
        self.init(userID: user.id.uuidString.lowercased(), email: user.email ?? "")
    }
}

extension AuthFailure {
    /// Phrases an SDK error for the viewer.
    init(_ error: Error) {
        if let failure = error as? AuthFailure {
            self = failure
            return
        }
        guard case let AuthError.api(message, errorCode, _, response) = error else {
            if let urlError = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut].contains(urlError.code) {
                self.init(message: "You appear to be offline. Check your connection and try again.")
            } else {
                self.init(message: "Something went wrong. Try again in a moment.")
            }
            return
        }
        switch errorCode {
        case .invalidCredentials:
            self.init(message: "That email and password don't match. Check them and try again.")
        case .emailNotConfirmed:
            self.init(message: "Confirm your email first. Open the link we sent you, then sign in.")
        case .userAlreadyExists, .emailExists:
            self.init(message: "An account with this email already exists. Sign in instead.")
        case .weakPassword:
            self.init(message: message.isEmpty ? "Choose a stronger password." : message)
        case .samePassword:
            self.init(message: "Choose a password you haven't used before.")
        case .overEmailSendRateLimit:
            self.init(message: "Too many emails were sent. Wait a few minutes, then try again.")
        case .overRequestRateLimit:
            self.init(message: "Too many attempts. Wait a minute, then try again.")
        case .signupDisabled:
            self.init(message: "New accounts are turned off for FRAME right now.")
        default:
            self.init(message: response.statusCode >= 500
                ? "FRAME's sign-in service isn't responding. Try again in a moment."
                : (message.isEmpty ? "Something went wrong. Try again." : message))
        }
    }
}
