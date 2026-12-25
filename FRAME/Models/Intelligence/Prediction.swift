import Foundation

/// The models Prediction Lab compares, simplest first. The raw value is the model's version.
enum PredictionModel: String, Codable, Hashable, Sendable, CaseIterable, CodingKeyRepresentable {
    /// Your own average rating.
    case average = "average-1"
    /// Your average, shifted by how well the title fits your taste vector.
    case taste = "taste-affinity-1"
    /// Ridge regression on the features of the titles you've rated.
    case ridge = "ridge-1"

    var title: String {
        switch self {
        case .average: "Your average"
        case .taste: "Taste match"
        case .ridge: "Feature regression"
        }
    }
}

/// One feature's push on a prediction, in rating points.
struct PredictionEvidence: Equatable, Codable, Sendable {
    var key: String
    var points: Double
}

/// A prediction FRAME made before the viewer rated a title. The predicted value stays sealed until
/// the viewer rates it.
struct PredictionRecord: Identifiable, Equatable, Codable, Sendable {
    var id: MediaID { title.id }
    var title: TitleSnapshot
    var createdAt: Date
    /// The model whose estimate is shown.
    var primary: PredictionModel
    /// Every model's estimate, 1–10, so models can be compared on the same titles.
    var estimates: [PredictionModel: Double]
    /// ± in rating points: how far off this model has typically been for this viewer.
    var uncertainty: Double
    /// The features behind the primary estimate, strongest first.
    var evidence: [PredictionEvidence]
    /// How many of the viewer's ratings the models learned from.
    var trainingCount: Int
    /// The viewer's rating, once given after the prediction.
    var actual: Int?
    var ratedAt: Date?

    var predicted: Double { estimates[primary] ?? estimates[.average] ?? 0 }
    var modelVersion: String { primary.rawValue }

    /// Actual minus predicted, once rated.
    func error(for model: PredictionModel? = nil) -> Double? {
        guard let actual, let estimate = estimates[model ?? primary] else { return nil }
        return Double(actual) - estimate
    }
}

/// How one model has done on the predictions the viewer has since rated.
struct ModelScore: Equatable, Sendable, Identifiable {
    var id: String { label }
    var label: String
    var count: Int
    /// Mean absolute error, in rating points.
    var mae: Double
    /// Root mean squared error, in rating points.
    var rmse: Double
}

struct PredictionReport: Equatable, Sendable {
    /// Rated after the prediction, oldest first.
    var evaluated: [PredictionRecord]
    /// Still sealed: not rated yet.
    var pending: [PredictionRecord]
    var byModel: [PredictionModel: ModelScore]
    var byGenre: [ModelScore]
    var byVersion: [ModelScore]
    var largestMistakes: [PredictionRecord]
    /// The primary model's absolute error per evaluated prediction, with a running average.
    var timeline: [TimelinePoint]

    struct TimelinePoint: Equatable, Sendable, Identifiable {
        var id: Int { index }
        var index: Int
        var date: Date
        var absoluteError: Double
        var runningMAE: Double
    }

    /// The primary models' score (each record scored by the model it showed).
    var shown: ModelScore? { byVersion.isEmpty ? nil : PredictionEvaluator.score(evaluated, label: "Shown", model: nil) }
}
