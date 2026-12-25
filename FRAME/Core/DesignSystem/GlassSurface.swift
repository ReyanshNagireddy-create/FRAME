import SwiftUI

/// FRAME's glass material: a dark, blurred pane with a faint top-lit edge — like smoked glass in
/// a dim theater. Implemented with materials (not Liquid Glass) so it looks identical on iOS 18
/// and later.
private struct GlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var tintOpacity: Double
    var showsEdge: Bool

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(shape.fill(FrameColor.surface.opacity(tintOpacity)))
            }
            .overlay {
                if showsEdge {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.18),
                                Color.white.opacity(0.05),
                                Color.white.opacity(0.02),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
            }
            .clipShape(shape)
    }
}

extension View {
    /// Places the view on FRAME glass in the given shape.
    func glassSurface<S: InsettableShape>(
        in shape: S,
        tintOpacity: Double = 0.5,
        showsEdge: Bool = true
    ) -> some View {
        modifier(GlassSurfaceModifier(shape: shape, tintOpacity: tintOpacity, showsEdge: showsEdge))
    }

    /// Places the view on FRAME glass in a continuous rounded rectangle.
    func glassSurface(
        cornerRadius: CGFloat = FrameRadius.lg,
        tintOpacity: Double = 0.5,
        showsEdge: Bool = true
    ) -> some View {
        glassSurface(
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tintOpacity: tintOpacity,
            showsEdge: showsEdge
        )
    }
}
