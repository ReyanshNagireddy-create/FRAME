import SwiftUI

/// Large serif title used at the top of each tab.
struct ScreenHeader<Accessory: View>: View {
    var eyebrow: String?
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: FrameSpacing.xs - 2) {
                if let eyebrow {
                    Text(eyebrow)
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.rose)
                }
                Text(title)
                    .frameFont(.display)
                    .foregroundStyle(FrameColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: FrameSpacing.sm)
            accessory
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ScreenHeader where Accessory == EmptyView {
    init(eyebrow: String? = nil, title: String, subtitle: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Applies the iOS 18 zoom transition from a matched source, when there is one.
extension View {
    @ViewBuilder
    func frameZoomTransition(sourceID: String?, in namespace: Namespace.ID) -> some View {
        if let sourceID {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }
}

extension View {
    /// Fades scrolling content out beneath the status bar on screens without a navigation bar.
    func frameTopEdgeFade() -> some View {
        overlay(alignment: .top) {
            Color.clear
                .frame(height: FrameSpacing.md)
                .background(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: FrameColor.canvas.opacity(0.96), location: 0),
                            .init(color: FrameColor.canvas.opacity(0.82), location: 0.62),
                            .init(color: FrameColor.canvas.opacity(0), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .top)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
