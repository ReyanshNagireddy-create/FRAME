import ComposableArchitecture
import SwiftUI

/// Aftertaste's questions, right after watching or a week later.
struct AftertasteView: View {
    @Bindable var store: StoreOf<AftertasteFeature>

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FrameSpacing.xl) {
                    header
                    if store.isFollowUp { followUpQuestions } else { initialQuestions }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.top, FrameSpacing.sm)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
            .background { CinematicBackground(intensity: .subtle).ignoresSafeArea() }
            .safeAreaInset(edge: .bottom) { saveBar }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { store.send(.notNowTapped) }
                        .foregroundStyle(FrameColor.textSecondary)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .task { store.send(.task) }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: FrameSpacing.md) {
            if let title = posterTitle {
                IntelligencePoster(title: title, width: 58)
            }
            VStack(alignment: .leading, spacing: FrameSpacing.xxs) {
                Text(store.isFollowUp ? "Aftertaste · a week later" : "Aftertaste")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.rose)
                Text(store.isFollowUp ? "How does \(store.titleName) sit now?" : "How was \(store.titleName)?")
                    .frameFont(.title2)
                    .foregroundStyle(FrameColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Answer what you like and skip the rest. Only what you answer is saved, on this iPhone.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var posterTitle: Title? {
        switch store.mode {
        case let .initial(title, _): title
        case let .followUp(record): record.title.title
        }
    }

    private var initialQuestions: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xl) {
            ScaleQuestion(question: "How entertaining was it?", low: "Not at all", high: "Very", value: $store.entertaining)
            ScaleQuestion(question: "How emotionally invested were you?", low: "Not at all", high: "Completely", value: $store.invested)
            ScaleQuestion(question: "How satisfying was it?", low: "Not at all", high: "Completely", value: $store.satisfying)
            ChoiceQuestion(question: "Would you watch it again?", options: Answer3.allCases, label: \.title, selection: $store.watchAgain)
            ChoiceQuestion(question: "Would you recommend it?", options: Answer3.allCases, label: \.title, selection: $store.recommend)
            VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                Toggle(isOn: $store.remindMe) {
                    Text("Ask me again in a week")
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                }
                .tint(FrameColor.rose)
                Text("A few questions once the first impression has settled, to tell enjoyment from what lasts. It's a local notification; iOS asks permission the first time.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        }
    }

    private var followUpQuestions: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xl) {
            ChoiceQuestion(question: "Have you thought about it since?", options: ThoughtFrequency.allCases, label: \.title, selection: $store.thoughtAbout)
            ChoiceQuestion(question: "Has your opinion changed?", options: OpinionChange.allCases, label: \.title, selection: $store.opinion)
            ChoiceQuestion(question: "Would you recommend it now?", options: Answer3.allCases, label: \.title, selection: $store.recommendNow)
            ChoiceQuestion(question: "Would you watch it again?", options: Answer3.allCases, label: \.title, selection: $store.watchAgainNow)
            ScaleQuestion(question: "How memorable was it?", low: "Forgettable", high: "Unforgettable", value: $store.memorable)
        }
    }

    private var saveBar: some View {
        Button {
            store.send(.saveTapped)
        } label: {
            Group {
                if store.isSaving {
                    ProgressView().tint(FrameColor.ink)
                } else {
                    Text(store.hasAnswers ? "Save" : "Answer a question to save")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.framePrimary)
        .disabled(!store.hasAnswers || store.isSaving)
        .opacity(store.hasAnswers ? 1 : 0.45)
        .animation(FrameMotion.snappy, value: store.hasAnswers)
        .padding(.horizontal, FrameSpacing.screenMargin)
        .padding(.vertical, FrameSpacing.sm)
        .background(.ultraThinMaterial.opacity(0.6))
    }
}
