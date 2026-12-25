import SwiftUI

/// Ivory filled capsule. One per screen region — the primary action.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frameFont(.headline)
            .foregroundStyle(FrameColor.ink)
            .padding(.horizontal, controlSize == .small ? FrameSpacing.sm : FrameSpacing.lg)
            .frame(minHeight: controlSize == .small ? 40 : 48)
            .background(Capsule().fill(FrameColor.ivory))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(FrameMotion.snappy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Glass capsule for secondary actions.
struct GlassButtonStyle: ButtonStyle {
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frameFont(.headline)
            .foregroundStyle(FrameColor.textPrimary)
            .padding(.horizontal, controlSize == .small ? FrameSpacing.sm : FrameSpacing.md + 2)
            .frame(minHeight: controlSize == .small ? 40 : 48)
            .glassSurface(in: Capsule(), tintOpacity: 0.35)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(FrameMotion.snappy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

extension View {
    /// Makes a control easier to hit than it looks: taps up to `margin` points outside it count.
    /// Small round buttons keep their size and still offer the 44 points a fingertip needs.
    func tapMargin(_ margin: CGFloat) -> some View {
        contentShape(Rectangle().inset(by: -margin))
    }
}

/// Subtle press feedback for tappable cards.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(FrameMotion.snappy, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var framePrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var frameGlass: GlassButtonStyle { GlassButtonStyle() }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

/// Save/unsave control with an animated symbol swap and haptic confirmation.
struct WatchlistButton: View {
    enum Style {
        /// 48-pt glass circle.
        case circle
        /// Glass capsule with a label.
        case labeled
    }

    let isSaved: Bool
    var style: Style = .circle
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            switch style {
            case .circle:
                symbol
                    .frame(width: 48, height: 48)
                    .glassSurface(in: Circle(), tintOpacity: 0.35)
            case .labeled:
                HStack(spacing: FrameSpacing.xs) {
                    symbol
                    Text(isSaved ? "In Watchlist" : "Watchlist")
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
                .fixedSize()
                .frameFont(.headline)
                .padding(.horizontal, FrameSpacing.md + 2)
                .frame(minHeight: 48)
                .glassSurface(in: Capsule(), tintOpacity: 0.35)
            }
        }
        .buttonStyle(.pressable)
        .foregroundStyle(FrameColor.textPrimary)
        .animation(FrameMotion.snappy, value: isSaved)
        .sensoryFeedback(trigger: isSaved) { _, saved in
            saved ? .success : .impact(weight: .light)
        }
        .accessibilityLabel(isSaved ? "Remove from Watchlist" : "Add to Watchlist")
    }

    private var symbol: some View {
        Image(systemName: isSaved ? "checkmark" : "plus")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isSaved ? FrameColor.rose : FrameColor.textPrimary)
            .contentTransition(.symbolEffect(.replace.downUp))
    }
}

#Preview {
    VStack(spacing: 20) {
        Button("View Details") {}.buttonStyle(.framePrimary)
        Button("Trailer") {}.buttonStyle(.frameGlass)
        HStack {
            WatchlistButton(isSaved: false) {}
            WatchlistButton(isSaved: true) {}
            WatchlistButton(isSaved: true, style: .labeled) {}
        }
    }
    .padding(40)
    .background(FrameColor.canvas)
}
