import SwiftUI

/// A labeled section on FRAME Intelligence screens.
struct IntelligenceSection<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                }
            }
            content
        }
    }
}

/// A 1–5 answer. Tapping the chosen value again clears it: every question is optional.
struct ScaleQuestion: View {
    let question: String
    let low: String
    let high: String
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text(question)
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
            HStack(spacing: FrameSpacing.xs) {
                ForEach(1...5, id: \.self) { step in
                    let isOn = (value ?? 0) >= step
                    Button {
                        value = value == step ? nil : step
                    } label: {
                        Text("\(step)")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(isOn ? FrameColor.ink : FrameColor.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                                    .fill(isOn ? FrameColor.ivory : FrameColor.surfaceRaised)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                                    .strokeBorder(isOn ? Color.clear : FrameColor.hairline, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.pressable)
                    .accessibilityHidden(true)
                }
            }
            .animation(FrameMotion.snappy, value: value)
            .sensoryFeedback(.selection, trigger: value)
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .frameFont(.caption)
            .foregroundStyle(FrameColor.textTertiary)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(question)
        .accessibilityValue(value.map { "\($0) of 5" } ?? "Not answered")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min((value ?? 0) + 1, 5)
            case .decrement: value = (value ?? 1) <= 1 ? nil : (value ?? 1) - 1
            @unknown default: break
            }
        }
    }
}

/// One of a few answers, as chips. Tapping the chosen answer again clears it.
struct ChoiceQuestion<Option: Hashable>: View {
    let question: String
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option?

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text(question)
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
            FlowLayout(spacing: FrameSpacing.xs) {
                ForEach(options, id: \.self) { option in
                    SelectableChip(text: label(option), isSelected: selection == option) {
                        selection = selection == option ? nil : option
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(question)
    }
}

/// A small official poster (or generated art when there's none).
struct IntelligencePoster: View {
    let title: Title
    var width: CGFloat = 54

    var body: some View {
        PosterArtwork(title: title, showsTypography: false)
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: FrameRadius.xs, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: FrameRadius.xs, style: .continuous).strokeBorder(FrameColor.hairline, lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// A navigation card for one FRAME Intelligence feature.
struct FeatureCard: View {
    let symbol: String
    let title: String
    let detail: String
    var badge: String?

    var body: some View {
        HStack(spacing: FrameSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .frame(width: 38, height: 38)
                .background(Circle().fill(FrameColor.burgundyDeep.opacity(0.7)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: FrameSpacing.xs) {
                    Text(title)
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(FrameColor.ink)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(FrameColor.rose))
                    }
                }
                Text(detail)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: FrameSpacing.xs)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(FrameSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
