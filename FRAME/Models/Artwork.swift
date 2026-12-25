import Foundation

/// Visual identity for a title.
///
/// Real artwork comes from the catalog provider as `RemoteImage`s. FRAME also keeps a generated,
/// abstract composition (palette + motif) that paints the loading state and stands in, with
/// typeset credits, when a title has no poster at all — so missing art never looks broken and
/// sample data never borrows copyrighted posters.
struct Artwork: Hashable, Codable, Sendable {
    var palette: ArtworkPalette
    var motif: ArtworkMotif
    var poster: RemoteImage?
    var backdrop: RemoteImage?

    init(_ motif: ArtworkMotif, _ palette: ArtworkPalette, poster: RemoteImage? = nil, backdrop: RemoteImage? = nil) {
        self.motif = motif
        self.palette = palette
        self.poster = poster
        self.backdrop = backdrop
    }

    var posterURL: URL? { poster?.large }
    var backdropURL: URL? { backdrop?.large }

    /// A deterministic generated look for any id, so the same title always gets the same art.
    static func generated(seed: String, poster: RemoteImage? = nil, backdrop: RemoteImage? = nil) -> Artwork {
        var rng = SeededRandom(string: seed)
        let motif = ArtworkMotif.allCases[Int(rng.next() % UInt64(ArtworkMotif.allCases.count))]
        let palette = ArtworkPalette.cinematic[Int(rng.next() % UInt64(ArtworkPalette.cinematic.count))]
        return Artwork(motif, palette, poster: poster, backdrop: backdrop)
    }
}

/// One image at two renditions, so thumbnails don't download hero-sized files.
struct RemoteImage: Hashable, Codable, Sendable {
    /// For cards, rows and thumbnails.
    var small: URL
    /// For heroes and detail headers.
    var large: URL

    /// Between the two, for large poster cards. TMDB serves every poster at this width too.
    var medium: URL {
        URL(string: small.absoluteString.replacingOccurrences(of: "/t/p/w342/", with: "/t/p/w500/")) ?? small
    }
}

/// Four colors, darkest to brightest, sampled from the film's look.
struct ArtworkPalette: Hashable, Codable, Sendable {
    var shadow: UInt32
    var base: UInt32
    var light: UInt32
    var accent: UInt32

    init(_ shadow: UInt32, _ base: UInt32, _ light: UInt32, _ accent: UInt32) {
        self.shadow = shadow
        self.base = base
        self.light = light
        self.accent = accent
    }

    /// Dark, filmic palettes for generated art.
    static let cinematic: [ArtworkPalette] = [
        ArtworkPalette(0x1A0D05, 0x7A451A, 0xE9A257, 0xF8DDB0),
        ArtworkPalette(0x06030A, 0x6A0C18, 0xC8323F, 0xE8C8A0),
        ArtworkPalette(0x05080A, 0x1A2E3A, 0x9EC8D8, 0xE8F4F8),
        ArtworkPalette(0x0A0608, 0x3D0A14, 0xA62A40, 0xF0B8A8),
        ArtworkPalette(0x080605, 0x3A2418, 0xD86A3A, 0xF2D8B0),
        ArtworkPalette(0x040608, 0x14202E, 0x4A6B8A, 0xC8D8E8),
        ArtworkPalette(0x0A0806, 0x2E2A22, 0x8A8270, 0xE8E0CC),
        ArtworkPalette(0x07040A, 0x241238, 0x7A4AA8, 0xE0C8F0),
    ]
}

/// Abstract compositions for generated artwork. Each evokes a kind of cinematic image.
enum ArtworkMotif: String, CaseIterable, Codable, Sendable {
    /// A low sun over a landform.
    case horizon
    /// A dark disc against a bright corona.
    case eclipse
    /// A single shaft of stage light.
    case beam
    /// Heavy vertical drapery around a lit doorway.
    case curtain
    /// Light falling through venetian blinds.
    case blinds
    /// A radial burst of light.
    case bloom
    /// Layered atmospheric haze over a skyline.
    case haze
    /// A diagonal division of light and dark.
    case split
    /// A dark vertical form in fog.
    case monolith
}
