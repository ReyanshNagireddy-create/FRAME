import ComposableArchitecture
import SwiftUI

/// The Frillion tab: the day's curtains opening onto the landing, seven films, and the finished
/// reel. Movie pages opened from a finished reel push here like anywhere else in FRAME.
struct FrillionView: View {
    @Bindable var store: StoreOf<FrillionFeature>
    var isActive = true

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            FrillionBooth(store: store, isActive: isActive && scenePhase == .active)
                .toolbar(.hidden, for: .navigationBar)
        } destination: { store in
            CatalogDestination(store: store)
        }
        .fullScreenCover(item: $store.scope(state: \.trailerPlayer, action: \.trailerPlayer)) { player in
            TrailerPlayerView(store: player)
        }
        // Tabs stay alive in the app's ZStack, so the day's opening waits until the tab is shown.
        .onChange(of: isActive && scenePhase == .active, initial: true) { _, isRunning in
            store.send(.activeChanged(isRunning))
        }
    }
}

/// One stage behind every Frillion screen, with the interface over it.
private struct FrillionBooth: View {
    let store: StoreOf<FrillionFeature>
    var isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = StageModel()
    @State private var hasAppeared = false

    private var graphics: FrillionGraphicsMode {
        .resolved(store.graphics, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
    }

    var body: some View {
        ZStack {
            FrillionTheme.obsidian.ignoresSafeArea()
            if model.isReady {
                StageView(model: model, isRunning: isActive && store.path.isEmpty && store.trailerPlayer == nil, graphics: graphics)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            } else if model.hasFailed {
                StageFallback().ignoresSafeArea()
            }
            screen
        }
        .environment(model)
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: CGSize(width: proxy.size.width, height: proxy.size.height), initial: true) { _, size in
                    model.place { $0.size = size }
                }
            }
            .ignoresSafeArea()
        }
        .task { await model.load() }
        .onChange(of: StageCue(store: store, isReady: model.isReady || model.hasFailed, isActive: isActive), initial: true) { old, new in
            follow(old, new)
        }
        .onChange(of: reduceMotion, initial: true) { _, reduce in model.director.reduceMotion = reduce }
        .onChange(of: isActive) { _, active in if !active { FrillionSound.shared.stop() } }
        .task(id: model.openingStart) { await finishOpening() }
        .sheet(item: Binding(get: { store.sheet }, set: { store.send(.sheetChanged($0)) })) { sheet in
            switch sheet {
            case .howToPlay: FrillionHowToPlay()
            case .settings: FrillionSettings(store: store)
            case .archive: FrillionArchiveView(store: store)
            case .pause: FrillionPause(store: store)
            }
        }
    }

    /// Words wait until the film and the reel have cleared their place.
    private var settledArrival: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.45).delay(reduceMotion ? 0 : 0.55)),
            removal: .opacity.animation(.easeIn(duration: 0.25))
        )
    }

    @ViewBuilder
    private var screen: some View {
        ZStack {
            switch store.phase {
            case .starting: Color.clear
            case .opening, .landing: FrillionLandingView(store: store, skip: skipOpening).transition(.opacity)
            case .playing:
                FrillionPlayView(store: store, isActive: isActive).transition(settledArrival)
            case .finale: FrillionFinaleView { store.send(.finaleFinished) }.transition(.opacity)
            case let .report(day):
                if let reel = store.archive.reel(day) { FrillionReportView(store: store, reel: reel).transition(settledArrival) }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: store.phase)
    }

    // MARK: Following the game

    /// The parts of the game the scene cares about.
    private struct StageCue: Equatable {
        var phase: FrillionFeature.State.Phase
        var index: Int
        var clue: Int
        var isRevealing: Bool
        var isHintShown: Bool
        var score: Int
        var isReady: Bool
        var isActive: Bool
        var isCovered: Bool

        @MainActor
        init(store: StoreOf<FrillionFeature>, isReady: Bool, isActive: Bool) {
            let reel = store.reel
            phase = store.phase
            index = reel?.index ?? 0
            clue = reel?.current?.clue ?? 0
            isRevealing = reel?.isRevealing ?? false
            isHintShown = reel?.isHintShown ?? false
            score = reel?.score ?? 0
            self.isReady = isReady
            self.isActive = isActive
            isCovered = store.sheet != nil
        }
    }

    private func follow(_ old: StageCue, _ new: StageCue) {
        let t = model.now
        switch new.phase {
        case .starting:
            model.director.isDark = true

        case .opening:
            guard new.isReady, new.isActive, model.openingStart == nil else { return }
            // Replayed from settings: the sheet clears the stage first.
            let t = old.isCovered ? t + 0.4 : t
            hasAppeared = true
            model.director.isDark = false
            model.director.set(mode: .landing, at: t, animated: false)
            model.openingStart = t
            if store.soundOn { FrillionSound.shared.playOpening(reduceMotion: reduceMotion) }

        case .landing:
            guard new.isReady, new.isActive else { return }
            model.director.isDark = false
            if !hasAppeared {
                hasAppeared = true
                model.director.revealStart = t
            }
            if old.phase == .playing { FrillionSound.shared.stop() }
            model.director.advance = nil
            model.director.hintStart = nil
            model.director.finaleStart = nil
            model.director.score = new.score
            model.clearArtwork()
            model.director.set(mood: .idle, at: t)
            model.director.set(mode: .landing, at: t)

        case .playing:
            model.director.isDark = false
            let sameClue = old.phase == .playing && old.index == new.index && old.clue == new.clue
            if new.isRevealing {
                guard !(old.phase == .playing && old.isRevealing && old.index == new.index) || model.director.mode != .result else { return }
                let round = store.reel?.current, tier = round?.tier ?? .unexposed
                let live = old.phase == .playing && old.index == new.index
                if model.director.hintStart != nil { model.director.hintEnd = t }
                model.beginAward(from: new.score - tier.frames, tier: tier, animated: live)
                model.showArtwork(round.flatMap { CluePackLibrary.bundled.pack($0.movieID)?.posterURL })
                if live, let advance = model.director.advance { FrillionSound.shared.play(.advance(advance), sound: store.soundOn, touch: store.hapticsOn) }
                return
            }
            if old.phase == .playing, old.isRevealing {
                model.endAward(score: new.score)
            } else if old.phase != .playing {
                model.director.advance = nil
                model.director.score = new.score
                model.director.set(mood: .idle, at: t)
            }
            model.director.set(mode: .play, at: t)
            if new.isHintShown {
                if !(sameClue && old.isHintShown) || model.director.hintStart == nil {
                    // Arriving now, or already settled when the reel was reopened.
                    let live = sameClue
                    model.director.hintEnd = nil
                    model.director.hintStart = live ? t : t - 100
                    if live {
                        model.director.set(mood: .hinting, at: t)
                        FrillionSound.shared.play(.hint, sound: store.soundOn, touch: store.hapticsOn)
                    }
                }
            } else if model.director.hintStart != nil, model.director.hintEnd == nil {
                model.director.hintEnd = t
            }
            if old.phase == .playing, old.index == new.index, old.clue != new.clue {
                FrillionSound.shared.play(.clue, sound: store.soundOn, touch: store.hapticsOn)
            }

        case .finale:
            guard old.phase != .finale else { return }
            model.clearArtwork()
            model.director.advance = nil
            model.director.score = new.score
            model.director.set(mode: .finale, at: t)
            model.director.finaleStart = t
            model.director.set(mood: .correct(.oneInAFrillion), at: t + (reduceMotion ? 0 : 1.4))
            FrillionSound.shared.play(.finale, sound: store.soundOn, touch: store.hapticsOn)

        case let .report(day):
            guard old.phase != new.phase else { return }
            model.clearArtwork()
            model.director.isDark = false
            model.director.advance = nil
            model.director.finaleStart = nil
            model.director.hintStart = nil
            model.director.sections = store.archive.reel(day)?.rounds.map(\.tier) ?? []
            model.director.set(mood: .idle, at: t)
            model.director.set(mode: .report, at: t)
            if old.phase == .playing { FrillionSound.shared.play(.wind, sound: store.soundOn, touch: store.hapticsOn) }
        }
        if model.hasFailed, new.phase == .opening { store.send(.openingFinished) }
    }

    private func finishOpening() async {
        guard let start = model.openingStart else { return }
        let end = start + OpeningTimeline.duration(reduceMotion: reduceMotion)
        try? await Task.sleep(for: .seconds(max(0, end - model.now)))
        guard !Task.isCancelled else { return }
        if store.phase == .opening { store.send(.openingFinished) }
        try? await Task.sleep(for: .seconds(1.2))
        if !Task.isCancelled { model.openingStart = nil }
    }

    /// Runs on to the title rather than cutting: the last beat still develops.
    private func skipOpening() {
        guard store.phase == .opening else { return }
        FrillionSound.shared.stop()
        let target = model.now - (reduceMotion ? 0.4 : 2.05)
        model.openingStart = min(model.openingStart ?? target, target)
        store.send(.skipOpeningTapped)
    }
}

/// Without Metal, a quiet lit room: the game is all still there.
private struct StageFallback: View {
    var body: some View {
        RadialGradient(colors: [FrillionTheme.warmShadow, FrillionTheme.obsidian], center: .init(x: 0.42, y: 0.42), startRadius: 10, endRadius: 420)
    }
}

// MARK: - Landing

struct FrillionLandingView: View {
    let store: StoreOf<FrillionFeature>
    var skip: () -> Void

    @Environment(StageModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Settings take the place of Skip, so a tap meant for Skip a moment too late doesn't open them.
    @State private var areSettingsReady = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: model.openingStart == nil)) { _ in
            content(timeline)
        }
        // A replay starts from black, not from a fading copy of the settled title.
        .transaction { if store.phase == .opening { $0.animation = nil } }
        .contentShape(Rectangle())
        .onTapGesture(perform: skip)
        .task(id: store.phase) {
            areSettingsReady = false
            guard store.phase == .landing, (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
            areSettingsReady = true
        }
    }

    private var timeline: OpeningTimeline {
        if let start = model.openingStart { return OpeningTimeline(t: model.now - start, reduceMotion: reduceMotion) }
        return store.phase == .opening ? OpeningTimeline(t: 0) : .finished
    }

    private func content(_ timeline: OpeningTimeline) -> some View {
        VStack(spacing: 0) {
            topBar(timeline)
            FrillionWordmark(timeline: timeline)
            Text("Reel \(String(format: "%03d", store.reelNumber))\(typeSize.isAccessibilitySize ? "\n" : "  ·  ")\(FrillionCalendar.dateLabel(store.today, calendar: .current))")
                .frillionFont(.counterLabel)
                .foregroundStyle(FrillionTheme.mutedText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .opacity(timeline.interface)
            Color.clear
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { placeHero($0) }
            controls
                .opacity(timeline.interface)
                .offset(y: (1 - timeline.interface) * 10)
                .allowsHitTesting(store.phase == .landing)
                .accessibilityHidden(store.phase != .landing)
        }
        .padding(.horizontal, 24)
        // Clear of the floating tab bar.
        .padding(.bottom, 84)
        // Short labels only: past this size they'd push the reel and each other off a small phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// The reel fills the space between the title and the button, a little left of centre, with
    /// room above it for Flick.
    private func placeHero(_ rect: CGRect) {
        let width = rect.width + 48, head = 62.0
        let radius = max(56, min(width * 0.30, (rect.height - head) / 1.95))
        let slack = max(0, rect.height - head - radius * 1.885)
        model.place {
            $0.heroRadius = radius
            $0.hero = CGPoint(x: rect.midX - width * 0.045, y: rect.minY + head + radius * 0.885 + slack * 0.45)
        }
    }

    private func topBar(_ timeline: OpeningTimeline) -> some View {
        HStack {
            Spacer()
            if store.phase == .opening {
                Button(action: skip) {
                    Text("Skip")
                        .frillionFont(.secondary)
                        .foregroundStyle(FrillionTheme.mutedText)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityHint("Skips the curtain opening")
            } else {
                FrillionIconButton(symbol: "slider.horizontal.3", label: "Frillion settings") { store.send(.sheetChanged(.settings)) }
                    .opacity(timeline.interface)
                    .allowsHitTesting(areSettingsReady)
            }
        }
        .buttonStyle(.plain)
        .frame(height: 44)
        .padding(.trailing, -8)
    }

    private var controls: some View {
        VStack(spacing: 6) {
            Button(action: { store.send(.playTapped) }) { Text(primaryTitle) }
                .buttonStyle(FrillionPrimaryButtonStyle())
                .disabled(store.reel == nil)

            HStack(spacing: 18) {
                let s = store.statistics
                stat("Streak", s.currentStreak == 0 ? "–" : "\(s.currentStreak)", spoken: s.currentStreak == 0 ? "None yet" : s.currentStreak == 1 ? "1 day" : "\(s.currentStreak) days")
                stat("Best", s.best.map(String.init) ?? "–", spoken: s.best.map { "\($0) frames" } ?? "None yet")
            }
            .padding(.top, 12)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { links }
                VStack(spacing: 0) { links }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
            // The film leaves room for the words below the button.
            model.place { $0.footer = CGRect(x: rect.minX, y: rect.minY + 72, width: rect.width, height: max(rect.height - 72, 40)) }
        }
    }

    @ViewBuilder
    private var links: some View {
        quiet("How to play") { store.send(.sheetChanged(.howToPlay)) }
        quiet("Past reels") { store.send(.sheetChanged(.archive)) }
    }

    private var primaryTitle: String {
        guard let reel = store.reel else { return "No reel today" }
        if reel.isComplete { return "View results" }
        return reel.hasStarted ? "Continue reel" : "Play today's reel"
    }

    private func stat(_ label: String, _ value: String, spoken: String) -> some View {
        HStack(spacing: 8) {
            Text(label).frillionFont(.counterLabel).foregroundStyle(FrillionTheme.mutedText)
            Text(value).frillionFont(.answerTitle).foregroundStyle(FrillionTheme.ivory)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(spoken)")
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frillionFont(.secondary)
                .foregroundStyle(FrillionTheme.mutedText)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Wordmark

/// FRILLION DAILY developing like a print: dim silver first, then ivory, with one band of light.
struct FrillionWordmark: View {
    var timeline = OpeningTimeline.finished

    var body: some View {
        VStack(spacing: 6) {
            title
                .foregroundStyle(LinearGradient(colors: [FrillionTheme.ivory, FrillionTheme.champagne, FrillionTheme.agedBrass], startPoint: .top, endPoint: .bottom))
                .opacity(timeline.wordmark)
                .background { title.foregroundStyle(FrillionTheme.antiqueSilver.opacity(0.5 * min(1, timeline.wordmark * 2.4) * (1 - timeline.wordmark))) }
                .overlay { if timeline.sweep > 0, timeline.sweep < 1 { band.mask { title } } }
                .blur(radius: (1 - timeline.wordmark) * 5)
                .accessibilityAddTraits(.isHeader)
            Text("Daily")
                .frillionFont(.subtitle)
                .foregroundStyle(FrillionTheme.agedBrass)
                // Tracking adds a trailing gap; this keeps the word optically centred.
                .padding(.leading, 8)
                .opacity(timeline.daily)
                .blur(radius: (1 - timeline.daily) * 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frillion Daily")
        .accessibilityAddTraits(.isHeader)
    }

    private var title: some View {
        Text("Frillion")
            .frillionFont(.wordmark)
            .padding(.leading, 6)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var band: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [.clear, .white.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: proxy.size.width * 0.3)
                .offset(x: proxy.size.width * (timeline.sweep * 1.35 - 0.32))
        }
        .opacity(sin(timeline.sweep * .pi))
    }
}

// MARK: - Buttons

/// The one lit control on a screen: dark glass with a champagne edge and a small mechanical press.
struct FrillionPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed, shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        configuration.label
            .frillionFont(.button)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .foregroundStyle(FrillionTheme.ivory.opacity(isEnabled ? 1 : 0.45))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                shape.fill(LinearGradient(colors: [Color(hex: 0x2A221A), Color(hex: 0x14110F)], startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [FrillionTheme.champagne.opacity(pressed ? 1 : 0.8), FrillionTheme.agedBrass.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .opacity(isEnabled ? 1 : 0.4)
            }
            .contentShape(shape)
            .scaleEffect(pressed ? 0.98 : 1)
            .offset(y: pressed ? 1 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: pressed)
    }
}

/// A plain 44-point icon control.
struct FrillionIconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(FrillionTheme.champagne.opacity(0.9))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
