import ComposableArchitecture
import Foundation

/// Account settings: what kind of account this is, changing the password (email accounts),
/// signing out, and deleting the account with everything saved for it.
@Reducer
struct AccountSettingsFeature {
    @ObservableState
    struct State: Equatable {
        var account: Account
        var newPassword = ""
        var passwordError: String?
        var isWorking = false
        var notice: String?
        var errorMessage: String?
        @Presents var alert: AlertState<Action.Alert>?
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case changePasswordTapped
        case passwordChanged
        case signOutTapped
        case deleteTapped
        case deleted
        case failed(String)
        case closeTapped
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)

        enum Alert: Equatable {
            case confirmDelete
        }

        @CasePathable
        enum Delegate: Equatable {
            case signOut
            case deleted
            case close
        }
    }

    @Dependency(\.accountClient) var accountClient
    @Dependency(\.authClient) var authClient

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.newPassword):
                state.passwordError = nil
                return .none

            case .binding:
                return .none

            case .changePasswordTapped:
                guard state.account.provider == .supabase, !state.isWorking else { return .none }
                state.notice = nil
                state.errorMessage = nil
                state.passwordError = AccountValidation.passwordError(state.newPassword)
                guard state.passwordError == nil else { return .none }
                state.isWorking = true
                let password = state.newPassword
                return .run { [authClient] send in
                    do {
                        try await authClient.updatePassword(password)
                        await send(.passwordChanged)
                    } catch {
                        await send(.failed(AuthFailure(error).message))
                    }
                }

            case .passwordChanged:
                state.isWorking = false
                state.newPassword = ""
                state.notice = "Your password was changed."
                return .none

            case .signOutTapped:
                return .send(.delegate(.signOut))

            case .deleteTapped:
                let isLocal = state.account.provider == .local
                let name = state.account.profile.displayName
                state.alert = AlertState {
                    TextState(isLocal ? "Delete this profile?" : "Delete your account?")
                } actions: {
                    ButtonState(role: .destructive, action: .confirmDelete) {
                        TextState(isLocal ? "Delete Profile" : "Delete Account")
                    }
                    ButtonState(role: .cancel) { TextState("Cancel") }
                } message: {
                    TextState(isLocal
                        ? "This removes \(name)'s profile, picture, preferences, favorites and watchlist from this device. It can't be undone."
                        : "This permanently deletes your FRAME account and everything saved to it. It can't be undone.")
                }
                return .none

            case .alert(.presented(.confirmDelete)):
                state.isWorking = true
                let account = state.account
                return .run { [accountClient, authClient] send in
                    do {
                        try await accountClient.delete(account)
                        if account.provider == .supabase { await authClient.signOut() }
                        await send(.deleted)
                    } catch let error as AccountError {
                        await send(.failed(error.message))
                    } catch {
                        await send(.failed("Couldn't delete right now. Try again."))
                    }
                }

            case .deleted:
                state.isWorking = false
                return .send(.delegate(.deleted))

            case let .failed(message):
                state.isWorking = false
                state.errorMessage = message
                return .none

            case .closeTapped:
                return .send(.delegate(.close))

            case .alert, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }
}
