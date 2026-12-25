import Foundation

/// Where a piece of knowledge about a title came from. FRAME shows this next to anything it didn't
/// read straight from the catalog.
enum EvidenceSource: String, Codable, Hashable, Sendable, CaseIterable {
    /// Read from the catalog provider (TMDB): genres, credits, runtime, keywords.
    case verifiedMetadata
    /// Something the viewer told FRAME.
    case userFeedback
    /// Written by FRAME's editors (fixed tables shipped with the app), not measured.
    case editorial
    /// Computed by one of FRAME's rules from the evidence listed with it.
    case algorithmicEstimate

    var label: String {
        switch self {
        case .verifiedMetadata: "From TMDB"
        case .userFeedback: "From you"
        case .editorial: "FRAME editorial"
        case .algorithmicEstimate: "Estimated"
        }
    }
}

/// One inferred characteristic of a title, with everything needed to judge it.
///
/// FRAME never stores an estimate for something it has no evidence about: a missing estimate
/// means *unknown*, never "none".
struct Estimate: Equatable, Codable, Sendable {
    /// 0–1. For dimensions, how strongly the title has the quality; for themes, 1 means present.
    var value: Double
    var source: EvidenceSource
    /// 0–1: how far FRAME trusts this value, from how direct the evidence is.
    var confidence: Double
    var createdAt: Date
    /// The rule (and its version) that produced the value, e.g. "traits-1".
    var algorithm: String
    /// Readable evidence, e.g. "Genre: Thriller (TMDB)" or "Synopsis mentions “stranded”".
    var evidence: [String]
}

/// The broad experience of watching a title, used by Storyline, Reality Check and matching.
enum ExperienceDimension: String, Codable, Hashable, Sendable, CaseIterable, CodingKeyRepresentable {
    case action
    case suspense
    case emotion
    case humor
    case mystery
    case pacing
    case spectacle
    case complexity
    case dialogue
    case darkness

    var title: String {
        switch self {
        case .action: "Action"
        case .suspense: "Suspense"
        case .emotion: "Emotional intensity"
        case .humor: "Humor"
        case .mystery: "Mystery"
        case .pacing: "Pacing"
        case .spectacle: "Visual spectacle"
        case .complexity: "Narrative complexity"
        case .dialogue: "Dialogue"
        case .darkness: "Dark tone"
        }
    }
}

/// Story themes FRAME can recognise from a synopsis or keywords.
enum StoryTheme: String, Codable, Hashable, Sendable, CaseIterable, CodingKeyRepresentable {
    case survival
    case competition
    case sacrifice
    case isolation
    case determination
    case triumph
    case problemSolving
    case exploration
    case family
    case revenge
    case heist
    case love
    case comingOfAge
    case urgency

    var title: String {
        switch self {
        case .survival: "Survival"
        case .competition: "Competition"
        case .sacrifice: "Sacrifice"
        case .isolation: "Isolation"
        case .determination: "Determination"
        case .triumph: "Triumph"
        case .problemSolving: "Impossible problems"
        case .exploration: "Exploration"
        case .family: "Family"
        case .revenge: "Revenge"
        case .heist: "Heists"
        case .love: "Love"
        case .comingOfAge: "Coming of age"
        case .urgency: "Race against time"
        }
    }
}
