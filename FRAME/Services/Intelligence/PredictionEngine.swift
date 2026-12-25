import Foundation

/// A title the viewer rated, as the models see it.
struct RatedExample: Equatable, Sendable {
    var titleID: MediaID
    var vector: FeatureVector
    var rating: Double
    var date: Date
}

/// Makes Prediction Lab's predictions from the viewer's own ratings, using only what exists at
/// the moment of predicting.
enum PredictionEngine {
    static let minimumRatings = 3
    static let ridgeMinimum = 12
    static let ridgeLambda = 1.5
    /// Uncertainty never claims to be tighter than this, in rating points.
    static let minimumUncertainty = 0.8

    static func predict(
        target: MovieTraits,
        poster: RemoteImage? = nil,
        examples: [RatedExample],
        signals: [TasteSignal],
        exclusions: Set<String> = [],
        dampened: [String: Int] = [:],
        now: Date
    ) -> PredictionRecord? {
        // Only what existed at the moment of predicting, and never the title itself.
        let past = examples.filter { $0.date <= now && $0.titleID != target.id }
        guard past.count >= minimumRatings else { return nil }
        let usable = signals.filter { $0.date <= now && $0.titleID != target.id }
        let mean = past.map(\.rating).reduce(0, +) / Double(past.count)
        let targetVector = SimilarityEngine.vector(for: target)
        var estimates: [PredictionModel: Double] = [.average: mean]

        // Taste match: your average, shifted by fit with your taste vector. The shift's size is
        // fitted to your own ratings, each scored by a taste model built without it.
        let pairs = past.map { example -> (affinity: Double, offset: Double) in
            let others = UserTasteModel.build(signals: usable.filter { $0.titleID != example.titleID }, dampened: dampened, now: now)
            return (UserTasteModel.affinity(of: example.vector, in: others).score, example.rating - mean)
        }
        let sumSquares = pairs.reduce(0) { $0 + $1.affinity * $1.affinity }
        let slope = sumSquares > 1e-6
            ? min(max(pairs.reduce(0) { $0 + $1.affinity * $1.offset } / sumSquares, 0), 8)
            : 3
        let taste = UserTasteModel.build(signals: usable, exclusions: exclusions, dampened: dampened, now: now)
        let affinity = UserTasteModel.affinity(of: targetVector, in: taste)
        estimates[.taste] = clamp(mean + slope * affinity.score)
        var primary = PredictionModel.taste
        var uncertainty = max(minimumUncertainty, rms(pairs.map { $0.offset - slope * $0.affinity }))
        var evidence = affinity.contributions.map { PredictionEvidence(key: $0.key, points: slope * $0.value) }

        // Feature regression, once there are enough ratings to learn per-feature effects.
        if past.count >= ridgeMinimum {
            let units = past.map(\.vector.unit)
            var counts: [String: Int] = [:]
            for unit in units { for key in unit.weights.keys { counts[key, default: 0] += 1 } }
            let keys = counts.filter { $0.value >= 2 && dampened[$0.key] == nil }.keys.sorted()
            let rows = units.map { unit in keys.map { unit.weights[$0] ?? 0 } }
            let targets = past.map { $0.rating - mean }
            if !keys.isEmpty, let beta = ridge(rows: rows, targets: targets, lambda: ridgeLambda) {
                let targetUnit = targetVector.unit
                let contributions = zip(keys, beta).map { key, coefficient in
                    PredictionEvidence(key: key, points: coefficient * (targetUnit.weights[key] ?? 0))
                }
                estimates[.ridge] = clamp(mean + contributions.reduce(0) { $0 + $1.points })
                let fitted = rows.map { row in zip(row, beta).reduce(0) { $0 + $1.0 * $1.1 } }
                // In-sample error understates real error; widen it a little.
                uncertainty = max(minimumUncertainty, 1.15 * rms(zip(targets, fitted).map { $0 - $1 }))
                primary = .ridge
                evidence = contributions
            }
        }

        let snapshot = TitleSnapshot(
            id: target.id, name: target.name, year: target.year, genres: target.genres, poster: poster
        )
        return PredictionRecord(
            title: snapshot,
            createdAt: now,
            primary: primary,
            estimates: estimates,
            uncertainty: uncertainty,
            evidence: Array(evidence.filter { abs($0.points) >= 0.05 }.sorted { abs($0.points) > abs($1.points) }.prefix(6)),
            trainingCount: past.count,
            actual: nil,
            ratedAt: nil
        )
    }

    /// A prediction for `title` from the viewer's library and feedback as they are right now.
    static func makePrediction(
        for title: Title,
        details: TitleDetails?,
        ratings: [PersonalRating],
        favorites: [SavedTitle],
        history: [ViewingEvent],
        watchlist: [SavedTitle],
        profile: TasteProfile,
        feedback: [FeedbackEvent],
        cachedTraits: [MediaID: MovieTraits],
        now: Date
    ) -> PredictionRecord? {
        func traits(_ title: Title) -> MovieTraits {
            cachedTraits[title.id] ?? MovieTraitService.traits(for: title, now: now)
        }
        let examples = ratings.map {
            RatedExample(titleID: $0.title.id, vector: SimilarityEngine.vector(for: traits($0.title)), rating: Double($0.value), date: $0.ratedAt)
        }
        let signals = UserTasteModel.signals(
            favorites: favorites, ratings: ratings, history: history, watchlist: watchlist, profile: profile,
            feedback: feedback, traits: { cachedTraits[$0] }, now: now
        )
        let target = MovieTraitService.traits(for: details?.title ?? title, details: details, now: now)
        return predict(
            target: target,
            poster: (details?.title ?? title).artwork.poster,
            examples: examples,
            signals: signals,
            exclusions: UserTasteModel.exclusions(from: feedback),
            dampened: UserTasteModel.dampening(from: feedback),
            now: now
        )
    }

    /// Solves ridge regression (XᵀX + λI)β = Xᵀy by Gaussian elimination. Nil when there is
    /// nothing to fit or the system is singular.
    static func ridge(rows: [[Double]], targets: [Double], lambda: Double) -> [Double]? {
        guard let width = rows.first?.count, width > 0, rows.count == targets.count else { return nil }
        // Augmented matrix [XᵀX + λI | Xᵀy].
        var matrix = Array(repeating: Array(repeating: 0.0, count: width + 1), count: width)
        for (row, target) in zip(rows, targets) {
            for i in 0..<width where row[i] != 0 {
                for j in 0..<width { matrix[i][j] += row[i] * row[j] }
                matrix[i][width] += row[i] * target
            }
        }
        for i in 0..<width { matrix[i][i] += lambda }

        for column in 0..<width {
            guard let pivot = (column..<width).max(by: { abs(matrix[$0][column]) < abs(matrix[$1][column]) }),
                  abs(matrix[pivot][column]) > 1e-12
            else { return nil }
            matrix.swapAt(column, pivot)
            for row in 0..<width where row != column {
                let factor = matrix[row][column] / matrix[column][column]
                if factor == 0 { continue }
                for j in column...width { matrix[row][j] -= factor * matrix[column][j] }
            }
        }
        return (0..<width).map { matrix[$0][width] / matrix[$0][$0] }
    }

    private static func clamp(_ rating: Double) -> Double { min(max(rating, 1), 10) }

    private static func rms(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : (values.reduce(0) { $0 + $1 * $1 } / Double(values.count)).squareRoot()
    }
}

/// Scores predictions honestly: only against ratings given after each prediction was made.
enum PredictionEvaluator {
    /// Fills in each prediction's actual rating, if the viewer rated the title after it was made.
    static func reconcile(_ records: [PredictionRecord], ratings: [PersonalRating]) -> [PredictionRecord] {
        let byTitle = Dictionary(ratings.map { ($0.title.id, $0) }, uniquingKeysWith: { $0.ratedAt >= $1.ratedAt ? $0 : $1 })
        return records.map { record in
            var record = record
            if let rating = byTitle[record.id], rating.ratedAt >= record.createdAt {
                record.actual = rating.value
                record.ratedAt = rating.ratedAt
            } else {
                record.actual = nil
                record.ratedAt = nil
            }
            return record
        }
    }

    static func report(_ records: [PredictionRecord]) -> PredictionReport {
        let evaluated = records.filter { $0.actual != nil }.sorted { $0.createdAt < $1.createdAt }
        let pending = records.filter { $0.actual == nil }.sorted { $0.createdAt > $1.createdAt }

        var byModel: [PredictionModel: ModelScore] = [:]
        for model in PredictionModel.allCases {
            byModel[model] = score(evaluated, label: model.title, model: model)
        }

        let genreGroups = Dictionary(grouping: evaluated.filter { !$0.title.genres.isEmpty }) { $0.title.genres[0] }
        let byGenre = genreGroups
            .compactMap { genre, records in records.count >= 2 ? score(records, label: genre.displayName, model: nil) : nil }
            .sorted { ($0.count, $1.label) > ($1.count, $0.label) }

        let byVersion = Dictionary(grouping: evaluated, by: \.modelVersion)
            .compactMap { version, records in score(records, label: version, model: nil) }
            .sorted { $0.label < $1.label }

        // A miss of under a point is close, not a mistake.
        let largestMistakes = evaluated
            .filter { abs($0.error() ?? 0) >= 1 }
            .sorted { abs($0.error() ?? 0) > abs($1.error() ?? 0) }
            .prefix(3)

        var total = 0.0
        let timeline = evaluated.enumerated().compactMap { index, record -> PredictionReport.TimelinePoint? in
            guard let error = record.error() else { return nil }
            total += abs(error)
            return PredictionReport.TimelinePoint(index: index, date: record.ratedAt ?? record.createdAt, absoluteError: abs(error), runningMAE: total / Double(index + 1))
        }

        return PredictionReport(
            evaluated: evaluated,
            pending: pending,
            byModel: byModel,
            byGenre: byGenre,
            byVersion: byVersion,
            largestMistakes: Array(largestMistakes),
            timeline: timeline
        )
    }

    /// MAE and RMSE for one model (or, with nil, each record's shown model).
    static func score(_ records: [PredictionRecord], label: String, model: PredictionModel?) -> ModelScore? {
        let errors = records.compactMap { $0.error(for: model) }
        guard !errors.isEmpty else { return nil }
        let count = Double(errors.count)
        return ModelScore(
            label: label,
            count: errors.count,
            mae: errors.reduce(0) { $0 + abs($1) } / count,
            rmse: (errors.reduce(0) { $0 + $1 * $1 } / count).squareRoot()
        )
    }

    /// Why a rated prediction missed, from the evidence it was made with. Nil when the miss was
    /// small or the evidence doesn't account for it.
    static func explanation(for record: PredictionRecord) -> String? {
        guard let error = record.error(), abs(error) >= 1.5 else { return nil }
        let likedMore = error > 0
        let causes = record.evidence
            .filter { likedMore ? $0.points <= -0.3 : $0.points >= 0.3 }
            .sorted { abs($0.points) > abs($1.points) }
            .prefix(2)
        guard !causes.isEmpty else { return nil }
        let list = causes.map { "\(FeatureKey.label(for: $0.key)) (\(signed($0.points)))" }.joined(separator: " and ")
        return likedMore
            ? "You liked it more than FRAME expected. It had marked it down for \(list)."
            : "You liked it less than FRAME expected. It had counted on \(list)."
    }

    /// "+1.2" or "−1.5" (with a true minus sign).
    static func signed(_ points: Double) -> String {
        let magnitude = abs(points).formatted(.number.precision(.fractionLength(1)))
        return points < 0 ? "−\(magnitude)" : "+\(magnitude)"
    }
}
