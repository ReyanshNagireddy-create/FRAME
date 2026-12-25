import Charts
import ComposableArchitecture
import SwiftUI

/// FRAME Intelligence → Prediction Lab.
struct PredictionLabView: View {
    let store: StoreOf<PredictionLabFeature>

    private var report: PredictionReport { store.report }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.section) {
                ScreenHeader(
                    eyebrow: "FRAME Intelligence",
                    title: "Prediction Lab",
                    subtitle: "Before you watch, FRAME seals a guess at your rating. After you rate it, you see how close it came."
                )
                if !store.isLoaded {
                    ProgressView().tint(FrameColor.textSecondary).frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    if store.ratingsNeeded > 0 { needsRatings }
                    if !report.evaluated.isEmpty {
                        summary
                        if report.timeline.count >= 3 { timeline }
                        models
                        if !report.byGenre.isEmpty { breakdown("By genre", report.byGenre) }
                        // Only worth a table once there are two versions to compare.
                        if report.byVersion.count > 1 { breakdown("By model version", report.byVersion) }
                        if !report.largestMistakes.isEmpty { mistakes }
                    } else if store.ratingsNeeded == 0 {
                        noResultsYet
                    }
                    if !report.pending.isEmpty { sealed }
                    method
                }
            }
            .padding(.horizontal, FrameSpacing.screenMargin)
            .padding(.top, FrameSpacing.md)
            .padding(.bottom, FrameLayout.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .background { CinematicBackground(intensity: .subtle) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { store.send(.task) }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm, content: content)
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
    }

    private var needsRatings: some View {
        card {
            Text("Rate \(store.ratingsNeeded) more title\(store.ratingsNeeded == 1 ? "" : "s") to start")
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
            Text("FRAME learns only from your own ratings, so it needs at least \(PredictionEngine.minimumRatings) before it predicts anything. Rate films you've seen from their pages.")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var noResultsYet: some View {
        card {
            Text("No results yet")
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
            Text("Open a film you haven't seen: FRAME seals a prediction. Rate it after watching and the result shows up here.")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Results

    private var summary: some View {
        let shown = report.shown
        let baseline = report.byModel[.average]
        return IntelligenceSection(title: "How close FRAME gets", trailing: "\(report.evaluated.count) checked") {
            HStack(alignment: .top, spacing: FrameSpacing.sm) {
                StatTile(value: shown.map { "±" + points($0.mae) } ?? "—", label: "Typical miss", detail: "average gap, in points")
                if let shown, let baseline, baseline.count == shown.count {
                    let gain = baseline.mae - shown.mae
                    let sample = shown.count < 5 ? ", from \(shown.count) prediction\(shown.count == 1 ? "" : "s") so far" : ""
                    StatTile(
                        value: points(abs(gain)),
                        label: gain >= 0 ? "Closer" : "Further",
                        detail: "than guessing your average" + sample
                    )
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var timeline: some View {
        IntelligenceSection(title: "Misses over time") {
            card {
                Chart(report.timeline) { point in
                    BarMark(x: .value("Prediction", point.index + 1), y: .value("Miss", point.absoluteError), width: .ratio(0.5))
                        .foregroundStyle(FrameColor.textTertiary.opacity(0.6))
                        .cornerRadius(3)
                        .accessibilityLabel("Prediction \(point.index + 1)")
                        .accessibilityValue("Off by \(points(point.absoluteError)) points")
                    LineMark(x: .value("Prediction", point.index + 1), y: .value("Running average", point.runningMAE))
                        .foregroundStyle(FrameColor.rose)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: 0...max(2, (report.timeline.map(\.absoluteError).max() ?? 0).rounded(.up)))
                .chartYAxisLabel("Points off")
                .chartXAxisLabel("Predictions, oldest first", alignment: .center)
                .frame(height: 180)
                HStack(spacing: FrameSpacing.md) {
                    Legend(color: FrameColor.textTertiary.opacity(0.6), text: "Each miss")
                    Legend(color: FrameColor.rose, text: "Running average")
                }
            }
        }
    }

    private var models: some View {
        IntelligenceSection(title: "Models", trailing: "Lower is better") {
            card {
                ForEach(PredictionModel.allCases, id: \.self) { model in
                    if let score = report.byModel[model] {
                        ScoreRow(title: model.title, detail: modelDetail(model), score: score)
                    }
                }
            }
        }
    }

    private func modelDetail(_ model: PredictionModel) -> String {
        switch model {
        case .average: "Always guesses your average rating. The baseline."
        case .taste: "Your average, shifted by how well a film fits your taste."
        case .ridge: "Learns each feature's effect once you have \(PredictionEngine.ridgeMinimum)+ ratings."
        }
    }

    private func breakdown(_ title: String, _ scores: [ModelScore]) -> some View {
        IntelligenceSection(title: title) {
            card {
                ForEach(scores) { score in
                    ScoreRow(title: score.label, detail: nil, score: score)
                }
            }
        }
    }

    private var mistakes: some View {
        IntelligenceSection(title: "Biggest misses") {
            VStack(spacing: FrameSpacing.sm) {
                ForEach(report.largestMistakes) { record in
                    MistakeCard(record: record, corrected: store.corrected) { key in
                        store.send(.notAFactorTapped(key), animation: FrameMotion.snappy)
                    }
                }
            }
        }
    }

    // MARK: Sealed

    private var sealed: some View {
        IntelligenceSection(title: "Sealed", trailing: "\(report.pending.count) waiting") {
            VStack(spacing: 0) {
                ForEach(Array(report.pending.prefix(8).enumerated()), id: \.element.id) { index, record in
                    NavigationLink(state: CatalogPath.State.title(record.title.title)) {
                        HStack(spacing: FrameSpacing.sm) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FrameColor.rose)
                                .frame(width: 20)
                            Text(record.title.name)
                                .frameFont(.callout)
                                .foregroundStyle(FrameColor.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text("Rate it after watching")
                                .frameFont(.caption)
                                .foregroundStyle(FrameColor.textTertiary)
                        }
                        .padding(.vertical, FrameSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("\(record.title.name), prediction sealed until you rate it")
                    if index < min(report.pending.count, 8) - 1 {
                        Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
                    }
                }
            }
            .padding(.horizontal, FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }

    private var method: some View {
        Text("Each prediction uses only the ratings you'd given before it was made, and is checked only against a rating you gave afterwards. “±” is how far off FRAME has typically been for you, in rating points — not a probability.")
            .frameFont(.caption)
            .foregroundStyle(FrameColor.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private func points(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
}

private struct StatTile: View {
    let value: String
    let label: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(FrameColor.textPrimary)
                .monospacedDigit()
            Text(label)
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.rose)
            Text(detail)
                .frameFont(.caption)
                .foregroundStyle(FrameColor.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(FrameSpacing.md)
        // Tiles in a row share the taller one's height.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        .accessibilityElement(children: .combine)
    }
}

private struct ScoreRow: View {
    let title: String
    let detail: String?
    let score: ModelScore

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textPrimary)
                if let detail {
                    Text(detail)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: FrameSpacing.sm)
            VStack(alignment: .trailing, spacing: 2) {
                Text("±\(points(score.mae))")
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                    .monospacedDigit()
                Text("RMSE \(points(score.rmse)) · \(score.count)")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, FrameSpacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): typically off by \(points(score.mae)) points over \(score.count) predictions")
    }
}

private struct Legend: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 14, height: 4)
            Text(text).frameFont(.caption).foregroundStyle(FrameColor.textTertiary)
        }
    }
}

private struct MistakeCard: View {
    let record: PredictionRecord
    let corrected: Set<String>
    let notAFactor: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            HStack(spacing: FrameSpacing.sm) {
                IntelligencePoster(title: record.title.title, width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title.name)
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    Text("FRAME \(points(record.predicted)) · You \(record.actual ?? 0)")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .monospacedDigit()
                }
            }
            if let explanation = PredictionEvaluator.explanation(for: record) {
                Text(explanation)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !record.evidence.isEmpty {
                Text("Not a reason for you? Tell FRAME:")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                FlowLayout(spacing: FrameSpacing.xs - 2) {
                    ForEach(record.evidence.prefix(4), id: \.key) { evidence in
                        let done = corrected.contains(evidence.key)
                        Button {
                            notAFactor(evidence.key)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: done ? "checkmark" : "minus.circle")
                                Text("\(FeatureKey.label(for: evidence.key)) \(PredictionEvaluator.signed(evidence.points))")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(done ? FrameColor.textTertiary : FrameColor.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(Capsule().fill(FrameColor.surfaceRaised))
                            .overlay(Capsule().strokeBorder(FrameColor.hairline, lineWidth: 0.75))
                            .tapMargin(3)
                        }
                        .buttonStyle(.pressable)
                        .disabled(done)
                        .accessibilityLabel(done ? "\(FeatureKey.label(for: evidence.key)): noted" : "\(FeatureKey.label(for: evidence.key)) isn't a factor for me")
                    }
                }
            }
        }
        .padding(FrameSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
    }
}
