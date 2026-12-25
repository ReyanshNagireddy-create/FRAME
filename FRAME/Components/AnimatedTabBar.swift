import SwiftUI

/// A floating glass tab bar. The selected tab sits on a soft ivory-tinted pill that glides
/// between tabs.
struct AnimatedTabBar: View {
    let selection: AppTab
    /// Tabs showing a small amber dot (FRILLION, while today's reel is waiting).
    var indicators: Set<AppTab> = []
    let onSelect: (AppTab) -> Void

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                TabBarItem(
                    tab: tab,
                    isSelected: tab == selection,
                    showsIndicator: indicators.contains(tab),
                    namespace: namespace,
                    reduceMotion: reduceMotion
                ) {
                    onSelect(tab)
                }
            }
        }
        .padding(.horizontal, FrameSpacing.xs - 2)
        .frame(height: 64)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(FrameColor.surface.opacity(0.72)))
        }
        .overlay {
            Capsule().strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
        }
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .padding(.horizontal, FrameSpacing.lg - 6)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab bar")
    }
}

private struct TabBarItem: View {
    let tab: AppTab
    let isSelected: Bool
    let showsIndicator: Bool
    let namespace: Namespace.ID
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                icon
                    .frame(height: 22)
                    .overlay(alignment: .topTrailing) {
                        if showsIndicator {
                            // Restrained: a small amber dot, not a badge.
                            Circle()
                                .fill(FrillionTheme.agedBrass)
                                .frame(width: 6, height: 6)
                                .shadow(color: FrillionTheme.agedBrass.opacity(0.6), radius: 3)
                                .offset(x: 5, y: -1)
                                .accessibilityHidden(true)
                        }
                    }
                Text(tab.title)
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.2)
            }
            .foregroundStyle(isSelected ? FrameColor.textPrimary : FrameColor.textTertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isSelected {
                    SelectionLight()
                        .matchedGeometryEffect(id: "selection-light", in: namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(.large)
        .accessibilityLabel(tab.title)
        .accessibilityValue(showsIndicator ? "Today's reel is ready" : "")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityShowsLargeContentViewer {
            Label(tab.title, systemImage: tab.symbol)
        }
    }
}

extension TabBarItem {
    @ViewBuilder
    fileprivate var icon: some View {
        if tab == .frillion {
            FilmReelIcon(isFilled: isSelected, lineWidth: isSelected ? 1.8 : 1.5)
                .frame(width: 25, height: 22)
                .scaleEffect(isSelected && !reduceMotion ? 1.04 : 1)
                .animation(FrameMotion.snappy, value: isSelected)
        } else {
            Image(systemName: tab.symbol)
                .symbolVariant(isSelected ? .fill : .none)
                .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                .symbolEffect(.bounce.down, options: .speed(1.4), value: reduceMotion ? false : isSelected)
        }
    }
}

/// The pill behind the selected tab.
private struct SelectionLight: View {
    var body: some View {
        Capsule()
            .fill(FrameColor.ivory.opacity(0.12))
            .overlay(Capsule().strokeBorder(FrameColor.ivory.opacity(0.08), lineWidth: 0.5))
            .padding(.vertical, 7)
            .padding(.horizontal, 3)
    }
}

#Preview {
    @Previewable @State var selection = AppTab.discover
    ZStack(alignment: .bottom) {
        CinematicBackground()
        AnimatedTabBar(selection: selection) { tab in
            withAnimation(FrameMotion.snappy) { selection = tab }
        }
        .padding(.bottom, 8)
    }
}
