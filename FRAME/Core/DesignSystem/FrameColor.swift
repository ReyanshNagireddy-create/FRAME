import SwiftUI

/// FRAME's color system.
///
/// Neutral charcoal surfaces and warm ivory highlights let the artwork carry the color: posters
/// and backdrops are the loudest things on screen. Burgundy is a small accent for focus and
/// selection, never a wash over whole screens.
enum FrameColor {
    // MARK: Surfaces — neutral charcoal

    /// App background. A soft, neutral charcoal rather than black.
    static let canvas = Color(hex: 0x121316)
    /// Grouped content and cards.
    static let surface = Color(hex: 0x1B1C20)
    static let surfaceRaised = Color(hex: 0x24262B)
    static let surfaceHighlight = Color(hex: 0x2E3036)

    // MARK: Ivory — the light surface

    /// Warm off-white for primary buttons, selected controls and highlight cards.
    static let ivory = Color(hex: 0xF5F1EA)
    /// A slightly deeper ivory for pressed and secondary light surfaces.
    static let ivoryMuted = Color(hex: 0xE6E0D6)
    /// Text on ivory.
    static let ink = Color(hex: 0x17181B)
    /// Supporting text on ivory (≈6:1 on ivory).
    static let inkSecondary = Color(hex: 0x5B5E66)

    // MARK: Text

    /// Primary copy and titles.
    static let textPrimary = Color(hex: 0xF4F2EE)
    /// Supporting copy (≈7:1 on canvas).
    static let textSecondary = Color(hex: 0xA8ACB4)
    /// Quiet labels and inactive controls (≈4.3:1 on canvas — never for body copy).
    static let textTertiary = Color(hex: 0x767B84)

    // MARK: Lines

    static let hairline = Color.white.opacity(0.08)
    static let hairlineStrong = Color.white.opacity(0.14)

    // MARK: Accent — burgundy family

    static let burgundyDeep = Color(hex: 0x45131F)
    static let burgundy = Color(hex: 0x7A1F31)
    static let crimson = Color(hex: 0xB23A51)
    /// The accent that is safe for small text on canvas (≈5:1).
    static let rose = Color(hex: 0xEA7C8F)
    /// Soft accent glow, used sparingly (selection, theater screens).
    static let ambientGlow = Color(hex: 0x8E1B2E)

    // MARK: Signals

    /// Audience-rating stars.
    static let star = Color(hex: 0xF4C152)
}

/// Reusable gradients built from the palette.
enum FrameGradient {
    /// Fades artwork into the canvas.
    static func scrim(from start: UnitPoint = .center, to end: UnitPoint = .bottom) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: FrameColor.canvas.opacity(0), location: 0),
                .init(color: FrameColor.canvas.opacity(0.55), location: 0.45),
                .init(color: FrameColor.canvas.opacity(0.92), location: 0.8),
                .init(color: FrameColor.canvas, location: 1),
            ],
            startPoint: start,
            endPoint: end
        )
    }
}
