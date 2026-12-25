import Foundation

/// One day's seven films and exactly where the player is in them. The whole value is saved after
/// every change, so a relaunch, a crash or midnight resumes on the same clue with the same typing.
struct DailyReel: Codable, Equatable, Identifiable, Sendable {
    struct Guess: Codable, Equatable, Hashable, Sendable {
        var text: String
        var clue: Int
    }

    struct Round: Codable, Equatable, Identifiable, Sendable {
        var movieID: Int
        /// The clue being played, 1...5.
        var clue = 1
        var guesses: [Guess] = []
        /// Clues whose free hint appeared.
        var hints: [Int] = []
        var solvedOn: Int?
        var isSkipped = false
        var isResolved = false

        var id: Int { movieID }
        var tier: PerformanceTier { .forClue(isResolved ? solvedOn : nil) }
        var points: Int { isResolved ? tier.frames : 0 }
    }

    enum Outcome: Equatable {
        case solved(PerformanceTier)
        case wrong
        /// A wrong fifth guess.
        case failed
        case empty, unclear, repeated
        /// The film was already resolved (a double tap).
        case ignored
    }

    /// The local day, "2026-12-21". Frozen when the reel is made.
    let id: String
    let profileID: String
    let number: Int
    let packVersion: Int
    var rounds: [Round]
    var index = 0
    var draft = ""
    /// Active seconds spent on the current clue, for the free hint.
    var clueSeconds: Double = 0
    var startedAt: Date?
    var completedAt: Date?

    var isOnLastFilm: Bool { index == rounds.count - 1 }
    /// Under the answer of a skipped film.
    var skippedLine: String { isOnLastFilm ? "Skipped. That was the last picture." : "Skipped. On to the next picture." }

    init(id: String, profileID: String, number: Int, packVersion: Int, movieIDs: [Int]) {
        self.id = id
        self.profileID = profileID
        self.number = number
        self.packVersion = packVersion
        rounds = movieIDs.map { Round(movieID: $0) }
    }

    static let maximum = 700

    var current: Round? { rounds.indices.contains(index) ? rounds[index] : nil }
    var score: Int { rounds.reduce(0) { $0 + $1.points } }
    var solved: Int { rounds.filter { $0.solvedOn != nil }.count }
    var isComplete: Bool { completedAt != nil }
    var isPerfect: Bool { isComplete && !rounds.isEmpty && score == rounds.count * 100 }
    /// The answer is showing, waiting for Continue.
    var isRevealing: Bool { !isComplete && current?.isResolved == true }
    var hasStarted: Bool { startedAt != nil || index > 0 || current.map { $0.isResolved || !$0.guesses.isEmpty || $0.clue > 1 } == true }
    var isHintShown: Bool { current.map { $0.hints.contains($0.clue) } ?? false }

    /// Points the current clue is worth.
    var available: Int { current.map { $0.isResolved ? 0 : PerformanceTier.forClue($0.clue).frames } ?? 0 }
    /// Points left after asking for the next clue; nil on the last one.
    var availableNext: Int? { current.flatMap { $0.isResolved || $0.clue >= 5 ? nil : PerformanceTier.forClue($0.clue + 1).frames } }

    /// Judges a guess and applies its result, once.
    mutating func submit(_ text: String, pack: CluePack, known: [CluePack], now: Date) -> Outcome {
        guard !isComplete, var round = current, !round.isResolved, pack.id == round.movieID else { return .ignored }
        let typed = AnswerMatcher.key(text)
        if !typed.isEmpty, round.guesses.contains(where: { AnswerMatcher.key($0.text) == typed }) { return .repeated }
        let verdict = AnswerMatcher.judge(text, pack: pack, known: known)
        switch verdict {
        case .empty: return .empty
        case .unclear: return .unclear
        case .correct, .wrong: break
        }
        if startedAt == nil { startedAt = now }
        round.guesses.append(Guess(text: text.trimmingCharacters(in: .whitespacesAndNewlines), clue: round.clue))
        draft = ""
        defer { rounds[index] = round }
        if verdict == .correct {
            round.solvedOn = round.clue
            round.isResolved = true
            clueSeconds = 0
            return .solved(.forClue(round.clue))
        }
        clueSeconds = 0
        if round.clue >= 5 {
            round.isResolved = true
            return .failed
        }
        round.clue += 1
        return .wrong
    }

    /// Trades points for the next clue. Does nothing on the last clue or a resolved film.
    mutating func revealNextClue() {
        guard !isComplete, let round = current, !round.isResolved, round.clue < 5 else { return }
        rounds[index].clue += 1
        clueSeconds = 0
    }

    mutating func skip() {
        guard !isComplete, let round = current, !round.isResolved else { return }
        rounds[index].isResolved = true
        rounds[index].isSkipped = true
        clueSeconds = 0
        draft = ""
    }

    /// Moves on from a resolved film; the last one completes the reel.
    mutating func advance(now: Date) {
        guard isRevealing else { return }
        draft = ""
        clueSeconds = 0
        if index + 1 < rounds.count { index += 1 } else { completedAt = now }
    }

    /// Shows the clue's free hint. False if it's already there.
    mutating func showHint() -> Bool {
        guard !isComplete, let round = current, !round.isResolved, !round.hints.contains(round.clue) else { return false }
        rounds[index].hints.append(round.clue)
        return true
    }
}

/// Counts only the time a clue is really being played. Times are monotonic seconds, so changing
/// the device's clock can't summon a hint.
struct ActiveClock: Equatable, Sendable {
    static let focusAt = 25.0
    static let hintAt = 30.0

    private(set) var banked: Double
    private(set) var runningSince: Double?

    init(banked: Double = 0) { self.banked = banked }

    var isRunning: Bool { runningSince != nil }

    func elapsed(at t: Double) -> Double { banked + (runningSince.map { max(0, t - $0) } ?? 0) }

    mutating func resume(at t: Double) {
        guard runningSince == nil else { return }
        runningSince = t
    }

    mutating func pause(at t: Double) {
        banked = elapsed(at: t)
        runningSince = nil
    }

    /// Back to zero for a new clue, still running if it was.
    mutating func restart(at t: Double) {
        banked = 0
        if runningSince != nil { runningSince = t }
    }

    func isHintDue(at t: Double) -> Bool { elapsed(at: t) >= Self.hintAt }
    func untilFocus(at t: Double) -> Double? { isRunning ? max(0, Self.focusAt - elapsed(at: t)) : nil }
    func untilHint(at t: Double) -> Double? { isRunning ? max(0, Self.hintAt - elapsed(at: t)) : nil }
}

/// Every reel a profile has played.
struct FrillionArchive: Codable, Equatable, Sendable {
    private(set) var reels: [DailyReel] = []
    /// Days whose 700 finale has played, so it's recorded once even if skipped.
    var finales: [String] = []

    struct Statistics: Equatable, Sendable {
        var currentStreak = 0
        var longestStreak = 0
        /// nil until a reel is finished.
        var best: Int?
        var average = 0
        var firstClueRate = 0.0
        var perfectReels = 0
        var played = 0
    }

    var completed: [DailyReel] { reels.filter(\.isComplete).sorted { $0.id > $1.id } }

    /// Films per day, for avoiding repeats.
    var history: [String: [Int]] { Dictionary(reels.map { ($0.id, $0.rounds.map(\.movieID)) }) { a, _ in a } }

    func reel(_ day: String) -> DailyReel? { reels.first { $0.id == day } }

    /// Saves a reel over its earlier state. A completed one is never replaced by anything less.
    mutating func store(_ reel: DailyReel) {
        guard let i = reels.firstIndex(where: { $0.id == reel.id }) else { reels.append(reel); return }
        if reels[i].isComplete, !reel.isComplete { return }
        reels[i] = reel
    }

    /// The reel to play or show today: a started, unfinished one first (even from yesterday), then
    /// today's. nil when today's hasn't been made yet.
    func open(today: String) -> DailyReel? {
        if let unfinished = reels.filter({ !$0.isComplete && $0.hasStarted }).max(by: { $0.id < $1.id }) { return unfinished }
        return reel(today)
    }

    func statistics(today: String) -> Statistics {
        let done = completed
        guard !done.isEmpty else { return Statistics() }
        var s = Statistics()
        let days = done.compactMap { FrillionCalendar.ordinal($0.id) }.sorted()
        var run = 0, previous: Int?
        for d in days {
            run = previous.map { d == $0 + 1 } == true ? run + 1 : 1
            s.longestStreak = max(s.longestStreak, run)
            previous = d
        }
        if let last = days.last, let now = FrillionCalendar.ordinal(today), now - last <= 1 { s.currentStreak = run }
        s.best = done.map(\.score).max()
        s.average = done.map(\.score).reduce(0, +) / done.count
        let films = done.flatMap(\.rounds)
        s.firstClueRate = Double(films.filter { $0.solvedOn == 1 }.count) / Double(max(films.count, 1))
        s.perfectReels = done.filter(\.isPerfect).count
        s.played = done.count
        return s
    }
}

/// The compact text that goes with a shared reel: score and seven frames, no films.
enum ShareText {
    static let glyphs: Set<Character> = ["█", "▓", "▒", "░", "▁", "·"]

    static func glyph(_ tier: PerformanceTier) -> Character {
        switch tier {
        case .oneInAFrillion: "█"
        case .masterpiece: "▓"
        case .cinemaClassic: "▒"
        case .featureFilm: "░"
        case .shortFilm: "▁"
        case .unexposed: "·"
        }
    }

    static func make(_ reel: DailyReel) -> String {
        let frames = reel.rounds.map { String(glyph($0.tier)) }.joined(separator: " ")
        return "FRILLION DAILY  Reel \(String(format: "%03d", reel.number))\n\(reel.score) / \(DailyReel.maximum) frames\n\(frames)"
    }
}
