import ComposableArchitecture
import SwiftUI

/// A dark sheet in FRILLION's type.
struct FrillionSheet<Content: View>: View {
    var title: String
    /// Only as tall as its content, so the stage stays in sight above it.
    var isCompact = false
    var dismiss: () -> Void
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 440

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text(title).frillionFont(.counterLabel).foregroundStyle(FrillionTheme.agedBrass).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: dismiss) {
                        Text("Done").frillionFont(.secondary).foregroundStyle(FrillionTheme.champagne).frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                content
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, isCompact ? 14 : 32)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([isCompact ? .height(height) : .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(FrillionTheme.carbon)
        .preferredColorScheme(.dark)
    }
}

struct FrillionHowToPlay: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FrillionSheet(title: "How to play", dismiss: { dismiss() }) {
            rule("Seven films a day. Each begins with one clue, and there are five in all.")
            rule("Name the film on the first clue for 100 frames. A wrong guess, or asking for the next clue, costs some of them.")
            VStack(spacing: 0) {
                ForEach(Array(PerformanceTier.allCases.reversed().enumerated()), id: \.element) { i, tier in
                    HStack {
                        Text(tier == .unexposed ? "Not named" : "Clue \(i + 1)").foregroundStyle(FrillionTheme.ivory)
                        Spacer()
                        Text("\(tier.frames)").foregroundStyle(tier.textHighlight)
                    }
                    .frillionFont(.hint)
                    .padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                }
            }
            rule("There's no countdown. After 30 seconds on a clue a small hint slides down the film. It's free.")
            rule("Near misses in spelling are fine. If a title has a number, like a sequel, it counts.")
        }
    }

    private func rule(_ text: String) -> some View {
        Text(text).frillionFont(.question).foregroundStyle(FrillionTheme.ivory.opacity(0.92)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
    }
}

/// Sound, touch and graphics; also what the pause screen offers.
private struct FrillionOptions: View {
    let store: StoreOf<FrillionFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Sound", isOn: Binding(get: { store.soundOn }, set: { store.send(.binding(.set(\.soundOn, $0))) })).frame(minHeight: 48)
            Toggle("Haptics", isOn: Binding(get: { store.hapticsOn }, set: { store.send(.binding(.set(\.hapticsOn, $0))) })).frame(minHeight: 48)
            ViewThatFits(in: .horizontal) {
                HStack { Text("Graphics").fixedSize(); Spacer(); graphics }
                VStack(alignment: .leading, spacing: 0) { Text("Graphics").fixedSize(); graphics }
            }
            .frame(minHeight: 48)
        }
        .frillionFont(.hint)
        .foregroundStyle(FrillionTheme.ivory)
        .tint(FrillionTheme.agedBrass)
    }

    private var graphics: some View {
        Menu {
            Picker("Graphics", selection: Binding(get: { store.graphics }, set: { store.send(.binding(.set(\.graphics, $0))) })) {
                ForEach(FrillionGraphicsMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                Text(store.graphics.title).fixedSize()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(FrillionTheme.champagne)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Graphics, \(store.graphics.title)")
    }
}

struct FrillionSettings: View {
    let store: StoreOf<FrillionFeature>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FrillionSheet(title: "Frillion settings", isCompact: true, dismiss: { dismiss() }) {
            FrillionOptions(store: store)
            FrillionRowButton(title: "Replay the opening") { store.send(.replayOpeningTapped) }
        }
    }
}

struct FrillionPause: View {
    let store: StoreOf<FrillionFeature>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FrillionSheet(title: "Paused", isCompact: true, dismiss: { dismiss() }) {
            Text("Your place is saved, and the hint clock has stopped.").frillionFont(.hint).foregroundStyle(FrillionTheme.ivory.opacity(0.85))
            Button { dismiss() } label: { Text("Keep playing") }.buttonStyle(FrillionPrimaryButtonStyle())
            FrillionOptions(store: store)
            FrillionRowButton(title: "Leave the reel") { store.send(.exitTapped) }
        }
    }
}

struct FrillionRowButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frillionFont(.hint).foregroundStyle(FrillionTheme.champagne).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Past reels

struct FrillionArchiveView: View {
    let store: StoreOf<FrillionFeature>
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let reels = store.archive.completed, s = store.statistics
        FrillionSheet(title: "Past reels", dismiss: { dismiss() }) {
            if reels.isEmpty {
                VStack(spacing: 14) {
                    FilmReelIcon().frame(width: 44, height: 44).foregroundStyle(FrillionTheme.agedBrass.opacity(0.7))
                    Text("No finished reels yet").frillionFont(.answerTitle).foregroundStyle(FrillionTheme.ivory)
                    Text("Finish today's seven films and the reel is kept here.").frillionFont(.hint).multilineTextAlignment(.center).foregroundStyle(FrillionTheme.mutedText)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 14) {
                    stat("Current streak", days(s.currentStreak))
                    stat("Longest streak", days(s.longestStreak))
                    stat("Best reel", s.best.map { "\($0)" } ?? "–")
                    stat("Average", "\(s.average)")
                    stat("First-clue answers", s.firstClueRate.formatted(.percent.precision(.fractionLength(0))))
                    stat("Perfect reels", "\(s.perfectReels)")
                }
                VStack(spacing: 0) {
                    ForEach(reels) { reel in
                        Button { store.send(.reportTapped(reel.id)) } label: { row(reel) }.buttonStyle(.plain)
                        Rectangle().fill(FrillionTheme.agedBrass.opacity(0.14)).frame(height: 0.5)
                    }
                }
            }
        }
    }

    private func days(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).frillionFont(.answerTitle).foregroundStyle(FrillionTheme.ivory)
            Text(label).frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ reel: DailyReel) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(FrillionCalendar.readable(reel.id)).frillionFont(.hint).foregroundStyle(FrillionTheme.ivory)
                FrameIndicators(reel: reel)
            }
            Spacer()
            Text("\(reel.score)").frillionFont(.answerTitle).foregroundStyle(FrillionTheme.champagne)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(FrillionCalendar.readable(reel.id)), \(reel.score) frames")
        .accessibilityHint("Opens this reel")
    }
}
