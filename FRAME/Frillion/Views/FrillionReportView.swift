import ComposableArchitecture
import SwiftUI

/// A finished day: the wound reel with its seven developed films, the score, and every film to
/// look back over.
struct FrillionReportView: View {
    let store: StoreOf<FrillionFeature>
    var reel: DailyReel

    @Environment(StageModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isSharing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                Color.clear
                    .frame(height: 262)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                        model.place { $0.report = CGRect(x: rect.midX - 104, y: rect.minY + 48, width: 208, height: 208) }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Your finished reel. \(spokenFilms)")
                score
                films
                    .padding(.top, 26)
                actions
                    .padding(.top, 26)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in model.isScrolling = phase != .idle }
        .onDisappear { model.isScrolling = false }
        .sheet(isPresented: $isSharing) { FrillionShareSheet(reel: reel) }
        .sheet(item: Binding(get: { store.review }, set: { store.send(.reviewChanged($0)) })) { round in
            FrillionReviewSheet(store: store, reel: reel, round: round)
        }
    }

    private var header: some View {
        HStack {
            FrillionIconButton(symbol: "chevron.left", label: "Back to Frillion") { store.send(.reportClosed) }
            Spacer()
            VStack(spacing: 4) {
                Text("Reel \(String(format: "%03d", reel.number))").frillionFont(.subtitle).foregroundStyle(FrillionTheme.champagne)
                Text(FrillionCalendar.readable(reel.id)).frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
            }
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            FrillionIconButton(symbol: "square.and.arrow.up", label: "Share this reel") { isSharing = true }
        }
        .padding(.horizontal, -12)
        .padding(.top, 2)
    }

    private var score: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(reel.score)")
                    .font(FrillionTypography.font(46, relativeTo: .largeTitle)).tracking(3)
                    .foregroundStyle(FrillionTheme.ivory)
                Text("/ 700").frillionFont(.answerTitle).foregroundStyle(FrillionTheme.mutedText)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(reel.score) of 700 frames")
            Text(reel.solved == 7 ? "All seven films named" : "\(reel.solved) of 7 films named")
                .frillionFont(.hint)
                .foregroundStyle(FrillionTheme.ivory.opacity(0.85))
                .multilineTextAlignment(.center)
            let s = store.statistics
            Text("Streak \(s.currentStreak)\(typeSize.isAccessibilitySize ? "\n" : "  ·  ")Best \(s.best ?? reel.score)")
                .frillionFont(.secondary)
                .multilineTextAlignment(.center)
                .foregroundStyle(FrillionTheme.mutedText)
                .accessibilityLabel("Streak, \(s.currentStreak == 1 ? "1 day" : "\(s.currentStreak) days"). Personal best \(s.best ?? reel.score).")
        }
    }

    private var films: some View {
        VStack(spacing: 0) {
            ForEach(reel.rounds) { round in
                if let pack = CluePackLibrary.bundled.pack(round.movieID) {
                    Button { store.send(.reviewChanged(round)) } label: { row(round, pack) }
                        .buttonStyle(.plain)
                    if round.id != reel.rounds.last?.id {
                        Rectangle().fill(FrillionTheme.agedBrass.opacity(0.14)).frame(height: 0.5)
                    }
                }
            }
        }
    }

    private func row(_ round: DailyReel.Round, _ pack: CluePack) -> some View {
        HStack(spacing: 14) {
            Text("\(round.points)")
                .frillionFont(.answerTitle)
                .foregroundStyle(round.tier.textHighlight)
                .fixedSize()
                .frame(minWidth: 46, alignment: .trailing)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: pack.title)
                    .frillionFont(.hint)
                    .foregroundStyle(FrillionTheme.ivory)
                    .multilineTextAlignment(.leading)
                Text(round.solvedOn.map { "Named on clue \($0)" } ?? (round.isSkipped ? "Skipped" : "Not named"))
                    .frillionFont(.secondary)
                    .foregroundStyle(FrillionTheme.mutedText)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(FrillionTheme.inactive)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pack.title), \(round.points) frames")
        .accessibilityHint("Shows the clues and your guesses")
    }

    private var actions: some View {
        VStack(spacing: 6) {
            Button { isSharing = true } label: { Text("Share your reel") }.buttonStyle(FrillionPrimaryButtonStyle())
            Button { store.send(.sheetChanged(.archive)) } label: {
                Text("Past reels").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var spokenFilms: String {
        reel.rounds.enumerated().map { "Film \($0 + 1), \($1.points) of 100" }.joined(separator: ". ")
    }
}

// MARK: - One film, looked back on

struct FrillionReviewSheet: View {
    let store: StoreOf<FrillionFeature>
    var reel: DailyReel
    var round: DailyReel.Round

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let pack = CluePackLibrary.bundled.pack(round.movieID) {
            FrillionSheet(title: "Film \((reel.rounds.firstIndex { $0.id == round.id } ?? 0) + 1) of 7", dismiss: { dismiss() }) {
                let stacked = typeSize.isAccessibilitySize
                (stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))) {
                    poster(pack)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: pack.title).frillionFont(.answerTitle).foregroundStyle(FrillionTheme.ivory)
                        Text(verbatim: "\(pack.year)").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
                        Text(verbatim: pack.director.joined(separator: ", ")).frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(round.tier.title.capitalized)
                            Text("\(round.points) frames")
                        }
                        .frillionFont(.secondary).foregroundStyle(round.tier.textHighlight).padding(.top, 6)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 10) {
                    Button { store.send(.movieTapped(pack)) } label: { Text("Open film page") }.buttonStyle(FrillionPrimaryButtonStyle())
                    (stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
                        let isSaved = store.state.isSaved(pack.id)
                        secondary(isSaved ? "On Watchlist" : "Save to Watchlist", symbol: isSaved ? "checkmark" : "plus") { store.send(.saveTapped(pack)) }
                        secondary("Trailer", symbol: "play") { store.send(.trailerTapped(pack)) }.frame(width: stacked ? nil : 118)
                    }
                    if store.isTrailerMissing {
                        Text("No trailer could be loaded right now.").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
                    }
                }
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(0..<5, id: \.self) { i in clue(i + 1, pack) }
                }
            }
        }
    }

    private func poster(_ pack: CluePack) -> some View {
        AsyncImage(url: pack.posterURL) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                LinearGradient(colors: [FrillionTheme.photoBrown, FrillionTheme.carbon], startPoint: .top, endPoint: .bottom)
                FilmReelIcon().frame(width: 30, height: 30).foregroundStyle(FrillionTheme.agedBrass.opacity(0.6))
            }
        }
        .frame(width: 104, height: 156)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }

    private func clue(_ n: Int, _ pack: CluePack) -> some View {
        let seen = n <= round.clue, guesses = round.guesses.filter { $0.clue == n }
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Clue \(n)").frillionFont(.counterLabel).foregroundStyle(FrillionTheme.agedBrass)
                Spacer()
                if round.solvedOn == n {
                    Text("Named here").frillionFont(.secondary).foregroundStyle(round.tier.textHighlight)
                } else if !seen {
                    Text("Not needed").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
                }
            }
            Text(pack.clues[n - 1]).frillionFont(.hint).foregroundStyle(FrillionTheme.ivory.opacity(seen ? 0.92 : 0.62))
            if round.hints.contains(n) { Text("Hint: \(pack.hints[n - 1])").frillionFont(.secondary).foregroundStyle(FrillionTheme.dustHighlight) }
            ForEach(guesses, id: \.self) { Text("You said \($0.text)").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func secondary(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                Text(title).multilineTextAlignment(.center)
            }
            .frillionFont(.secondary)
            .foregroundStyle(FrillionTheme.ivory)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(FrillionTheme.mutedText.opacity(0.35), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
