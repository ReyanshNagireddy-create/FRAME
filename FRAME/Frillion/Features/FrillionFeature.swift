import ComposableArchitecture
import Foundation

/// How much of the scene FRILLION draws.
enum FrillionGraphicsMode: String, CaseIterable, Codable, Sendable {
    case full, balanced, minimal

    var title: String {
        switch self {
        case .full: "Full"
        case .balanced: "Balanced"
        case .minimal: "Minimal"
        }
    }

    /// Multiplier on particle counts and background machinery.
    var particleScale: Double {
        switch self {
        case .full: 1
        case .balanced: 0.6
        case .minimal: 0.3
        }
    }

    /// The most pixels per point worth drawing the scene at. Text is always at full resolution.
    var resolution: Double {
        switch self {
        case .full: 2.5
        case .balanced: 2
        case .minimal: 1.5
        }
    }

    /// The mode actually used: Low Power Mode eases Full to Balanced.
    static func resolved(_ chosen: FrillionGraphicsMode, lowPower: Bool) -> FrillionGraphicsMode {
        lowPower && chosen == .full ? .balanced : chosen
    }
}

/// The Frillion tab: the day's opening, the landing, seven films, and the finished reel.
@Reducer
struct FrillionFeature {
    @ObservableState
    struct State: Equatable {
        enum Phase: Equatable {
            case starting, opening, landing, playing
            /// A perfect reel's finale, before its report.
            case finale
            /// A finished reel, by day.
            case report(String)
        }

        enum Sheet: String, Identifiable { case howToPlay, archive, settings, pause; var id: String { rawValue } }

        /// Feedback that isn't an answer: costs nothing, clears on the next change.
        enum Notice: Equatable {
            case wrong(String, now: Int), empty, unclear, repeated, nextClue

            var text: String {
                switch self {
                case let .wrong(guess, points): "Not \(guess). \(points) frames left."
                case .empty: "Type a film title first."
                case .unclear: "Which one? Type the full title. No frames lost."
                case .repeated: "You already tried that. No frames lost."
                case .nextClue: "Next clue."
                }
            }
        }

        var phase: Phase = .starting
        var today = Date()
        var dayID = ""
        var reelNumber = 1
        /// The reel being played or shown on the landing.
        var reel: DailyReel?
        var notice: Notice?
        /// Flick leans in: five seconds to the free hint.
        var isHintNear = false
        var isConfirmingSkip = false
        var sheet: Sheet?
        /// The round open in the report's review.
        var review: DailyReel.Round?
        var clock = ActiveClock()
        /// The tab is on screen and the app is in front.
        var isActive = false
        var path = StackState<CatalogPath.State>()
        @Presents var trailerPlayer: TrailerPlayerFeature.State?
        var isTrailerMissing = false

        @Shared var archive: FrillionArchive
        @SharedReader(.currentAccount) var account: Account?
        @SharedReader(.favorites) var favorites: IdentifiedArrayOf<SavedTitle>
        @SharedReader(.ratings) var ratings: IdentifiedArrayOf<PersonalRating>
        @SharedReader(.tasteProfile) var tasteProfile: TasteProfile
        @Shared(.watchlist) var watchlist: IdentifiedArrayOf<SavedTitle>
        @Shared(.appStorage("frillionLastOpening")) var lastOpening: Date?
        @Shared(.appStorage("frillionGraphics")) var graphics: FrillionGraphicsMode = .full
        @Shared(.appStorage("frillionSound")) var soundOn = true
        @Shared(.appStorage("frillionHaptics")) var hapticsOn = true

        /// Whose archive is loaded.
        var archiveOwner: String

        init() {
            @SharedReader(.currentAccount) var account: Account?
            let owner = account?.id ?? "guest"
            archiveOwner = owner
            _archive = Shared(wrappedValue: FrillionArchive(), .frillionArchive(owner))
        }

        /// Points at the current profile's reels.
        mutating func openArchive() {
            let owner = profileID
            guard archiveOwner != owner else { return }
            archiveOwner = owner
            let theirs = Shared(wrappedValue: FrillionArchive(), .frillionArchive(owner))
            $archive = theirs
        }

        /// The last day this profile finished, for the tab's waiting dot.
        var completedOn: Date? {
            @SharedReader(.frillionArchive(profileID)) var current = FrillionArchive()
            return (archiveOwner == profileID ? archive : current).completed.first.flatMap { FrillionCalendar.date($0.id, calendar: .current) }
        }

        var profileID: String { account?.id ?? "guest" }

        /// The tab bar steps aside for the curtains and the game.
        var isImmersive: Bool {
            switch phase {
            case .opening, .playing, .finale: true
            case .starting, .landing, .report: !path.isEmpty
            }
        }

        var statistics: FrillionArchive.Statistics { archive.statistics(today: dayID) }

        /// The hint clock runs only while a clue is really in play.
        var isClueActive: Bool {
            isActive && phase == .playing && sheet == nil && !isConfirmingSkip && path.isEmpty && trailerPlayer == nil && reel?.isRevealing == false && reel?.isComplete == false
        }

        func isSaved(_ movieID: Int) -> Bool { watchlist[id: .tmdb(.movie, movieID)] != nil }
    }

    /// The exact clue a timer was started for; anything stale is ignored.
    struct ClueID: Hashable, Sendable {
        var reel: String
        var film: Int
        var clue: Int
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case activeChanged(Bool)
        case openingFinished
        case skipOpeningTapped
        case replayOpeningTapped
        case playTapped
        case exitTapped
        case draftChanged(String)
        case submitTapped
        case nextClueTapped
        case skipFilmTapped
        case skipFilmConfirmed
        case skipFilmCancelled
        case continueTapped
        case finaleFinished
        case reportTapped(String)
        case reportClosed
        case sheetChanged(State.Sheet?)
        case reviewChanged(DailyReel.Round?)
        case hintNear(ClueID)
        case hintDue(ClueID)
        case saveTapped(CluePack)
        case movieTapped(CluePack)
        case trailerTapped(CluePack)
        case trailersLoaded(CluePack, [Trailer])
        case trailerPlayer(PresentationAction<TrailerPlayerFeature.Action>)
        case path(StackActionOf<CatalogPath>)
    }

    private enum CancelID { case hint }

    @Dependency(\.date.now) var now
    @Dependency(\.calendar) var calendar
    @Dependency(\.continuousClock) var clock
    @Dependency(\.monotonicTime) var time
    @Dependency(\.cluePacks) var cluePacks
    @Dependency(\.trailerClient) var trailerClient
    @Dependency(\.librarySync) var librarySync

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding: return .none

            case let .activeChanged(isActive):
                state.isActive = isActive
                if isActive { prepare(&state) }
                return syncHintClock(&state)

            case .openingFinished, .skipOpeningTapped:
                guard state.phase == .opening else { return .none }
                state.phase = .landing
                let shown = now
                state.$lastOpening.withLock { $0 = shown }
                return .none

            case .replayOpeningTapped:
                state.sheet = nil
                state.phase = .opening
                return .none

            case .playTapped:
                guard state.phase == .landing, let reel = state.reel else { return .none }
                if reel.isComplete {
                    state.phase = .report(reel.id)
                    return .none
                }
                state.phase = .playing
                state.clock = ActiveClock(banked: reel.clueSeconds)
                state.notice = nil
                return syncHintClock(&state)

            case .exitTapped:
                guard state.phase == .playing else { return .none }
                state.sheet = nil
                bank(&state)
                state.phase = .landing
                return syncHintClock(&state)

            case let .draftChanged(text):
                guard state.reel?.isRevealing == false else { return .none }
                state.reel?.draft = String(text.prefix(80))
                if !text.isEmpty { state.notice = nil }
                save(&state)
                return .none

            case .submitTapped:
                guard state.phase == .playing, var reel = state.reel, let round = reel.current, let pack = cluePacks.library().pack(round.movieID) else { return .none }
                let typed = reel.draft.trimmingCharacters(in: .whitespacesAndNewlines)
                let outcome = reel.submit(reel.draft, pack: pack, known: cluePacks.library().packs, now: now)
                switch outcome {
                case .ignored: return .none
                case .empty: state.notice = .empty
                case .unclear: state.notice = .unclear
                case .repeated: state.notice = .repeated
                case .wrong: state.notice = .wrong(typed, now: reel.available)
                case .failed, .solved: state.notice = nil
                }
                state.reel = reel
                // The result is saved before anything moves on screen.
                save(&state)
                guard outcome != .empty, outcome != .unclear, outcome != .repeated else { return .none }
                return clueChanged(&state)

            case .nextClueTapped:
                guard state.phase == .playing, state.reel?.availableNext != nil else { return .none }
                if state.reel?.startedAt == nil { state.reel?.startedAt = now }
                state.reel?.revealNextClue()
                state.notice = .nextClue
                save(&state)
                return clueChanged(&state)

            case .skipFilmTapped:
                guard state.phase == .playing, state.reel?.isRevealing == false else { return .none }
                state.isConfirmingSkip = true
                return syncHintClock(&state)

            case .skipFilmCancelled:
                state.isConfirmingSkip = false
                return syncHintClock(&state)

            case .skipFilmConfirmed:
                state.isConfirmingSkip = false
                guard state.phase == .playing, state.reel?.isRevealing == false else { return .none }
                if state.reel?.startedAt == nil { state.reel?.startedAt = now }
                state.reel?.skip()
                state.notice = nil
                save(&state)
                return clueChanged(&state)

            case .continueTapped:
                guard state.phase == .playing, state.reel?.isRevealing == true else { return .none }
                state.reel?.advance(now: now)
                state.notice = nil
                save(&state)
                guard let reel = state.reel, reel.isComplete else { return clueChanged(&state) }
                if reel.isPerfect, !state.archive.finales.contains(reel.id) {
                    // Recorded now, so skipping the finale still counts it once.
                    state.$archive.withLock { $0.finales.append(reel.id) }
                    state.phase = .finale
                } else {
                    state.phase = .report(reel.id)
                }
                return syncHintClock(&state)

            case .finaleFinished:
                guard state.phase == .finale, let reel = state.reel else { return .none }
                state.phase = .report(reel.id)
                return .none

            case let .reportTapped(day):
                state.sheet = nil
                guard state.archive.reel(day)?.isComplete == true else { return .none }
                state.phase = .report(day)
                return .none

            case .reportClosed:
                guard case .report = state.phase else { return .none }
                state.phase = .landing
                // Yesterday's reel finished after midnight: today's is ready now.
                prepare(&state)
                return .none

            case let .sheetChanged(sheet):
                state.sheet = sheet
                return syncHintClock(&state)

            case let .reviewChanged(round):
                state.review = round
                state.isTrailerMissing = false
                return .none

            case let .hintNear(id):
                guard id == clueID(state), state.isClueActive else { return .none }
                state.isHintNear = true
                return .none

            case let .hintDue(id):
                // A submit that landed first has already changed the clue, and this is stale.
                guard id == clueID(state), state.isClueActive, state.reel?.showHint() == true else { return .none }
                state.isHintNear = false
                state.notice = nil
                save(&state)
                return .none

            case let .saveTapped(pack):
                let title = pack.asTitle, added = state.$watchlist.toggle(title, now: now), when = now
                return .run { [librarySync] _ in await librarySync.record(.watchlist(title.id, added: added, at: when)) }

            case let .movieTapped(pack):
                state.review = nil
                state.path.append(.title(pack.asTitle))
                return .none

            case let .trailerTapped(pack):
                state.isTrailerMissing = false
                return .run { [trailerClient] send in
                    await send(.trailersLoaded(pack, (try? await trailerClient.trailers(.tmdb(.movie, pack.id))) ?? []))
                }

            case let .trailersLoaded(pack, trailers):
                guard let first = TrailerRanking.ordered(trailers).first else {
                    state.isTrailerMissing = true
                    return .none
                }
                state.review = nil
                state.trailerPlayer = .init(filmName: pack.title, trailers: TrailerRanking.ordered(trailers), selectedID: first.id)
                return .none

            case .trailerPlayer: return .none
            case .path: return .none
            }
        }
        .forEach(\.path, action: \.path) { CatalogPath() }
        .ifLet(\.$trailerPlayer, action: \.trailerPlayer) { TrailerPlayerFeature() }
    }

    // MARK: The day

    /// Opens the right profile's archive and the right reel, making today's if it's new. An
    /// unfinished reel is kept exactly as it was, whatever has changed since.
    private func prepare(_ state: inout State) {
        state.openArchive()
        state.today = now
        state.dayID = FrillionCalendar.dayID(now, calendar: calendar)
        if state.phase == .starting {
            state.phase = FrillionCalendar.shouldPlayOpening(lastShown: state.lastOpening, now: now, calendar: calendar) ? .opening : .landing
        }
        let sameProfile = state.reel?.profileID == state.profileID
        // Never swap the reel out from under a game, its finale or a report.
        if sameProfile {
            switch state.phase {
            case .playing, .finale, .report: return
            case .starting, .opening, .landing: break
            }
        } else if state.phase == .playing || state.phase == .finale { state.phase = .landing }
        if let open = state.archive.open(today: state.dayID) {
            state.reel = open
        } else {
            let library = cluePacks.library()
            let taste = ReelTaste(favorites: state.favorites, watchlist: state.watchlist, ratings: state.ratings, profile: state.tasteProfile)
            let films = ReelBuilder.films(day: state.dayID, profileID: state.profileID, library: library.packs, taste: taste, history: state.archive.history)
            guard films.count == ReelBuilder.count else { state.reel = nil; return }
            let reel = DailyReel(id: state.dayID, profileID: state.profileID, number: FrillionCalendar.reelNumber(on: now, calendar: calendar), packVersion: library.version, movieIDs: films)
            state.reel = reel
            save(&state)
        }
        state.reelNumber = state.reel?.number ?? FrillionCalendar.reelNumber(on: now, calendar: calendar)
    }

    private func save(_ state: inout State) {
        guard let reel = state.reel else { return }
        state.$archive.withLock { $0.store(reel) }
    }

    /// Writes the seconds spent on this clue into the saved reel.
    private func bank(_ state: inout State) {
        guard let reel = state.reel, !reel.isComplete, !reel.isRevealing, !reel.isHintShown else { return }
        let seconds = state.clock.elapsed(at: time.now())
        state.reel?.clueSeconds = seconds
        save(&state)
    }

    // MARK: The free hint

    private func clueID(_ state: State) -> ClueID? {
        guard let reel = state.reel, let round = reel.current else { return nil }
        return ClueID(reel: reel.id, film: round.movieID, clue: round.clue)
    }

    private func clueChanged(_ state: inout State) -> Effect<Action> {
        state.isHintNear = false
        state.clock = ActiveClock()
        return syncHintClock(&state)
    }

    /// One timer, for the clue in play right now. Everything that starts, stops or changes a clue
    /// comes through here, which replaces any earlier timer.
    private func syncHintClock(_ state: inout State) -> Effect<Action> {
        let t = time.now()
        guard state.isClueActive, state.reel?.isHintShown == false, let id = clueID(state) else {
            if state.clock.isRunning {
                state.clock.pause(at: t)
                bank(&state)
            }
            return .cancel(id: CancelID.hint)
        }
        state.clock.resume(at: t)
        guard let focus = state.clock.untilFocus(at: t), let hint = state.clock.untilHint(at: t) else { return .none }
        return .run { [clock] send in
            try await clock.sleep(for: .seconds(focus))
            await send(.hintNear(id))
            try await clock.sleep(for: .seconds(hint - focus))
            await send(.hintDue(id))
        }
        .cancellable(id: CancelID.hint, cancelInFlight: true)
    }
}

extension CluePack {
    /// The film as the rest of FRAME knows it, for its page and the watchlist.
    var asTitle: Title {
        let image = poster.flatMap { p in
            URL(string: "https://image.tmdb.org/t/p/w342\(p)").flatMap { small in posterURL.map { RemoteImage(small: small, large: $0) } }
        }
        var title = Title(id: .tmdb(.movie, id), name: title, artwork: .generated(seed: "\(id)", poster: image))
        title.year = year
        return title
    }
}
