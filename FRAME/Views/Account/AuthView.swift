import ComposableArchitecture
import SwiftUI

/// Email and password sign-in (production accounts): create an account, sign in, forgot password,
/// check your email, and choose a new password.
struct AuthView: View {
    @Bindable var store: StoreOf<AuthFeature>

    var body: some View {
        ZStack {
            CinematicBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                    HStack {
                        FrameWordmark()
                        Spacer()
                        Button { store.send(.closeTapped) } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 36, height: 36)
                                .glassSurface(in: Circle(), tintOpacity: 0.35)
                                .tapMargin(6)
                        }
                        .buttonStyle(.pressable)
                        .foregroundStyle(FrameColor.textPrimary)
                        .accessibilityLabel("Close")
                    }
                    Text(store.title)
                        .frameFont(.title1)
                        .foregroundStyle(FrameColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    content
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.vertical, FrameSpacing.lg)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .revealsFocusedField()
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var content: some View {
        switch store.mode {
        case .createAccount, .signIn:
            credentialsForm
        case .forgotPassword:
            forgotForm
        case let .checkEmail(email):
            emailSent(
                to: email,
                message: "We sent a confirmation link to \(email). Open it on this iPhone to finish creating your account.",
                showsResend: true
            )
        case let .resetSent(email):
            emailSent(
                to: email,
                message: "If an account exists for \(email), we sent a link to reset its password. Open it on this iPhone.",
                showsResend: false
            )
        case .newPassword:
            newPasswordForm
        }
    }

    private var credentialsForm: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            FilterPills(
                options: [ModeOption.createAccount, .signIn],
                selection: Binding(
                    get: { store.mode == .signIn ? .signIn : .createAccount },
                    set: { store.send(.modeSelected($0 == .signIn ? .signIn : .createAccount)) }
                ),
                label: \.label
            )
            AccountTextField(
                label: "Email",
                text: $store.email,
                prompt: "you@example.com",
                error: store.emailError,
                contentType: .emailAddress,
                keyboard: .emailAddress
            )
            passwordField(contentType: store.mode == .signIn ? .password : .newPassword)
            if store.mode == .createAccount {
                Text("At least \(AccountValidation.minimumPasswordLength) characters, with a letter and a number.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
            }
            messages
            submitButton
            if store.mode == .signIn {
                Button("Forgot password?") { store.send(.forgotPasswordTapped) }
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var forgotForm: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            Text("Enter your account's email and we'll send you a link to choose a new password.")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
            AccountTextField(
                label: "Email",
                text: $store.email,
                prompt: "you@example.com",
                error: store.emailError,
                contentType: .emailAddress,
                keyboard: .emailAddress
            )
            messages
            submitButton
            Button("Back to Sign In") { store.send(.modeSelected(.signIn)) }
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var newPasswordForm: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            Text("Choose a new password for \(store.email).")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
            passwordField(contentType: .newPassword)
            messages
            submitButton
        }
    }

    private func emailSent(to email: String, message: String, showsResend: Bool) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            Image(systemName: "envelope.badge")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
            Text(message)
                .frameFont(.body)
                .foregroundStyle(FrameColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            messages
            Button { store.send(.confirmedTapped) } label: {
                Text(showsResend ? "I've Confirmed — Sign In" : "Back to Sign In").frame(maxWidth: .infinity)
            }
            .buttonStyle(.framePrimary)
            if showsResend {
                Button { store.send(.resendTapped) } label: {
                    HStack {
                        if store.isWorking { ProgressView().tint(FrameColor.textPrimary) }
                        Text("Resend Link")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
                .disabled(store.isWorking)
            }
        }
    }

    private func passwordField(contentType: UITextContentType) -> some View {
        ZStack(alignment: .topTrailing) {
            AccountTextField(
                label: "Password",
                text: $store.password,
                prompt: "Password",
                error: store.passwordError,
                isSecure: true,
                showsSecureText: store.showsPassword,
                contentType: contentType
            )
            Button(store.showsPassword ? "Hide" : "Show") { store.showsPassword.toggle() }
                .frameFont(.caption)
                .foregroundStyle(FrameColor.textSecondary)
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = store.errorMessage {
            AccountMessageBanner(message: error)
        }
        if let notice = store.notice {
            AccountMessageBanner(message: notice, isError: false)
        }
    }

    private var submitButton: some View {
        Button { store.send(.submitTapped) } label: {
            HStack(spacing: FrameSpacing.xs) {
                if store.isWorking { ProgressView().tint(FrameColor.ink) }
                Text(store.submitLabel)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.framePrimary)
        .disabled(store.isWorking)
    }

    private enum ModeOption: String, Identifiable, Hashable {
        case createAccount, signIn
        var id: String { rawValue }
        var label: String { self == .signIn ? "Sign In" : "Create Account" }
    }
}
