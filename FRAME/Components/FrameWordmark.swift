import SwiftUI

/// The FRAME wordmark: spaced serif capitals held inside two viewfinder corners.
struct FrameWordmark: View {
    var size: CGFloat = 15

    var body: some View {
        Text("FRAME")
            .font(.system(size: size, weight: .medium, design: .serif))
            .tracking(size * 0.42)
            // Tracking adds space after the last letter; balance it on the leading side.
            .padding(.leading, size * 0.42)
            .padding(.horizontal, size * 0.5)
            .padding(.vertical, size * 0.32)
            .foregroundStyle(FrameColor.textPrimary)
            .overlay {
                ViewfinderCorners(length: size * 0.55)
                    .stroke(FrameColor.rose, style: StrokeStyle(lineWidth: max(1, size * 0.075), lineCap: .square))
            }
            .dynamicTypeSize(.large)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("FRAME")
    }
}

/// Top-leading and bottom-trailing corner brackets, like a camera viewfinder.
struct ViewfinderCorners: Shape {
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - length, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - length))
        return path
    }
}

/// A centered empty state with a softly lit glyph.
struct EmptyStateView<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: FrameSpacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(FrameColor.textSecondary)
                .frame(width: 72, height: 72)
                .background(Circle().fill(FrameColor.surfaceRaised))
                .padding(.bottom, FrameSpacing.xxs)
                .accessibilityHidden(true)

            Text(title)
                .frameFont(.title2)
                .foregroundStyle(FrameColor.textPrimary)
                .multilineTextAlignment(.center)

            Text(message)
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)

            actions
                .padding(.top, FrameSpacing.xs)
        }
        .frame(maxWidth: .infinity)
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

#Preview {
    VStack(spacing: 60) {
        FrameWordmark(size: 22)
        EmptyStateView(
            symbol: "bookmark",
            title: "Nothing saved yet",
            message: "Save films from Discover and they'll wait for you here."
        ) {
            Button("Explore Discover") {}.buttonStyle(.frameGlass)
        }
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(FrameColor.canvas)
}
