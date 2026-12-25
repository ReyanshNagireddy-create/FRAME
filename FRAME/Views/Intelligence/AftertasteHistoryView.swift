import Charts
import ComposableArchitecture
import SwiftUI

/// FRAME Intelligence → Aftertaste.
struct AftertasteHistoryView: View {
    @Bindable var store: StoreOf<AftertasteHistoryFeature>

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.section) {
                ScreenHeader(
                    eyebrow: "FRAME Intelligence",
                    title: "Aftertaste",
                    subtitle: "What you felt right after a film, and what stayed with you a week later."
                )
                if !store.isLoaded {
                    ProgressView().tint(FrameColor.textSecondary).frame(maxWidth: .infinity, minHeight: 160)
                } else if store.records.isEmpty {
                    empty
                } else {
                    if !store.ready.isEmpty { ready }
                    charts
                    ForEach(store.collections) { collection in
                        CollectionRow(collection: collection)
                    }
                    if !store.upcoming.isEmpty { upcoming }
                    reminders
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
        .sheet(item: $store.scope(state: \.followUp, action: \.followUp)) { followUp in
            AftertasteView(store: followUp)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xs) {
            Text("No aftertaste yet")
                .frameFont(.headline)
                .foregroundStyle(FrameColor.textPrimary)
            Text("Mark a movie as watched and answer a few quick questions. A week later FRAME asks how it sits now, so you can see which films really stayed with you.")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(FrameSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
    }

    // MARK: Follow-ups

    private var ready: some View {
        IntelligenceSection(title: "Ready for a second look") {
            VStack(spacing: FrameSpacing.sm) {
                ForEach(store.ready) { record in
                    HStack(spacing: FrameSpacing.sm) {
                        IntelligencePoster(title: record.title.title, width: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.title.name)
                                .frameFont(.headline)
                                .foregroundStyle(FrameColor.textPrimary)
                            Text("Watched \(record.watchedAt.formatted(.dateTime.month(.abbreviated).day()))")
                                .frameFont(.caption)
                                .foregroundStyle(FrameColor.textTertiary)
                        }
                        Spacer(minLength: FrameSpacing.xs)
                        Button("Skip") { store.send(.skipFollowUpTapped(record.id), animation: FrameMotion.snappy) }
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                        Button("Answer") { store.send(.followUpTapped(record.id)) }
                            .buttonStyle(.framePrimary)
                            .controlSize(.small)
                    }
                    .padding(FrameSpacing.sm)
                    .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
                }
            }
        }
    }

    private var upcoming: some View {
        IntelligenceSection(title: "Coming up") {
            VStack(spacing: 0) {
                ForEach(Array(store.upcoming.enumerated()), id: \.element.id) { index, record in
                    HStack {
                        Text(record.title.name)
                            .frameFont(.callout)
                            .foregroundStyle(FrameColor.textSecondary)
                        Spacer()
                        Text(record.followUpDue.formatted(.relative(presentation: .named)))
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textTertiary)
                    }
                    .padding(.vertical, FrameSpacing.sm)
                    if index < store.upcoming.count - 1 {
                        Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
                    }
                }
            }
            .padding(.horizontal, FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }

    // MARK: Charts

    private struct Point: Identifiable {
        var id: MediaID
        var name: String
        var initial: Double
        var lasting: Double
    }

    private struct Average: Identifiable {
        var id: String { label }
        var label: String
        var value: Double
        var count: Int
    }

    private var points: [Point] {
        store.records.compactMap { record in
            let measures = AftertasteService.measures(record)
            guard let initial = measures.initialEnjoyment, let lasting = measures.lastingImpact else { return nil }
            return Point(id: record.id, name: record.title.name, initial: initial, lasting: lasting)
        }
    }

    private var averages: [Average] {
        let all = store.records.map(AftertasteService.measures)
        let measures: [(String, KeyPath<AftertasteMeasures, Double?>)] = [
            ("Enjoyment", \.initialEnjoyment), ("Emotion", \.emotionalImpact), ("Lasting", \.lastingImpact),
            ("Memorable", \.memorability), ("Rewatch", \.rewatchInterest),
        ]
        return measures.compactMap { label, path in
            let values = all.compactMap { $0[keyPath: path] }
            return values.isEmpty ? nil : Average(label: label, value: values.reduce(0, +) / Double(values.count), count: values.count)
        }
    }

    private var charts: some View {
        IntelligenceSection(title: "Right after vs. a week later") {
            VStack(alignment: .leading, spacing: FrameSpacing.md) {
                if points.isEmpty {
                    Text("Answer a week-later follow-up to see how each film held up against your first impression.")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Chart(points) { point in
                        PointMark(x: .value("Enjoyed right after", point.initial), y: .value("Stayed with you", point.lasting))
                            .foregroundStyle(FrameColor.rose)
                            .symbolSize(90)
                            .annotation(position: .top, alignment: .center, spacing: 4) {
                                Text(point.name)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(FrameColor.textSecondary)
                                    .lineLimit(1)
                                    .frame(maxWidth: 90)
                            }
                            .accessibilityLabel(point.name)
                            .accessibilityValue("Enjoyed \(level(point.initial)) right after, \(level(point.lasting)) a week later")
                    }
                    .chartXScale(domain: -0.08...1.12)
                    .chartYScale(domain: -0.05...1.15)
                    .chartXAxis { levelAxis }
                    .chartYAxis { levelAxis }
                    .chartXAxisLabel("Enjoyed right after", alignment: .center)
                    .chartYAxisLabel("Stayed with you")
                    .frame(height: 230)
                }

                if !averages.isEmpty {
                    Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
                    Text("Your averages")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                    Chart(averages) { average in
                        BarMark(x: .value("Measure", average.label), y: .value("Level", average.value))
                            .foregroundStyle(FrameColor.rose.gradient)
                            .cornerRadius(4)
                            .accessibilityValue("\(level(average.value)), from \(average.count) answer\(average.count == 1 ? "" : "s")")
                    }
                    .chartYScale(domain: 0...1)
                    .chartYAxis { levelAxis }
                    .frame(height: 150)
                }
                Text("Every point comes from your own answers. Low to high is your scale, not a rating of the film.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }

    private var levelAxis: some AxisContent {
        AxisMarks(values: [0, 0.5, 1]) { value in
            AxisGridLine().foregroundStyle(FrameColor.hairline)
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(number == 0 ? "Low" : number == 1 ? "High" : "Mid")
                        .font(.system(size: 10))
                        .foregroundStyle(FrameColor.textTertiary)
                }
            }
        }
    }

    private func level(_ value: Double) -> String {
        value >= 0.75 ? "high" : value >= 0.4 ? "medium" : "low"
    }

    // MARK: Settings

    private var reminders: some View {
        IntelligenceSection(title: "Reminders") {
            VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                Toggle(isOn: Binding(
                    get: { store.settings.aftertasteReminders },
                    set: { store.send(.remindersToggled($0)) }
                )) {
                    Text("Week-later reminders")
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                }
                .tint(FrameColor.rose)
                Text("Turning this off cancels reminders already set. Follow-ups still appear here when they're ready.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }
}

private struct CollectionRow: View {
    let collection: AftertasteCollection

    var body: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.title)
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                Text(collection.subtitle)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: FrameSpacing.sm) {
                    ForEach(collection.records) { record in
                        NavigationLink(state: CatalogPath.State.title(record.title.title)) {
                            VStack(alignment: .leading, spacing: FrameSpacing.xxs) {
                                IntelligencePoster(title: record.title.title, width: 92)
                                Text(record.title.name)
                                    .frameFont(.caption)
                                    .foregroundStyle(FrameColor.textPrimary)
                                    .lineLimit(2)
                                    .frame(width: 92, alignment: .leading)
                            }
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .accessibilityElement(children: .contain)
    }
}
