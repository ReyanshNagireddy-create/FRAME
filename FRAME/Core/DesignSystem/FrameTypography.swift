import SwiftUI

/// Typographic roles.
///
/// Every role uses SF Pro: bold, tightly tracked display sizes for titles and a clean interface
/// voice for everything else. (Only the FRAME wordmark keeps its own type.) Every role scales with
/// Dynamic Type through `@ScaledMetric`, anchored to the closest system text style.
enum FrameFont: CaseIterable, Sendable {
    /// Featured-film title on Discover.
    case hero
    /// Screen titles ("Watchlist", "Search").
    case display
    /// Detail-page title.
    case title1
    /// Section titles.
    case title2
    /// Card titles, emphasized labels.
    case headline
    case body
    case callout
    case caption
    /// Small tracked uppercase labels — the "credits" voice of the app.
    case eyebrow
    /// Numerals inside match rings.
    case numeral

    struct Spec: Sendable {
        let size: CGFloat
        let weight: Font.Weight
        let design: Font.Design
        let textStyle: Font.TextStyle
        var tracking: CGFloat = 0
        var lineSpacing: CGFloat = 0
        var uppercased = false
        var monospacedDigits = false
    }

    var spec: Spec {
        switch self {
        case .hero:
            Spec(size: 34, weight: .bold, design: .default, textStyle: .largeTitle, tracking: -0.8)
        case .display:
            Spec(size: 32, weight: .bold, design: .default, textStyle: .largeTitle, tracking: -0.7)
        case .title1:
            Spec(size: 28, weight: .bold, design: .default, textStyle: .title, tracking: -0.6)
        case .title2:
            Spec(size: 20, weight: .bold, design: .default, textStyle: .title2, tracking: -0.4)
        case .headline:
            Spec(size: 15, weight: .semibold, design: .default, textStyle: .subheadline, tracking: -0.1)
        case .body:
            Spec(size: 15, weight: .regular, design: .default, textStyle: .body, lineSpacing: 4)
        case .callout:
            Spec(size: 13, weight: .regular, design: .default, textStyle: .footnote, lineSpacing: 2)
        case .caption:
            Spec(size: 12, weight: .medium, design: .default, textStyle: .caption, tracking: 0.1)
        case .eyebrow:
            Spec(size: 11, weight: .semibold, design: .default, textStyle: .caption2, tracking: 1.2, uppercased: true)
        case .numeral:
            Spec(size: 16, weight: .semibold, design: .default, textStyle: .headline, tracking: -0.3, monospacedDigits: true)
        }
    }
}

private struct FrameFontModifier: ViewModifier {
    private let spec: FrameFont.Spec
    @ScaledMetric private var size: CGFloat

    init(_ style: FrameFont) {
        spec = style.spec
        _size = ScaledMetric(wrappedValue: style.spec.size, relativeTo: style.spec.textStyle)
    }

    func body(content: Content) -> some View {
        content
            .font(font)
            .tracking(spec.tracking)
            .lineSpacing(spec.lineSpacing)
            .textCase(spec.uppercased ? .uppercase : nil)
    }

    private var font: Font {
        let base = Font.system(size: size, weight: spec.weight, design: spec.design)
        return spec.monospacedDigits ? base.monospacedDigit() : base
    }
}

/// A size between the roles that still follows the reader's text size.
private struct ScaledFontModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    /// A one-off size that scales with Dynamic Type like the roles do.
    func scaledFont(size: CGFloat, weight: Font.Weight, design: Font.Design = .default, relativeTo style: Font.TextStyle = .subheadline) -> some View {
        modifier(ScaledFontModifier(size: size, weight: weight, design: design, relativeTo: style))
    }

    /// Applies one of FRAME's typographic roles.
    func frameFont(_ style: FrameFont) -> some View {
        modifier(FrameFontModifier(style))
    }
}
