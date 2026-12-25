import ComposableArchitecture
import SwiftUI

/// A film in play: the counters, then either the clue and its controls or the revealed answer.
struct FrillionPlayView: View {
    let store: StoreOf<FrillionFeature>
    var isActive: Bool

    @Environment(StageModel.self) private var model

    var body: some View {
        if let reel = store.reel, let round = reel.current {
            let pack = CluePackLibrary.bundled.pack(round.movieID)
            VStack(spacing: 0) {
                FrillionHUD(store: store, reel: reel)
                    .padding(.horizontal, 20)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in model.place { $0.hud = rect.insetBy(dx: 14, dy: 8) } }
                ZStack {
                    if let pack {
                        if reel.isRevealing {
                            FrillionResultView(store: store, reel: reel, round: round, pack: pack)
                                .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.12)))
                        } else {
                            FrillionClueView(store: store, reel: reel, round: round, pack: pack, isActive: isActive)
                                .id(round.movieID)
                                .transition(.opacity.animation(.easeInOut(duration: 0.28)))
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: reel.isRevealing)
            }
        }
    }
}

// MARK: - Counters

private struct FrillionHUD: View {
    let store: StoreOf<FrillionFeature>
    var reel: DailyReel

    @Environment(StageModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            TimelineView(.animation(paused: !model.isMoving)) { _ in
                Text("\(model.total(reel.score))")
                    .frillionFont(.counter)
                    .foregroundStyle(FrillionTheme.ivory)
                    .contentTransition(.identity)
            }
            .frame(minWidth: 88, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Total, \(reel.score) frames")
            Spacer(minLength: 0)
            FrameIndicators(reel: reel)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                FrillionIconButton(symbol: store.soundOn ? "speaker.wave.2" : "speaker.slash", label: store.soundOn ? "Mute sound" : "Turn sound on") {
                    store.send(.binding(.set(\.soundOn, !store.soundOn)))
                    if store.soundOn == false { FrillionSound.shared.stop() }
                }
                FrillionIconButton(symbol: "pause", label: "Pause") { store.send(.sheetChanged(.pause)) }
            }
            .frame(width: 88)
        }
        .padding(.trailing, -10)
        .frame(minHeight: 48)
        // Brief labels stop growing before they'd push each other off a narrow phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Seven tiny perforated frames, one per film: each fills from the bottom by the share of its
/// hundred that was developed, so the result never rests on colour alone.
struct FrameIndicators: View {
    var tiers: [PerformanceTier?]
    var current: Int?
    var scale: CGFloat = 1

    init(reel: DailyReel) {
        tiers = reel.rounds.map { $0.isResolved ? $0.tier : nil }
        current = reel.isComplete ? nil : reel.index
    }

    init(tiers: [PerformanceTier?], current: Int? = nil, scale: CGFloat = 1) {
        self.tiers = tiers
        self.current = current
        self.scale = scale
    }

    var body: some View {
        Canvas { context, size in
            let gap = 4 * scale, w = (size.width - gap * 6) / 7, h = size.height
            for i in 0..<7 {
                let tier = tiers.indices.contains(i) ? tiers[i] : nil, isCurrent = current == i
                let frame = CGRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: h), body = Path(roundedRect: frame, cornerRadius: 1.6 * scale)
                context.fill(body, with: .color(FrillionTheme.photoBrown))
                let window = frame.insetBy(dx: 3.2 * scale, dy: 1.6 * scale)
                context.fill(Path(window), with: .color(FrillionTheme.obsidian.opacity(0.85)))
                if let tier, tier != .unexposed {
                    let rise = window.height * CGFloat(tier.frames) / 100
                    let filled = CGRect(x: window.minX, y: window.maxY - rise, width: window.width, height: rise)
                    context.fill(Path(filled), with: .linearGradient(Gradient(colors: [tier.stops[1], tier.stops[2]]), startPoint: CGPoint(x: 0, y: window.maxY), endPoint: CGPoint(x: 0, y: window.minY)))
                } else if tier == .unexposed {
                    var cross = Path()
                    cross.move(to: CGPoint(x: window.minX, y: window.midY))
                    cross.addLine(to: CGPoint(x: window.maxX, y: window.midY))
                    context.stroke(cross, with: .color(PerformanceTier.unexposed.stops[2]), lineWidth: 1.2 * scale)
                }
                for k in 0..<4 {
                    let y = frame.minY + h * (CGFloat(k) + 0.5) / 4 - 1 * scale
                    for x in [frame.minX + 1 * scale, frame.maxX - 2.2 * scale] {
                        context.fill(Path(CGRect(x: x, y: y, width: 1.2 * scale, height: 2 * scale)), with: .color(FrillionTheme.obsidian))
                    }
                }
                context.stroke(body, with: .color(isCurrent ? FrillionTheme.champagne : FrillionTheme.agedBrass.opacity(tier == nil ? 0.35 : 0.65)), lineWidth: (isCurrent ? 1.2 : 0.6) * scale)
            }
        }
        .frame(width: 7 * 15 * scale + 6 * 4 * scale, height: 20 * scale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let done = tiers.enumerated().compactMap { i, t in t.map { "film \(i + 1), \($0.frames)" } }
        return done.isEmpty ? "Seven films, none developed yet" : "Developed: " + done.joined(separator: "; ")
    }
}

// MARK: - The clue

private struct FrillionClueView: View {
    let store: StoreOf<FrillionFeature>
    var reel: DailyReel
    var round: DailyReel.Round
    var pack: CluePack
    var isActive: Bool

    @Environment(StageModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isTyping: Bool
    @State private var showsEvidence = false
    @State private var roomAbove: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroller in
                ScrollView {
                    clue
                        .padding(.top, isTyping || typeSize.isAccessibilitySize ? 6 : roomAbove)
                        .padding(.bottom, 12)
                        // The ribbon runs down the right; very large text takes the width back.
                        .padding(.trailing, typeSize.isAccessibilitySize ? 0 : 74)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(reduceMotion ? nil : Animation(StageEase()), value: isTyping)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // With the keyboard away, the clue sits a little above the middle.
                    if !isTyping { roomAbove = max(16, min(height * 0.17, 84)) }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onScrollPhaseChange { _, phase in model.isScrolling = phase != .idle }
                .onChange(of: reel.isHintShown) { _, shown in
                    if shown { withAnimation(.easeOut(duration: 0.4)) { scroller.scrollTo("hint", anchor: .bottom) } }
                }
                .onChange(of: round.clue) { _, _ in
                    showsEvidence = false
                    scroller.scrollTo("clue", anchor: .top)
                }
            }
            controls
        }
        .padding(.horizontal, 22)
        .onChange(of: MoodKey(typing: isTyping && !reel.draft.isEmpty, isNear: store.isHintNear, clue: round.clue, guesses: round.guesses.count)) { old, new in react(old, new) }
        .task(id: ThinkKey(clue: round.clue, isActive: store.state.isClueActive)) { await think() }
        .onDisappear { model.isScrolling = false }
    }

    private var clue: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Film \(reel.index + 1) of 7\(typeSize.isAccessibilitySize ? "\n" : "  ·  ")Clue \(round.clue) of 5")
                    .frillionFont(.counterLabel)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(FrillionTheme.agedBrass)
                    .accessibilityLabel("Film \(reel.index + 1) of 7, clue \(round.clue) of 5")
                Text(pack.clues[round.clue - 1])
                    .frillionFont(.question)
                    .foregroundStyle(FrillionTheme.ivory)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(round.clue)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .modifier(active: Unresolved(amount: 1), identity: Unresolved(amount: 0)), removal: .opacity))
            }
            .id("clue")
            .animation(.easeOut(duration: 0.55), value: round.clue)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in model.place { $0.clue = rect } }

            if reel.isHintShown {
                FrillionHint(text: pack.hints[round.clue - 1])
                    .id("hint")
            }
            if round.clue > 1 { evidence }
        }
    }

    /// Everything already seen for this film stays one tap away.
    private var evidence: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.25)) { showsEvidence.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(showsEvidence ? "Hide earlier clues" : round.clue == 2 ? "1 earlier clue" : "\(round.clue - 1) earlier clues")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(showsEvidence ? 180 : 0))
                }
                .frillionFont(.secondary)
                .foregroundStyle(FrillionTheme.mutedText)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showsEvidence {
                ForEach(1..<round.clue, id: \.self) { n in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(n). \(pack.clues[n - 1])")
                            .frillionFont(.hint)
                            .foregroundStyle(FrillionTheme.ivory.opacity(0.78))
                        if round.hints.contains(n) {
                            Text("Hint: \(pack.hints[n - 1])").frillionFont(.secondary).foregroundStyle(FrillionTheme.dustHighlight.opacity(0.85))
                        }
                        ForEach(round.guesses.filter { $0.clue == n }, id: \.self) { guess in
                            Text("You said \(guess.text)").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 0) {
                // Flick stands on the title field.
                Color.clear
                    .frame(width: 60, height: isTyping ? 44 : 54)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                        model.place {
                            $0.flickPlay = CGPoint(x: rect.minX + 28, y: rect.maxY + 9)
                            $0.flickSize = isTyping ? 44 : 50
                        }
                    }
                status
                    .padding(.bottom, 4)
                    .padding(.trailing, typeSize.isAccessibilitySize ? 0 : 60)
            }
            field
            Button { store.send(.nextClueTapped) } label: {
                Text(reel.availableNext.map { "Next clue\(typeSize.isAccessibilitySize ? "\n" : "  ·  ")\($0) frames left" } ?? "Last clue")
                    .frillionFont(.secondary)
                    .foregroundStyle(FrillionTheme.ivory.opacity(reel.availableNext == nil ? 0.45 : 0.92))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(FrillionTheme.carbon.opacity(0.88)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(FrillionTheme.mutedText.opacity(0.28), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(reel.availableNext == nil)
            .accessibilityHint(reel.availableNext == nil ? "This is the fifth and last clue" : "Reveals another clue. This film will be worth fewer frames.")

            if !isTyping {
                Button { store.send(.skipFilmTapped) } label: {
                    Text("Skip this film")
                        .frillionFont(.secondary)
                        .foregroundStyle(FrillionTheme.mutedText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .confirmationDialog("Skip this film?", isPresented: Binding(get: { store.isConfirmingSkip }, set: { if !$0, store.isConfirmingSkip { store.send(.skipFilmCancelled) } }), titleVisibility: .visible) {
                    Button("Skip for 0 frames", role: .destructive) { store.send(.skipFilmConfirmed) }
                    Button("Keep playing", role: .cancel) { store.send(.skipFilmCancelled) }
                } message: {
                    Text("You'll see the answer and move on.")
                }
            }
        }
        .padding(.bottom, 8)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
            model.place { $0.controls = CGRect(x: rect.minX, y: rect.minY + 50, width: rect.width, height: max(rect.height - 50, 60)) }
        }
        // The clue and its hint grow all the way; the controls stop where they'd crowd them out.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder
    private var status: some View {
        let available = "\(reel.available) frames available"
        Group {
            if let notice = store.notice, notice != .nextClue {
                Text(notice.text).foregroundStyle(PerformanceTier.unexposed.textHighlight)
            } else {
                Text(available).foregroundStyle(FrillionTheme.dustHighlight)
            }
        }
        .frillionFont(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.2), value: store.notice)
        .onChange(of: store.notice) { _, notice in
            if let notice, notice != .nextClue { AccessibilityNotification.Announcement(notice.text).post() }
        }
    }

    private var field: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Film title")
                    .frillionFont(.counterLabel)
                    .foregroundStyle(FrillionTheme.mutedText)
                    .accessibilityHidden(true)
                TextField("", text: Binding(get: { reel.draft }, set: { store.send(.draftChanged($0)) }))
                    .frillionFont(.question)
                    .foregroundStyle(FrillionTheme.ivory)
                    .tint(FrillionTheme.champagne)
                    .focused($isTyping)
                    .submitLabel(.go)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.words)
                    .onSubmit(submit)
                    .accessibilityLabel("Film title")
                    .accessibilityIdentifier("frillion.title")
            }
            .padding(.leading, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
            Button(action: submit) {
                Text("Submit")
                    .frillionFont(.secondary)
                    .fixedSize()
                    .foregroundStyle(reel.draft.isEmpty ? FrillionTheme.mutedText : Color(hex: 0x17110A))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(reel.draft.isEmpty ? AnyShapeStyle(FrillionTheme.charcoal) : AnyShapeStyle(LinearGradient(colors: [FrillionTheme.champagne, Color(hex: 0xBFA36E)], startPoint: .top, endPoint: .bottom)))
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(6)
        }
        .frame(minHeight: 58)
        // The typed words travel with their box when the keyboard moves it.
        .geometryGroup()
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: 0x0C0C10).opacity(0.94)))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isTyping ? FrillionTheme.champagne.opacity(0.85) : FrillionTheme.agedBrass.opacity(0.5), lineWidth: 1)
        }
    }

    /// Return keeps the keyboard up after a miss, so the next guess can follow straight on.
    private func submit() {
        store.send(.submitTapped)
        if store.reel?.isRevealing == true { isTyping = false } else { isTyping = true }
    }

    // MARK: Flick

    private struct MoodKey: Equatable { var typing: Bool, isNear: Bool, clue: Int, guesses: Int }
    private struct ThinkKey: Equatable { var clue: Int, isActive: Bool }

    private func react(_ old: MoodKey, _ new: MoodKey) {
        let t = model.now
        if new.guesses > old.guesses {
            model.director.set(mood: .miss, at: t)
            Task {
                try? await Task.sleep(for: .seconds(1.9))
                if model.director.mood == .miss, model.director.mode == .play { model.director.set(mood: isTyping ? .typing : .idle, at: model.now) }
            }
        } else if new.isNear {
            model.director.set(mood: .focusing, at: t)
        } else if model.director.mood != .hinting || new.typing != old.typing {
            model.director.set(mood: new.typing ? .typing : .idle, at: t)
        }
    }

    /// One curious tilt after fifteen quiet seconds on a clue.
    private func think() async {
        guard store.state.isClueActive, !reel.isHintShown else { return }
        let wait = 15 - store.clock.elapsed(at: CACurrentMediaTime())
        guard wait > 0 else { return }
        try? await Task.sleep(for: .seconds(wait))
        guard !Task.isCancelled, model.director.mood == .idle else { return }
        model.director.set(mood: .thinking, at: model.now)
        try? await Task.sleep(for: .seconds(2.2))
        if model.director.mood == .thinking { model.director.set(mood: .idle, at: model.now) }
    }
}

/// The stage's own easing for a changed layout, so type and film move as one.
private struct StageEase: CustomAnimation {
    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time < StageDirector.layoutDuration else { return nil }
        return value.scaled(by: 1 - pow(1 - time / StageDirector.layoutDuration, 3))
    }
}

/// Text arriving soft and pale, then sharpening.
private struct Unresolved: ViewModifier {
    var amount: Double

    func body(content: Content) -> some View {
        content.opacity(1 - amount).blur(radius: amount * 5)
    }
}

/// The free hint's words, developing on the piece of film Flick lights below the clue.
struct FrillionHint: View {
    var text: String
    /// Seconds since the hint began, when something other than the game is driving it.
    var time: Double?

    @Environment(StageModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDeveloping = true
    @State private var textHeight: CGFloat = 0

    var body: some View {
        TimelineView(.animation(paused: !isDeveloping)) { _ in
            let amount = developed
            Text(text)
                .frillionFont(.hint)
                .foregroundStyle(FrillionTheme.champagne)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(amount)
                .blur(radius: (1 - amount) * 4)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
        // Clear of the perforations along both edges of the film, which grow with it.
        .padding(.vertical, max(25, textHeight * 0.30))
        .padding(.horizontal, 16)
        .frame(minHeight: 78)
        .background {
            // Without the scene, the hint still has a surface of its own.
            if model.hasFailed { RoundedRectangle(cornerRadius: 6).fill(FrillionTheme.photoBrown) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in model.place { $0.hint = rect } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Free hint: \(text)")
        .task {
            if let start = model.director.hintStart, model.now - start < 0.5 { AccessibilityNotification.Announcement("Free hint: \(text)").post() }
            try? await Task.sleep(for: .seconds(3.4))
            isDeveloping = false
        }
    }

    private var developed: Double {
        guard time != nil || isDeveloping else { return 1 }
        guard let since = time ?? model.director.hintStart.map({ model.now - $0 }) else { return 0 }
        let begin = reduceMotion ? 0.1 : 1.55, length = reduceMotion ? 0.3 : 1.3
        let x = min(max((since - begin) / length, 0), 1)
        return x * x * (3 - 2 * x)
    }
}

// MARK: - The answer

private struct FrillionResultView: View {
    let store: StoreOf<FrillionFeature>
    var reel: DailyReel
    var round: DailyReel.Round
    var pack: CluePack

    @Environment(StageModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isFocused: Bool
    @State private var showsFilm = false

    var body: some View {
        let tier = round.tier
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 74)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                            model.place { $0.flickResult = CGPoint(x: rect.midX - 12, y: rect.maxY - 6) }
                        }
                    answer(tier)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in model.place { $0.award = rect } }
                }
                .padding(.top, model.director.layout.size.height < 720 ? 6 : 26)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, phase in model.isScrolling = phase != .idle }
            Button { store.send(.continueTapped) } label: { Text(reel.isOnLastFilm ? "See your reel" : "Continue") }
                .buttonStyle(FrillionPrimaryButtonStyle())
                .opacity(model.isMoving ? 0 : 1)
                .disabled(model.isMoving)
                .animation(.easeOut(duration: 0.35), value: model.isMoving)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in model.place { $0.pictureFloor = rect.minY - 8 } }
                .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
        .contentShape(Rectangle())
        .onTapGesture { model.finishMovement() }
        .task {
            try? await Task.sleep(for: .seconds(0.6))
            isFocused = true
        }
    }

    private func answer(_ tier: PerformanceTier) -> some View {
        VStack(spacing: 0) {
            AwardLettering(tier: tier)
            Group {
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, tier.stops[2], .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 150, height: 1)
                    .padding(.vertical, 16)
                Text(verbatim: "\(pack.title)")
                    .frillionFont(.answerTitle)
                    .foregroundStyle(FrillionTheme.ivory)
                    .multilineTextAlignment(.center)
                Text(verbatim: "\(pack.year)")
                    .frillionFont(.hint)
                    .foregroundStyle(FrillionTheme.mutedText)
                    .padding(.top, 4)
                Text(tier == .unexposed ? "0 FRAMES" : "+\(tier.frames) FRAMES")
                    .frillionFont(.counter)
                    .foregroundStyle(tier.textHighlight)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.top, 18)
                Text(line(tier))
                    .frillionFont(.hint)
                    .foregroundStyle(FrillionTheme.ivory.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
            .opacity(showsFilm ? 1 : 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 8)
        .onAppear {
            // Flick crosses here on his way up, so the film waits for him to land.
            withAnimation(model.isMoving && !reduceMotion ? .easeOut(duration: 0.35).delay(0.55) : nil) { showsFilm = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tier.title.capitalized). \(pack.title), \(String(pack.year)). \(tier.frames) frames. \(line(tier))")
        .accessibilityFocused($isFocused)
    }

    private func line(_ tier: PerformanceTier) -> String { round.isSkipped ? reel.skippedLine : tier.line }
}

/// The award's name, each developing in its own way and all on the film's clock.
struct AwardLettering: View {
    var tier: PerformanceTier
    /// Seconds into the award, when something other than the game is driving it.
    var time: Double?

    @Environment(StageModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lines: [String] { tier == .oneInAFrillion ? ["ONE IN A", "FRILLION"] : tier == .cinemaClassic ? ["CINEMA", "CLASSIC"] : [tier.title] }

    var body: some View {
        TimelineView(.animation(paused: !model.isMoving)) { _ in
            let t = time ?? (model.isMoving ? model.now - (model.director.advance?.start ?? 0) : 100)
            VStack(spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    word(line, offset: i == 0 ? 0 : lines[0].count, t: t)
                }
            }
        }
        // Eleven wide letters: they grow with the reader's text size until a narrow phone is full.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func word(_ line: String, offset: Int, t: Double) -> some View {
        let letters = Array(line)
        return HStack(spacing: 0) {
            ForEach(Array(letters.enumerated()), id: \.offset) { i, letter in
                let p = develop(i + offset, of: letters.count, in: i, t: t)
                Text(String(letter))
                    .frillionFont(.tier)
                    .foregroundStyle(tier.letteringGradient)
                    .opacity(p)
                    .blur(radius: (1 - p) * blur)
                    .brightness(glint(i, of: letters.count, t: t))
            }
        }
        .padding(.leading, 4)
    }

    private var blur: Double { tier == .cinemaClassic ? 7 : tier == .oneInAFrillion ? 2 : 4 }

    /// How developed a letter is, 0...1.
    private func develop(_ n: Int, of count: Int, in i: Int, t: Double) -> Double {
        func ramp(_ a: Double, _ b: Double) -> Double { let x = min(max((t - a) / (b - a), 0), 1); return x * x * (3 - 2 * x) }
        if reduceMotion { return ramp(0, 0.35) }
        let centre = abs(Double(i) - Double(count - 1) / 2) / max(Double(count - 1) / 2, 1)
        switch tier {
        case .unexposed: return ramp(0.35, 1.1)
        case .shortFilm: return ramp(0.15, 0.55)
        // From the edges inward, like a print in the tray.
        case .featureFilm: return ramp(0.15 + (1 - centre) * 0.45, 0.60 + (1 - centre) * 0.45)
        // Sharp as the film locks.
        case .cinemaClassic: return ramp(0.25, 1.55)
        // Out from the centre.
        case .masterpiece: return ramp(0.30 + centre * 0.55, 0.75 + centre * 0.55)
        // Held for a breath, then a fast stagger.
        case .oneInAFrillion: return ramp(0.32 + Double(n) * 0.045, 0.50 + Double(n) * 0.045)
        }
    }

    /// One pass of light over the letters.
    private func glint(_ i: Int, of count: Int, t: Double) -> Double {
        guard !reduceMotion, tier.frames > 0, tier != .cinemaClassic else { return 0 }
        let begin = tier == .oneInAFrillion ? 1.0 : 0.7, x = (t - begin) / 0.7
        guard x > 0, x < 1 else { return 0 }
        let d = x * 1.4 - 0.2 - Double(i) / Double(max(count - 1, 1))
        return 0.38 * exp(-d * d * 26)
    }
}

// MARK: - The perfect reel

/// ONE IN A FRILLION: about five seconds, skippable, once.
struct FrillionFinaleView: View {
    var showsSkip = true
    var finish: () -> Void

    @Environment(StageModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let length = 5.6

    var body: some View {
        TimelineView(.animation) { _ in
            let t = model.now - (model.director.finaleStart ?? model.now)
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: finish) {
                        Text("Skip").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText).frame(minWidth: 60, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(showsSkip ? 1 : 0)
                }
                VStack(spacing: 2) {
                    line("One in a", 0, t)
                    line("Frillion", 8, t)
                }
                .padding(.top, 8)
                // Every word stays above the reel, clear of the ribbon that runs off the bottom.
                Text("700 / 700")
                    .frillionFont(.tier)
                    .foregroundStyle(FrillionTheme.ivory)
                    .padding(.top, 14)
                    .opacity(ramp(t, 2.6, 3.2))
                Text("Seven films. Seven perfect answers.")
                    .frillionFont(.hint)
                    .foregroundStyle(FrillionTheme.champagne.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
                    .opacity(ramp(t, 3.0, 3.6))
                Color.clear
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                        model.place {
                            $0.heroRadius = min(rect.width * 0.36, rect.height * 0.30)
                            $0.hero = CGPoint(x: rect.midX - 14, y: rect.minY + rect.height * 0.46)
                        }
                    }
            }
            .padding(.horizontal, 24)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .task {
            AccessibilityNotification.Announcement("One in a Frillion. 700 of 700. Seven films. Seven perfect answers.").post()
            try? await Task.sleep(for: .seconds(Self.length))
            if !Task.isCancelled { finish() }
        }
    }

    private func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let start = reduceMotion ? 0.1 : a, end = reduceMotion ? 0.5 : b, x = min(max((t - start) / (end - start), 0), 1)
        return x * x * (3 - 2 * x)
    }

    private func line(_ text: String, _ offset: Int, _ t: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { i, letter in
                Text(String(letter))
                    .frillionFont(.tier)
                    .foregroundStyle(PerformanceTier.oneInAFrillion.letteringGradient)
                    .opacity(ramp(t, 1.7 + Double(i + offset) * 0.05, 1.95 + Double(i + offset) * 0.05))
            }
        }
        .padding(.leading, 4)
    }
}
