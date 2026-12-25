import SwiftUI

/// A static film-grain texture, tiled across a view.
///
/// The noise tile is generated once from a fixed seed, so it costs nothing per frame and renders
/// identically in snapshot tests. Overlay blending makes grain most visible in midtones — the way
/// real film grain behaves — while leaving deep blacks clean.
struct FilmGrain: View {
    var opacity: Double = 0.35

    var body: some View {
        Image(decorative: FilmGrainTexture.tile, scale: 2)
            .resizable(resizingMode: .tile)
            .blendMode(.overlay)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

enum FilmGrainTexture {
    /// 160×160 px grayscale noise. `CGImage` is immutable and thread-safe.
    static let tile: CGImage = makeTile(size: 160, seed: 0x5EED_F2A3)

    private static func makeTile(size: Int, seed: UInt64) -> CGImage {
        var state = seed
        var pixels = [UInt8](repeating: 0, count: size * size)
        for index in pixels.indices {
            // xorshift64* — deterministic and fast.
            state ^= state >> 12
            state ^= state << 25
            state ^= state >> 27
            let value = (state &* 0x2545_F491_4F6C_DD1D) >> 56
            // Bias toward mid-gray so the overlay is gentle.
            pixels[index] = UInt8(clamping: 64 + Int(value) / 2)
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }
}
