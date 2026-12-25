import SwiftUI

/// FRILLION's colours, in one place. Predominantly black; gold only on film edges, perforations,
/// reflections and projector light; the brightest champagne reserved for perfect answers.
enum FrillionTheme {
    // MARK: Environment

    static let obsidian = Color(hex: 0x07080B)
    static let carbon = Color(hex: 0x101116)
    static let charcoal = Color(hex: 0x15141C)
    static let projectionShadow = Color(hex: 0x08090D)
    static let warmShadow = Color(hex: 0x171311)
    static let photoBrown = Color(hex: 0x211A15)

    // MARK: Curtain

    static let curtainShadow = Color(hex: 0x19070E)
    static let oxbloodVelvet = Color(hex: 0x420F1D)
    static let curtainHighlight = Color(hex: 0x6D2536)

    // MARK: Metal and light

    static let agedBrass = Color(hex: 0xA88A56)
    static let darkBronze = Color(hex: 0x604929)
    static let antiqueSilver = Color(hex: 0xA9A9A7)
    static let champagne = Color(hex: 0xE8D4AE)
    static let dustHighlight = Color(hex: 0xD8BF94)

    // MARK: Text

    static let ivory = Color(hex: 0xEEE9DF)
    static let mutedText = Color(hex: 0xA19EA7)
    static let inactive = Color(hex: 0x777680)

    /// The same colours as linear RGB components, for Canvas lighting and shaders.
    enum RGB {
        static let agedBrass = SIMD3<Double>(0xA8, 0x8A, 0x56) / 255
        static let darkBronze = SIMD3<Double>(0x60, 0x49, 0x29) / 255
        static let champagne = SIMD3<Double>(0xE8, 0xD4, 0xAE) / 255
        static let photoBrown = SIMD3<Double>(0x21, 0x1A, 0x15) / 255
        static let warmShadow = SIMD3<Double>(0x17, 0x13, 0x11) / 255
        static let dust = SIMD3<Double>(0xD8, 0xBF, 0x94) / 255
        static let silver = SIMD3<Double>(0xA9, 0xA9, 0xA7) / 255
        static let oxblood = SIMD3<Double>(0x42, 0x0F, 0x1D) / 255
        static let curtainHighlight = SIMD3<Double>(0x6D, 0x25, 0x36) / 255
        static let curtainShadow = SIMD3<Double>(0x19, 0x07, 0x0E) / 255
    }

    static func color(_ rgb: SIMD3<Double>, opacity: Double = 1) -> Color {
        Color(.sRGB, red: rgb.x, green: rgb.y, blue: rgb.z, opacity: opacity)
    }
}

/// The six result tiers. Dark, low-saturation, multi-stop gradients with brighter lettering.
enum PerformanceTier: Int, CaseIterable, Sendable, Identifiable {
    case unexposed = 0
    case shortFilm = 20
    case featureFilm = 40
    case cinemaClassic = 65
    case masterpiece = 85
    case oneInAFrillion = 100

    var id: Int { rawValue }
    var frames: Int { rawValue }

    /// The tier for an answer on clue 1…5, or unsolved.
    static func forClue(_ clue: Int?) -> PerformanceTier {
        switch clue {
        case 1: .oneInAFrillion
        case 2: .masterpiece
        case 3: .cinemaClassic
        case 4: .featureFilm
        case 5: .shortFilm
        default: .unexposed
        }
    }

    var title: String {
        switch self {
        case .unexposed: "UNEXPOSED"
        case .shortFilm: "SHORT FILM"
        case .featureFilm: "FEATURE FILM"
        case .cinemaClassic: "CINEMA CLASSIC"
        case .masterpiece: "MASTERPIECE"
        case .oneInAFrillion: "ONE IN A FRILLION"
        }
    }

    var line: String {
        switch self {
        case .unexposed: "The picture slipped away."
        case .shortFilm: "Every frame counts."
        case .featureFilm: "The image comes into focus."
        case .cinemaClassic: "A beautifully timed exposure."
        case .masterpiece: "Almost a perfect exposure."
        case .oneInAFrillion: "One clue. Perfect exposure."
        }
    }

    /// Base, middle and highlight stops.
    var stops: [Color] {
        switch self {
        case .unexposed: [Color(hex: 0x250F18), Color(hex: 0x4A1E2C), Color(hex: 0x78384B)]
        case .shortFilm: [Color(hex: 0x252831), Color(hex: 0x4C515E), Color(hex: 0x87909E)]
        case .featureFilm: [Color(hex: 0x082C32), Color(hex: 0x245B5C), Color(hex: 0x579B94)]
        case .cinemaClassic: [Color(hex: 0x181A3B), Color(hex: 0x41467E), Color(hex: 0x7779C4)]
        case .masterpiece: [Color(hex: 0x301638), Color(hex: 0x673C69), Color(hex: 0xB378AC)]
        case .oneInAFrillion: [Color(hex: 0x594023), Color(hex: 0xAA8550), Color(hex: 0xEAD5A3)]
        }
    }

    var textHighlight: Color {
        switch self {
        case .unexposed: Color(hex: 0xC7899A)
        case .shortFilm: Color(hex: 0xC6CBD3)
        case .featureFilm: Color(hex: 0xA2D5C9)
        case .cinemaClassic: Color(hex: 0xB6B9EE)
        case .masterpiece: Color(hex: 0xE1BADB)
        case .oneInAFrillion: Color(hex: 0xFFF0CE)
        }
    }

    /// Lettering: the tier's highlight stop rising into its text highlight, light enough at the
    /// foot of each letter to read on the dark without any glow.
    var letteringGradient: LinearGradient {
        LinearGradient(colors: [stops[2].mix(with: textHighlight, by: 0.40), textHighlight], startPoint: .bottom, endPoint: .top)
    }

    var surfaceGradient: LinearGradient {
        LinearGradient(colors: stops, startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}
