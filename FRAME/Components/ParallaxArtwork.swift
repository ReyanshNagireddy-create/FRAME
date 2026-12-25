import SwiftUI

/// Backdrop that drifts at 60% scroll speed and stretches when pulled down.
///
/// The art fills the top `artFraction` of the frame and dissolves into the canvas, keeping its
/// focal point clear of the text that overlaps the lower part of the hero.
struct ParallaxArtwork: View {
    let title: Title
    let height: CGFloat
    var artFraction: CGFloat = 0.78

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let height = self.height
        let reduceMotion = self.reduceMotion
        PosterArtwork(title: title, composition: .backdrop)
            .overlay {
                // Darken toward the bottom so overlapping text stays legible.
                LinearGradient(
                    stops: [
                        .init(color: FrameColor.canvas.opacity(0), location: 0.35),
                        .init(color: FrameColor.canvas.opacity(0.8), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: height * artFraction)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.68),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: height * 1.4, alignment: .top)
            .visualEffect { content, proxy in
                let minY = proxy.frame(in: .scrollView).minY
                return content.offset(y: reduceMotion ? 0 : max(0, -minY) * 0.4)
            }
            .frame(height: height, alignment: .top)
            .clipped()
            .visualEffect { content, proxy in
                let stretch = max(0, proxy.frame(in: .scrollView).minY)
                return content.scaleEffect(1 + stretch / height, anchor: .bottom)
            }
    }
}
