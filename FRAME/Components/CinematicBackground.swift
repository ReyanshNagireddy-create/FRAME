import SwiftUI

/// The neutral backdrop every screen sits on: soft charcoal with a faint lift at the top, so
/// screens never read as flat black. Artwork, not the background, provides the color.
struct CinematicBackground: View {
    enum Intensity {
        case subtle
        case standard

        var lift: Double {
            switch self {
            case .subtle: 0.025
            case .standard: 0.045
            }
        }
    }

    var intensity: Intensity = .standard

    var body: some View {
        ZStack {
            FrameColor.canvas
            LinearGradient(
                colors: [Color.white.opacity(intensity.lift), .clear],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.45)
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A padded block of content on FRAME glass.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = FrameSpacing.md
    var cornerRadius: CGFloat = FrameRadius.lg
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: cornerRadius)
    }
}

#Preview {
    ZStack {
        CinematicBackground()
        GlassCard {
            Text("A private screening room.")
                .frameFont(.title2)
                .foregroundStyle(FrameColor.textPrimary)
        }
        .padding()
    }
}
