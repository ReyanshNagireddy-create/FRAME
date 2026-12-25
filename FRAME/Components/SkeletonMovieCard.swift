import SwiftUI

/// Placeholder poster shown while a row loads.
struct SkeletonMovieCard: View {
    var width: CGFloat = FrameLayout.carouselPosterWidth

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm - 2) {
            RoundedRectangle(cornerRadius: FrameRadius.sm, style: .continuous)
                .frame(width: width, height: width / FrameLayout.posterAspect)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .frame(width: width * 0.78, height: 11)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .frame(width: width * 0.42, height: 9)
        }
        .foregroundStyle(FrameColor.surfaceRaised)
        .shimmering()
        .accessibilityHidden(true)
    }
}

/// Skeleton for the whole Discover screen: a spotlight card and two rows, in the places the real
/// ones take, so nothing moves when they arrive.
struct DiscoverSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.section) {
            VStack(spacing: FrameSpacing.sm) {
                row(spacing: FrameSpacing.sm) {
                    spotlight(FrameColor.surfaceRaised)
                    spotlight(FrameColor.surface)
                }
                Color.clear.frame(height: 6) // page dots
            }

            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(FrameColor.surfaceRaised)
                        .frame(width: 180, height: 18)
                        .shimmering()
                        .padding(.horizontal, FrameSpacing.screenMargin)
                    row(spacing: 12) {
                        ForEach(0..<4, id: \.self) { _ in SkeletonMovieCard() }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    /// Runs past the screen's edge like a carousel. As a plain stack it would widen the page.
    private func row(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: spacing, content: content)
        }
        .scrollDisabled(true)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)
    }

    /// The spotlight card's shape: its poster, and the strip with its buttons.
    private func spotlight(_ color: Color) -> some View {
        VStack(spacing: 0) {
            Color.clear.aspectRatio(FrameLayout.posterAspect, contentMode: .fit)
            Color.clear.frame(height: 91)
        }
        .background(RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous).fill(color))
        .shimmering()
        .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.64, 280) }
    }
}

private struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isStaticRendering) private var isStaticRendering
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.06), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: width * 0.6)
                    .offset(x: -width * 0.6 + phase * width * 1.6)
                }
                .mask(content)
                .allowsHitTesting(false)
            }
            .onAppear {
                guard !reduceMotion, !isStaticRendering else { return }
                withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}

extension View {
    /// A soft light sweep for loading placeholders. Static when Reduce Motion is on.
    func shimmering() -> some View {
        modifier(Shimmer())
    }
}

#Preview {
    ScrollView { DiscoverSkeleton() }
        .ignoresSafeArea(edges: .top)
        .background(FrameColor.canvas)
}
