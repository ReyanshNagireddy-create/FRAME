import CoreImage
import Kingfisher
import SwiftUI

/// The color a title's artwork brings to the screen behind it.
///
/// Real artwork is averaged once (Core Image's area average over the poster) and cached; generated
/// artwork uses its palette. The result is toned for backgrounds — rich but dark enough that light
/// text stays readable over it.
enum ArtworkTint {
    struct RGB: Hashable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
    }

    /// The background tint for a title, or `nil` while unknown.
    static func color(for title: Title) async -> Color? {
        if let url = title.artwork.poster?.small ?? title.artwork.backdrop?.small {
            guard let average = await ArtworkColorCache.shared.average(for: url) else { return nil }
            return toned(average)
        }
        return toned(rgb(title.artwork.palette.base))
    }

    /// Clamps brightness and saturation so the tint reads as color, never as a bright wash.
    static func toned(_ rgb: RGB) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(
            hue: hue,
            saturation: min(max(saturation * 1.1, 0.18), 0.62),
            brightness: min(max(brightness * 0.62, 0.2), 0.36)
        )
    }

    static func rgb(_ hex: UInt32) -> RGB {
        RGB(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Averages and remembers artwork colors, so each image is measured once.
actor ArtworkColorCache {
    static let shared = ArtworkColorCache()

    private var averages: [URL: ArtworkTint.RGB] = [:]
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])

    func average(for url: URL) async -> ArtworkTint.RGB? {
        if let cached = averages[url] { return cached }
        guard let image = try? await KingfisherManager.shared.retrieveImage(with: url).image.cgImage,
              let average = average(of: image)
        else { return nil }
        if averages.count > 300 { averages.removeAll() }
        averages[url] = average
        return average
    }

    private func average(of image: CGImage) -> ArtworkTint.RGB? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: input,
            kCIInputExtentKey: CIVector(cgRect: input.extent),
        ]), let output = filter.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return ArtworkTint.RGB(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
    }
}

/// A soft wash of a title's artwork color at the top of a screen, fading into the canvas.
struct ArtworkTintBackground: View {
    let title: Title?
    var height: CGFloat = 720

    @State private var tint: Color?

    var body: some View {
        ZStack(alignment: .top) {
            FrameColor.canvas
            LinearGradient(
                stops: [
                    .init(color: (tint ?? FrameColor.surfaceRaised).opacity(0.95), location: 0),
                    .init(color: (tint ?? FrameColor.surfaceRaised).opacity(0.55), location: 0.5),
                    .init(color: FrameColor.canvas, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: height)
        }
        .animation(.easeInOut(duration: 0.6), value: tint)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: title?.id) {
            guard let title else { return }
            if let color = await ArtworkTint.color(for: title) { tint = color }
        }
    }
}
