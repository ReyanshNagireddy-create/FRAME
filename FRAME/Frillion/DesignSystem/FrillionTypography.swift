import SwiftUI
import UIKit

/// FRILLION's type: Share Tech Mono throughout (bundled, SIL OFL 1.1), with a system monospace
/// fallback only if the font fails to register.
enum FrillionTypography {
    static let postScriptName = "ShareTechMono-Regular"

    /// Whether the bundled font registered. Checked once.
    static let isFontAvailable: Bool = UIFont(name: postScriptName, size: 12) != nil

    /// Share Tech Mono at `size`, scaling with Dynamic Type relative to `style`.
    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        isFontAvailable
            ? .custom(postScriptName, size: size, relativeTo: style)
            : .system(size: size, design: .monospaced)
    }

    enum Style {
        case wordmark
        case subtitle
        case tier
        case answerTitle
        case counter
        case counterLabel
        case question
        case hint
        case button
        case secondary

        var size: CGFloat {
            switch self {
            case .wordmark: 44
            case .subtitle: 16
            case .tier: 28
            case .answerTitle: 20
            case .counter: 24
            case .counterLabel: 11.5
            case .question: 19
            case .hint: 15
            case .button: 16
            case .secondary: 13
            }
        }

        var tracking: CGFloat {
            switch self {
            case .wordmark: 6
            case .subtitle: 8
            case .tier: 4
            case .answerTitle: 1
            case .counter: 2
            case .counterLabel: 2.5
            case .question: 0.5
            case .hint: 1
            case .button: 2
            case .secondary: 1.5
            }
        }

        var uppercased: Bool {
            switch self {
            case .wordmark, .subtitle, .tier, .counterLabel, .button: true
            default: false
            }
        }

        var textStyle: Font.TextStyle {
            switch self {
            case .wordmark: .largeTitle
            case .subtitle, .answerTitle: .title3
            case .tier: .title
            case .counter: .title2
            case .counterLabel, .secondary: .caption
            case .question: .body
            case .hint: .callout
            case .button: .headline
            }
        }
    }
}

extension View {
    /// Applies a FRILLION type style (font, tracking, case).
    func frillionFont(_ style: FrillionTypography.Style) -> some View {
        font(FrillionTypography.font(style.size, relativeTo: style.textStyle))
            .tracking(style.tracking)
            .textCase(style.uppercased ? .uppercase : nil)
            .monospacedDigit()
    }
}
