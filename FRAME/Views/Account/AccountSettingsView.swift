import ComposableArchitecture
import SwiftUI

/// Account settings: the kind of account, password (email accounts), sign out, delete.
struct AccountSettingsView: View {
    @Bindable var store: StoreOf<AccountSettingsFeature>

    private var account: Account { store.account }

    var body: some View {
        ZStack {
            CinematicBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: FrameSpacing.xl) {
                    HStack {
                        Text("Account Settings")
                            .frameFont(.title1)
                            .foregroundStyle(FrameColor.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { store.send(.closeTapped) } label: { Text("Done").tapMargin(12) }
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.rose)
                    }

                    section("Account") {
                        row("Name", account.profile.displayName)
                        row("Username", "@\(account.profile.username)")
                        if let email = account.email {
                            row("Email", email)
                        }
                        row("Type", account.provider == .local ? "On this iPhone" : "FRAME account", isLast: true)
                    }

                    if account.provider == .local {
                        Text("This profile has no email or password. Your library and preferences are saved on this iPhone and aren't sent to FRAME's servers.")
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        passwordSection
                    }

                    if let error = store.errorMessage {
                        AccountMessageBanner(message: error)
                    }
                    if let notice = store.notice {
                        AccountMessageBanner(message: notice, isError: false)
                    }

                    VStack(spacing: FrameSpacing.sm) {
                        Button { store.send(.signOutTapped) } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.frameGlass)

                        Button(role: .destructive) { store.send(.deleteTapped) } label: {
                            HStack {
                                if store.isWorking { ProgressView().tint(FrameColor.rose) }
                                Text(account.provider == .local ? "Delete Profile" : "Delete Account")
                            }
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.rose)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .disabled(store.isWorking)
                    }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.vertical, FrameSpacing.lg)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .revealsFocusedField()
        }
        .preferredColorScheme(.dark)
        .alert($store.scope(state: \.alert, action: \.alert))
    }

    private var passwordSection: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            AccountTextField(
                label: "New password",
                text: $store.newPassword,
                prompt: "At least \(AccountValidation.minimumPasswordLength) characters",
                error: store.passwordError,
                isSecure: true,
                contentType: .newPassword
            )
            Button { store.send(.changePasswordTapped) } label: {
                Text("Change Password").frame(maxWidth: .infinity)
            }
            .buttonStyle(.frameGlass)
            .disabled(store.isWorking || store.newPassword.isEmpty)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text(title)
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, FrameSpacing.md)
                .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        }
    }

    private func row(_ label: String, _ value: String, isLast: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                Spacer()
                Text(value)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textPrimary)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, FrameSpacing.sm)
            if !isLast {
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
