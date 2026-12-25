import SwiftUI
import UIKit

/// A profile picture, or the viewer's initials when there isn't one.
struct AccountAvatarView: View {
    let data: Data?
    let initials: String
    var diameter: CGFloat = 72

    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [FrameColor.burgundy, FrameColor.burgundyDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initials.isEmpty ? "?" : initials)
                    .font(.system(size: diameter * 0.36, weight: .bold, design: .rounded))
                    .foregroundStyle(FrameColor.ivory)
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// A labeled text field in FRAME's style (the search field's shape), with an error underneath.
struct AccountTextField: View {
    let label: String
    @Binding var text: String
    var prompt: String = ""
    /// What the field accepts. An error takes its place.
    var hint: String?
    var error: String?
    var isSecure = false
    var showsSecureText = false
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .never
    var leadingSymbol: String?

    @FocusState private var isFocused: Bool
    @Environment(\.revealField) private var revealField

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            HStack(spacing: FrameSpacing.xs) {
                if let leadingSymbol {
                    Text(leadingSymbol)
                        .frameFont(.body)
                        .foregroundStyle(FrameColor.textTertiary)
                }
                Group {
                    if isSecure && !showsSecureText {
                        SecureField("", text: $text, prompt: Text(prompt).foregroundStyle(FrameColor.textTertiary))
                    } else {
                        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(FrameColor.textTertiary))
                    }
                }
                .frameFont(.body)
                .foregroundStyle(FrameColor.textPrimary)
                .tint(FrameColor.rose)
                .focused($isFocused)
                .textContentType(contentType)
                .keyboardType(keyboard)
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled()
            }
            .padding(.horizontal, FrameSpacing.md)
            .frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous).fill(FrameColor.surfaceRaised))
            .overlay {
                RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            }
            // The whole box starts typing, not only the line of text in it.
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
            .animation(FrameMotion.snappy, value: isFocused)
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.rose)
                    .transition(.opacity)
            } else if let hint {
                Text(hint)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
            }
        }
        .id(label)
        .task(id: isFocused) {
            // Once the keyboard is up. SwiftUI on its own only keeps the caret in view.
            guard isFocused, (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
            revealField(label)
        }
        .accessibilityElement(children: .contain)
    }

    private var borderColor: Color {
        if error != nil { return FrameColor.crimson.opacity(0.8) }
        return FrameColor.ivory.opacity(isFocused ? 0.35 : 0.06)
    }
}

/// A message about something that went wrong, with an optional way to dismiss it.
struct AccountMessageBanner: View {
    let message: String
    var isError = true
    var onDismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: FrameSpacing.sm) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? FrameColor.rose : FrameColor.ivory)
            Text(message)
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FrameColor.textTertiary)
                }
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(FrameSpacing.md - 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                .fill(isError ? FrameColor.burgundyDeep.opacity(0.55) : Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                .strokeBorder(isError ? FrameColor.crimson.opacity(0.45) : FrameColor.hairline, lineWidth: 0.75)
        )
    }
}

/// A chip that can be switched on and off, for genres and languages.
struct SelectableChip: View {
    let text: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .transition(.scale.combined(with: .opacity))
                }
                Text(text)
                    .scaledFont(size: 15, weight: .semibold)
            }
            .foregroundStyle(isSelected ? FrameColor.ink : FrameColor.textPrimary)
            .padding(.horizontal, 16)
            .frame(minHeight: 42)
            .background(Capsule().fill(isSelected ? FrameColor.ivory : FrameColor.surfaceRaised))
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : FrameColor.hairline, lineWidth: 0.75))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .animation(FrameMotion.snappy, value: isSelected)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A poster that can be picked, with a check when it is.
struct PickableTitleCell: View {
    let title: Title
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                PosterArtwork(title: title, showsTypography: true)
                    .aspectRatio(FrameLayout.posterAspect, contentMode: .fit)
                    .clipShape(.frameRounded(FrameRadius.sm))
                    .overlay {
                        RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                            .strokeBorder(isSelected ? FrameColor.ivory : FrameColor.hairline, lineWidth: isSelected ? 2.5 : 0.5)
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(FrameColor.ink, FrameColor.ivory)
                                .padding(6)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                Text(title.name)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(title.year.map(String.init) ?? " ")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
            }
        }
        .buttonStyle(.pressable)
        .animation(FrameMotion.snappy, value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title.name)\(title.year.map { ", \($0)" } ?? "")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A person who can be picked, with a check when they are.
struct PickablePersonCell: View {
    let person: PersonSummary
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                PersonAvatar(person: person, diameter: 84)
                    .overlay {
                        Circle().strokeBorder(isSelected ? FrameColor.ivory : Color.clear, lineWidth: 2.5)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(FrameColor.ink, FrameColor.ivory)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                Text(person.name)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if let department = person.department {
                    Text(department)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressable)
        .animation(FrameMotion.snappy, value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(person.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

extension EnvironmentValues {
    /// Scrolls the account field with this label clear of the keyboard.
    @Entry var revealField: @MainActor (String) -> Void = { _ in }
}

extension View {
    /// Keeps the whole field being typed in (label, box and message) above the keyboard and the
    /// button that rides on it.
    func revealsFocusedField() -> some View {
        ScrollViewReader { scroller in
            environment(\.revealField) { label in
                withAnimation(FrameMotion.smooth) { scroller.scrollTo(label, anchor: UnitPoint(x: 0.5, y: 0.94)) }
            }
        }
    }
}
