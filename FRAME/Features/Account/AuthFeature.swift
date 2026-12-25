import ComposableArchitecture
import Foundation

/// Email and password sign-in, for builds with email accounts turned on: create an account, sign in, reset a
/// forgotten password, confirm an email address, and choose a new password from a reset link.
@Reducer
struct AuthFeature {
    enum Mode: Equatable, Sendable {
        case createAccount
        case signIn
        case forgotPassword
        /// A confirmation link went to this address.
        case checkEmail(String)
        /// A reset link went to this address.
        case resetSent(String)
        /// Opened from a reset link: the viewer chooses a new password.
        case newPassword(AuthSession)
    }

    @ObservableState
    struct State: Equatable {
        var mode: Mode
        var email = ""
        var password = ""
        var showsPassword = false
        var emailError: String?
        var passwordError: String?
        var isWorking = false
        var errorMessage: String?
        var notice: String?

        init(mode: Mode, email: String = "") {
            self.mode = mode
            self.email = email
        }

        var title: String {
            switch mode {
            case .createAccount: "Create your account"
            case .signIn: "Welcome back"
            case .forgotPassword: "Reset your password"
            case .checkEmail: "Check your email"
            case .resetSent: "Check your email"
            case .newPassword: "Choose a new password"
            }
        }

        var submitLabel: String {
            switch mode {
            case .createAccount: "Create Account"
            case .signIn: "Sign In"
            case .forgotPassword: "Send Reset Link"
            case .newPassword: "Save Password"
            case .checkEmail, .resetSent: ""
            }
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case modeSelected(Mode)
        case submitTapped
        case forgotPasswordTapped
        case resendTapped
        case confirmedTapped
        case closeTapped
        case signUpFinished(SignUpOutcome)
        case signedIn(AuthSession)
        case resetLinkSent(String)
        case confirmationResent
        case passwordUpdated(AuthSession)
        case failed(String)
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            case signedIn(AuthSession)
            case cancelled
        }
    }

    @Dependency(\.authClient) var authClient

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.email):
                state.emailError = nil
                return .none

            case .binding(\.password):
                state.passwordError = nil
                return .none

            case .binding:
                return .none

            case let .modeSelected(mode):
                state.mode = mode
                state.password = ""
                state.emailError = nil
                state.passwordError = nil
                state.errorMessage = nil
                state.notice = nil
                return .none

            case .forgotPasswordTapped:
                return .send(.modeSelected(.forgotPassword))

            case .confirmedTapped:
                let email: String
                switch state.mode {
                case let .checkEmail(address), let .resetSent(address): email = address
                default: email = state.email
                }
                state.email = email
                return .send(.modeSelected(.signIn))

            case .closeTapped:
                return .send(.delegate(.cancelled))

            case .submitTapped:
                guard !state.isWorking else { return .none }
                state.errorMessage = nil
                state.notice = nil
                return submit(&state)

            case .resendTapped:
                guard case let .checkEmail(email) = state.mode, !state.isWorking else { return .none }
                state.isWorking = true
                return .run { [authClient] send in
                    do {
                        try await authClient.resendConfirmation(email)
                        await send(.confirmationResent)
                    } catch {
                        await send(.failed(AuthFailure(error).message))
                    }
                }

            case let .signUpFinished(outcome):
                state.isWorking = false
                switch outcome {
                case let .signedIn(session):
                    return .send(.delegate(.signedIn(session)))
                case let .confirmationSent(email):
                    state.mode = .checkEmail(email)
                    state.password = ""
                    return .none
                }

            case let .signedIn(session):
                state.isWorking = false
                state.password = ""
                return .send(.delegate(.signedIn(session)))

            case let .resetLinkSent(email):
                state.isWorking = false
                state.mode = .resetSent(email)
                return .none

            case .confirmationResent:
                state.isWorking = false
                state.notice = "We sent the link again. It can take a minute to arrive."
                return .none

            case let .passwordUpdated(session):
                state.isWorking = false
                state.password = ""
                return .send(.delegate(.signedIn(session)))

            case let .failed(message):
                state.isWorking = false
                state.errorMessage = message
                return .none

            case .delegate:
                return .none
            }
        }
    }

    private func submit(_ state: inout State) -> Effect<Action> {
        let email = state.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = state.password
        switch state.mode {
        case .createAccount:
            state.emailError = AccountValidation.emailError(email)
            state.passwordError = AccountValidation.passwordError(password)
            guard state.emailError == nil, state.passwordError == nil else { return .none }
            state.isWorking = true
            return .run { [authClient] send in
                do {
                    await send(.signUpFinished(try await authClient.signUp(email, password)))
                } catch {
                    await send(.failed(AuthFailure(error).message))
                }
            }

        case .signIn:
            state.emailError = AccountValidation.emailError(email)
            state.passwordError = password.isEmpty ? "Enter your password." : nil
            guard state.emailError == nil, state.passwordError == nil else { return .none }
            state.isWorking = true
            return .run { [authClient] send in
                do {
                    await send(.signedIn(try await authClient.signIn(email, password)))
                } catch {
                    await send(.failed(AuthFailure(error).message))
                }
            }

        case .forgotPassword:
            state.emailError = AccountValidation.emailError(email)
            guard state.emailError == nil else { return .none }
            state.isWorking = true
            return .run { [authClient] send in
                do {
                    try await authClient.sendPasswordReset(email)
                    await send(.resetLinkSent(email))
                } catch {
                    await send(.failed(AuthFailure(error).message))
                }
            }

        case let .newPassword(session):
            state.passwordError = AccountValidation.passwordError(password)
            guard state.passwordError == nil else { return .none }
            state.isWorking = true
            return .run { [authClient] send in
                do {
                    try await authClient.updatePassword(password)
                    await send(.passwordUpdated(session))
                } catch {
                    await send(.failed(AuthFailure(error).message))
                }
            }

        case .checkEmail, .resetSent:
            return .none
        }
    }
}

extension DependencyValues {
    var authClient: AuthClient {
        get { self[AuthClient.self] }
        set { self[AuthClient.self] = newValue }
    }
}
