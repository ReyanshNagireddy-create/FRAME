import Foundation

/// A sparse, weighted description of a title: feature key → weight.
struct FeatureVector: Equatable, Sendable {
    var weights: [String: Double]

    static let empty = FeatureVector(weights: [:])

    var isEmpty: Bool { weights.isEmpty }
}

/// How two titles relate, and why.
struct Similarity: Equatable, Sendable {
    /// 0–1 cosine similarity of the titles' feature vectors.
    var score: Double
    /// What the titles share, most important first.
    var shared: [SharedFeature]
}

struct SharedFeature: Equatable, Sendable {
    var key: String
    var contribution: Double
    var explanation: String
}

/// Feature keys, e.g. "genre:thriller", "director:Denis Villeneuve", "theme:survival".
enum FeatureKey {
    static func genre(_ genre: Genre) -> String { "genre:\(genre.rawValue)" }
    static func director(_ name: String) -> String { "director:\(name)" }
    static func cast(_ name: String) -> String { "cast:\(name)" }
    static func writer(_ name: String) -> String { "writer:\(name)" }
    static func composer(_ name: String) -> String { "composer:\(name)" }
    static func cinematographer(_ name: String) -> String { "cinematographer:\(name)" }
    static func language(_ code: String) -> String { "language:\(code)" }
    static func decade(_ year: Int) -> String { "decade:\(year / 10 * 10)" }
    static func theme(_ theme: StoryTheme) -> String { "theme:\(theme.rawValue)" }
    static func dimension(_ dimension: ExperienceDimension) -> String { "dimension:\(dimension.rawValue)" }

    /// "director", "genre", …
    static func family(of key: String) -> String {
        String(key.prefix { $0 != ":" })
    }

    /// The part after the family, e.g. "Denis Villeneuve".
    static func value(of key: String) -> String {
        guard let colon = key.firstIndex(of: ":") else { return key }
        return String(key[key.index(after: colon)...])
    }

    /// A short readable name, e.g. "Science Fiction" or "Denis Villeneuve".
    static func label(for key: String) -> String {
        let value = value(of: key)
        switch family(of: key) {
        case "genre": return Genre(rawValue: value)?.displayName ?? value
        case "theme": return StoryTheme(rawValue: value)?.title ?? value
        case "dimension": return ExperienceDimension(rawValue: value)?.title ?? value
        case "decade": return "\(value)s"
        case "language": return Locale(identifier: "en_US").localizedString(forLanguageCode: value) ?? value
        default: return value
        }
    }

    /// What kind of feature this is, e.g. "Director" or "Theme · estimated".
    static func kindLabel(for key: String) -> String {
        switch family(of: key) {
        case "genre": "Genre"
        case "director": "Director"
        case "cast": "Actor"
        case "writer": "Writer"
        case "composer": "Composer"
        case "cinematographer": "Cinematographer"
        case "language": "Language"
        case "decade": "Era"
        case "theme": "Theme · estimated"
        case "dimension": "Experience · estimated"
        default: "Feature"
        }
    }

    /// Why two titles that both have this feature are alike, e.g. "Both directed by Denis Villeneuve".
    static func sharedExplanation(for key: String) -> String {
        let label = label(for: key)
        switch family(of: key) {
        case "genre": return "Both \(label.lowercased())"
        case "director": return "Both directed by \(label)"
        case "cast": return "Both star \(label)"
        case "writer": return "Both written by \(label)"
        case "composer": return "Both scored by \(label)"
        case "cinematographer": return "Both shot by \(label)"
        case "language": return "Both in \(label)"
        case "decade": return "Both from the \(label)"
        case "theme": return "Both involve \(label.lowercased()) (estimated from their descriptions)"
        case "dimension": return "Similar \(label.lowercased()) (estimated from genre)"
        default: return "Both share \(label)"
        }
    }
}

enum SimilarityEngine {
    /// How much each kind of feature counts. A family's members share its weight, so four genres
    /// don't outweigh one director.
    static let familyWeights: [String: Double] = [
        "genre": 1.0, "director": 1.2, "cast": 0.6, "writer": 0.8, "composer": 0.5,
        "cinematographer": 0.5, "language": 0.3, "decade": 0.3, "theme": 0.7, "dimension": 0.6,
    ]

    static func vector(for traits: MovieTraits) -> FeatureVector {
        // Raw strengths per family: 1 for facts, scaled by confidence for estimates.
        var families: [String: [String: Double]] = [:]
        func add(_ key: String, _ strength: Double = 1) {
            guard strength > 0 else { return }
            families[FeatureKey.family(of: key), default: [:]][key] = strength
        }
        traits.genres.forEach { add(FeatureKey.genre($0)) }
        traits.directors.forEach { add(FeatureKey.director($0)) }
        traits.cast.forEach { add(FeatureKey.cast($0)) }
        traits.writers.forEach { add(FeatureKey.writer($0)) }
        traits.composer.map { add(FeatureKey.composer($0)) }
        traits.cinematographer.map { add(FeatureKey.cinematographer($0)) }
        // Only non-English languages: nearly every title is in English, so it says nothing about taste.
        if let code = traits.languageCode, code != "en" { add(FeatureKey.language(code)) }
        traits.year.map { add(FeatureKey.decade($0)) }
        for (theme, estimate) in traits.themes { add(FeatureKey.theme(theme), estimate.value * estimate.confidence) }
        for (dimension, estimate) in traits.dimensions { add(FeatureKey.dimension(dimension), estimate.value * estimate.confidence) }

        var weights: [String: Double] = [:]
        for (family, members) in families {
            let familyWeight = familyWeights[family] ?? 0.5
            // Divide by the family's length only when it exceeds 1, so weak estimates stay weak.
            let length = max(1, members.values.reduce(0) { $0 + $1 * $1 }.squareRoot())
            for (key, strength) in members { weights[key] = familyWeight * strength / length }
        }
        return FeatureVector(weights: weights)
    }

    static func cosine(_ a: FeatureVector, _ b: FeatureVector) -> Double {
        let lengths = a.length * b.length
        guard lengths > 0 else { return 0 }
        let (small, large) = a.weights.count <= b.weights.count ? (a, b) : (b, a)
        let dot = small.weights.reduce(0) { $0 + $1.value * (large.weights[$1.key] ?? 0) }
        return min(max(dot / lengths, 0), 1)
    }

    static func compare(_ a: MovieTraits, _ b: MovieTraits) -> Similarity {
        let va = vector(for: a), vb = vector(for: b)
        let lengths = va.length * vb.length
        guard lengths > 0 else { return Similarity(score: 0, shared: []) }
        let shared = va.weights.compactMap { key, weight -> SharedFeature? in
            guard let other = vb.weights[key] else { return nil }
            return SharedFeature(key: key, contribution: weight * other / lengths, explanation: FeatureKey.sharedExplanation(for: key))
        }
        .sorted { $0.contribution != $1.contribution ? $0.contribution > $1.contribution : $0.key < $1.key }
        return Similarity(score: cosine(va, vb), shared: shared)
    }
}

extension FeatureVector {
    var length: Double { weights.values.reduce(0) { $0 + $1 * $1 }.squareRoot() }

    /// The same direction with length 1 (empty stays empty).
    var unit: FeatureVector {
        let length = self.length
        guard length > 0 else { return self }
        return FeatureVector(weights: weights.mapValues { $0 / length })
    }
}
