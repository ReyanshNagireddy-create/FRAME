import SwiftUI

/// 4-pt spacing scale.
enum FrameSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48

    /// Horizontal margin for screen content.
    static let screenMargin: CGFloat = 20
    /// Vertical rhythm between Discover sections.
    static let section: CGFloat = 34
}

/// Corner radii. All rounded rectangles in FRAME use the continuous (squircle) style.
enum FrameRadius {
    static let xs: CGFloat = 6
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 20
    static let xl: CGFloat = 28
}

enum FrameLayout {
    /// Poster aspect ratio (width / height), matching theatrical one-sheets.
    static let posterAspect: CGFloat = 2.0 / 3.0
    /// Width of posters in horizontal carousels.
    static let carouselPosterWidth: CGFloat = 124
    /// Landscape spotlight cards.
    static let landscapeCardWidth: CGFloat = 280
    /// Space scroll content leaves for the floating tab bar.
    static let tabBarClearance: CGFloat = 110
}

extension Shape where Self == RoundedRectangle {
    /// A continuous rounded rectangle using FRAME's radius scale.
    static func frameRounded(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}
