import Foundation

/// One piece of evidence about the viewer's taste.
struct TasteSignal: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case favorite
        case rating(Int)
        case watched
        case watchlisted
        /// Picked during onboarding or in Edit Taste.
        case profilePick
        case moreLikeThis
        case lessLikeThis
        case notTonight
        case skipped
    }

    var kind: Kind
    /// What the signal is about: a title's features, or a single feature for profile picks.
    var vector: FeatureVector
    /// Shown as evidence, e.g. "Arrival" or "Your profile".
    var label: String
    var date: Date
    /// The title the signal is about, when there is one.
    var titleID: MediaID? = nil
}

/// What the viewer seems to like or dislike about one feature.
struct Preference: Equatable, Sendable {
    var key: String
    /// -1…1: negative is a dislike.
    var weight: Double
    /// How many distinct signals support it.
    var support: Int
    /// 0–1: high when few signals support it.
    var uncertainty: Double
    /// The titles (or "Your profile") behind it, strongest first, at most five.
    var evidence: [String]
}

extension Preference {
    /// How well supported the preference is, in words: FRAME doesn't show it as a number.
    var strengthLabel: String {
        let titles = support - (evidence.contains(Self.profileLabel) ? 1 : 0)
        guard titles > 0 else { return "From your profile" }
        let tier = titles >= 3 && weight >= 0.5 ? "Strong" : titles >= 2 ? "Growing" : "Early hint"
        return "\(tier) · \(titles) title\(titles == 1 ? "" : "s")"
    }

    /// The titles behind the preference, as a short sentence.
    var evidenceText: String {
        let fromProfile = evidence.contains(Self.profileLabel)
        let titles = evidence.filter { $0 != Self.profileLabel }
        let total = support - (fromProfile ? 1 : 0)
        guard total > 0, !titles.isEmpty else { return "You picked this" }
        let shown = titles.prefix(3)
        var text = "From " + shown.joined(separator: ", ")
        if total > shown.count { text += " and \(total - shown.count) more" }
        if fromProfile { text += " · your profile" }
        return text
    }

    /// The evidence label for things the viewer picked in their profile.
    static let profileLabel = "Your profile"
}

struct TasteVector: Equatable, Sendable {
    var preferences: [String: Preference]
    /// Features the viewer never wants to see. No score overrides these.
    var excluded: Set<String>
    var signalCount: Int

    static let empty = TasteVector(preferences: [:], excluded: [], signalCount: 0)

    var isEmpty: Bool { preferences.isEmpty }

    /// Strongest likes (or dislikes) first.
    func strongest(_ count: Int, positive: Bool = true) -> [Preference] {
        preferences.values
            .filter { positive ? $0.weight > 0 : $0.weight < 0 }
            .sorted { abs($0.weight) != abs($1.weight) ? abs($0.weight) > abs($1.weight) : $0.key < $1.key }
            .prefix(count)
            .map { $0 }
    }
}

/// How well a title fits the viewer's taste, with the reasons.
struct Affinity: Equatable, Sendable {
    struct Contribution: Equatable, Sendable {
        var key: String
        var value: Double
    }

    /// -1…1, shrunk toward 0 when the evidence is thin.
    var score: Double
    var isExcluded: Bool
    var contributions: [Contribution]
}

/// FRAME's interpretable taste model: a weighted preference vector built from the viewer's own
/// signals, with temporal decay, negative feedback and hard exclusions.
enum UserTasteModel {
    static let algorithm = "taste-1"

    /// Ratings are read against the viewer's own average once there are this many.
    static let ratingsForPersonalScale = 5

    private static let day: TimeInterval = 24 * 60 * 60

    /// How strongly a signal says "like" (positive) or "dislike" (negative), before decay.
    static func strength(of kind: TasteSignal.Kind, ratingMean: Double? = nil, ratingSpread: Double? = nil) -> Double {
        switch kind {
        case .favorite: 1.0
        case .profilePick: 0.8
        case .moreLikeThis: 0.7
        case .watchlisted: 0.35
        case .watched: 0.25
        case .skipped: -0.05
        case .notTonight: -0.4
        case .lessLikeThis: -0.7
        case let .rating(value):
            if let ratingMean, let ratingSpread {
                // Half a step per spread from the viewer's own average.
                min(max((Double(value) - ratingMean) / max(ratingSpread, 1) / 2, -1), 1)
            } else {
                min(max((Double(value) - 5.5) / 4.5, -1), 1)
            }
        }
    }

    /// How much a signal still counts after `age` seconds: halves every half-life.
    static func decay(of kind: TasteSignal.Kind, age: TimeInterval) -> Double {
        let halfLife: TimeInterval
        switch kind {
        case .profilePick: return 1
        case .notTonight: halfLife = 3 * day
        case .skipped: halfLife = 7 * day
        default: halfLife = 365 * day
        }
        return pow(0.5, max(age, 0) / halfLife)
    }

    /// How many times the viewer said each feature was the wrong reason.
    static func dampening(from feedback: [FeedbackEvent]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for event in feedback {
            if case let .wrongReason(feature) = event.kind { counts[feature, default: 0] += 1 }
        }
        return counts
    }

    static func build(signals: [TasteSignal], exclusions: Set<String> = [], dampened: [String: Int] = [:], now: Date) -> TasteVector {
        let ratings = signals.compactMap { signal -> Double? in
            if case let .rating(value) = signal.kind { return Double(value) } else { return nil }
        }
        var mean: Double?, spread: Double?
        if ratings.count >= ratingsForPersonalScale {
            let average = ratings.reduce(0, +) / Double(ratings.count)
            mean = average
            spread = (ratings.reduce(0) { $0 + pow($1 - average, 2) } / Double(ratings.count)).squareRoot()
        }

        var raw: [String: Double] = [:]
        var support: [String: [String: Double]] = [:]
        for signal in signals {
            let weight = strength(of: signal.kind, ratingMean: mean, ratingSpread: spread)
                * decay(of: signal.kind, age: now.timeIntervalSince(signal.date))
            guard weight != 0 else { continue }
            for (key, value) in signal.vector.unit.weights {
                let contribution = weight * value
                raw[key, default: 0] += contribution
                support[key, default: [:]][signal.label, default: 0] += abs(contribution)
            }
        }

        var preferences: [String: Preference] = [:]
        for (key, total) in raw where abs(total) > 0.0001 {
            let backers = support[key] ?? [:]
            preferences[key] = Preference(
                key: key,
                // Each "wrong reason" from the viewer halves the feature's pull, either way.
                weight: tanh(total) * pow(0.5, Double(dampened[key] ?? 0)),
                support: backers.count,
                uncertainty: 1 / (1 + Double(backers.count)).squareRoot(),
                evidence: backers.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(5).map(\.key)
            )
        }
        return TasteVector(preferences: preferences, excluded: exclusions, signalCount: signals.count)
    }

    static func affinity(of traits: MovieTraits, in taste: TasteVector) -> Affinity {
        affinity(of: SimilarityEngine.vector(for: traits), in: taste)
    }

    static func affinity(of features: FeatureVector, in taste: TasteVector) -> Affinity {
        let vector = features.unit
        if vector.weights.keys.contains(where: taste.excluded.contains) {
            return Affinity(score: -1, isExcluded: true, contributions: [])
        }
        // Each shared feature counts by the viewer's preference, the title's emphasis, and how
        // well supported the preference is.
        let contributions = vector.weights.compactMap { key, value -> Affinity.Contribution? in
            guard let preference = taste.preferences[key] else { return nil }
            return Affinity.Contribution(key: key, value: preference.weight * value * (1 - preference.uncertainty))
        }
        .sorted { abs($0.value) != abs($1.value) ? abs($0.value) > abs($1.value) : $0.key < $1.key }
        let score = contributions.reduce(0) { $0 + $1.value }
        return Affinity(score: min(max(score, -1), 1), isExcluded: false, contributions: contributions)
    }

    static func signals(
        favorites: [SavedTitle],
        ratings: [PersonalRating],
        history: [ViewingEvent],
        watchlist: [SavedTitle],
        profile: TasteProfile,
        feedback: [FeedbackEvent],
        traits: (MediaID) -> MovieTraits?,
        now: Date
    ) -> [TasteSignal] {
        func vector(_ title: Title) -> FeatureVector {
            SimilarityEngine.vector(for: traits(title.id) ?? MovieTraitService.traits(for: title, now: now))
        }
        var signals: [TasteSignal] = []
        signals += favorites.map { TasteSignal(kind: .favorite, vector: vector($0.title), label: $0.title.name, date: $0.addedAt, titleID: $0.id) }
        signals += ratings.map { TasteSignal(kind: .rating($0.value), vector: vector($0.title), label: $0.title.name, date: $0.ratedAt, titleID: $0.id) }

        // One watched signal per title, from its latest viewing; a rating already says more.
        let rated = Set(ratings.map(\.title.id))
        var latestViewing: [MediaID: ViewingEvent] = [:]
        for event in history where !rated.contains(event.title.id) {
            if let existing = latestViewing[event.title.id], existing.watchedAt >= event.watchedAt { continue }
            latestViewing[event.title.id] = event
        }
        signals += latestViewing.values
            .sorted { $0.watchedAt > $1.watchedAt }
            .map { TasteSignal(kind: .watched, vector: vector($0.title), label: $0.title.name, date: $0.watchedAt, titleID: $0.title.id) }

        signals += watchlist.map { TasteSignal(kind: .watchlisted, vector: vector($0.title), label: $0.title.name, date: $0.addedAt, titleID: $0.id) }

        // What the viewer told FRAME directly. Favorite titles are already counted above.
        let picks = profile.favoriteGenres.map(FeatureKey.genre)
            + profile.favoriteDirectors.map(FeatureKey.director)
            + profile.favoriteActors.map(FeatureKey.cast)
        signals += picks.map { TasteSignal(kind: .profilePick, vector: FeatureVector(weights: [$0: 1]), label: Preference.profileLabel, date: now) }

        for event in feedback {
            let kind: TasteSignal.Kind
            switch event.kind {
            case .moreLikeThis: kind = .moreLikeThis
            case .lessLikeThis: kind = .lessLikeThis
            case .notTonight: kind = .notTonight
            case .skipped: kind = .skipped
            default: continue
            }
            // Feedback on a title FRAME can't describe right now is left out, not guessed.
            guard let id = event.titleID, let known = traits(id) else { continue }
            signals.append(TasteSignal(kind: kind, vector: SimilarityEngine.vector(for: known), label: known.name, date: event.createdAt, titleID: id))
        }
        return signals
    }

    static func exclusions(from feedback: [FeedbackEvent]) -> Set<String> {
        var excluded = Set<String>()
        for event in feedback.sorted(by: { $0.createdAt < $1.createdAt }) {
            switch event.kind {
            case let .exclude(feature): excluded.insert(feature)
            case let .include(feature): excluded.remove(feature)
            default: break
            }
        }
        return excluded
    }
}
