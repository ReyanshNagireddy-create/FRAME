import SwiftUI

/// Motion tokens. Movement in FRAME is short, damped and purposeful — a camera move, not a bounce.
enum FrameMotion {
    /// Taps, toggles, selection changes.
    static let snappy = Animation.spring(response: 0.34, dampingFraction: 0.86)
    /// Layout and navigation changes.
    static let smooth = Animation.spring(response: 0.5, dampingFraction: 0.9)
    /// Cross-fades between screens.
    static let fade = Animation.easeInOut(duration: 0.28)
    /// Loading reveals.
    static let reveal = Animation.easeOut(duration: 0.45)

    /// Returns a calm cross-fade when Reduce Motion is on.
    static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : animation
    }
}

extension EnvironmentValues {
    /// When `true`, components render their final state immediately (no appear animations,
    /// no ambient loops). Used by snapshot tests and static previews.
    @Entry var isStaticRendering: Bool = false
}
