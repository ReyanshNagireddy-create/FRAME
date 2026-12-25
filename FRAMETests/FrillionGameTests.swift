import XCTest
@testable import FRAME

/// FRILLION's rules: scoring, answers, the free hint, the daily reel and its history.
final class FrillionGameTests: XCTestCase {
    static func pack(_ id: Int, _ title: String, year: Int = 2000, aliases: [String] = [], series: String? = nil, reach: Int = 3, language: String = "en", director: [String] = ["D\(0)"], cast: [String] = ["C"], genres: [String] = ["Drama"]) -> CluePack {
        CluePack(id: id, title: title, year: year, aliases: aliases, clues: (1...5).map { "Clue \($0) of film number \(id)" }, hints: (1...5).map { "Small fact \($0) about \(id)" },
                 director: director, cast: cast, genres: genres, language: language, series: series, reach: reach, poster: nil)
    }

    private let packs = (1...7).map { pack($0, "Film \(["One", "Two", "Three", "Four", "Five", "Six", "Seven"][$0 - 1])") }

    private func reel(_ day: String = "2026-12-21") -> DailyReel {
        DailyReel(id: day, profileID: "p", number: 3, packVersion: 1, movieIDs: packs.map(\.id))
    }

    /// Plays the current film to a score: 0 fails all five clues.
    private func play(_ reel: inout DailyReel, points: Int) {
        let pack = packs[reel.index], now = Date(timeIntervalSince1970: 1)
        let clue = [100: 1, 85: 2, 65: 3, 40: 4, 20: 5][points]
        for n in 1..<(clue ?? 6) { _ = reel.submit("Wrong guess \(n)", pack: pack, known: packs, now: now) }
        if clue != nil { _ = reel.submit(pack.title, pack: pack, known: packs, now: now) }
        reel.advance(now: now)
    }

    func testSkippingTheLastFilmDoesNotPromiseAnother() {
        var reel = reel()
        XCTAssertEqual(reel.skippedLine, "Skipped. On to the next picture.")
        XCTAssertFalse(reel.isOnLastFilm)
        for _ in 1...6 { play(&reel, points: 100) }
        XCTAssertTrue(reel.isOnLastFilm)
        XCTAssertEqual(reel.skippedLine, "Skipped. That was the last picture.")
    }

    // MARK: Scoring

    func testAKnownSevenFilmSequenceTotals475() {
        var reel = reel()
        for points in [100, 85, 65, 0, 100, 40, 85] { play(&reel, points: points) }
        XCTAssertEqual(reel.score, 475)
        XCTAssertEqual(reel.rounds.map(\.points), [100, 85, 65, 0, 100, 40, 85])
        XCTAssertTrue(reel.isComplete)
        XCTAssertEqual(reel.solved, 6)
    }

    func testTheBoundsAreZeroAndSevenHundred() {
        var low = reel(), high = reel()
        for _ in 0..<7 { play(&low, points: 0); play(&high, points: 100) }
        XCTAssertEqual(low.score, 0)
        XCTAssertEqual(high.score, 700)
        XCTAssertTrue(high.isPerfect)
        XCTAssertFalse(low.isPerfect)
    }

    func testAWrongGuessAdvancesOneClueAndKeepsTheFilm() {
        var reel = reel()
        XCTAssertEqual(reel.submit("Something else", pack: packs[0], known: packs, now: .now), .wrong)
        XCTAssertEqual(reel.current?.clue, 2)
        XCTAssertEqual(reel.available, 85)
        XCTAssertEqual(reel.current?.guesses.map(\.text), ["Something else"], "Earlier evidence stays")
        reel.revealNextClue()
        XCTAssertEqual(reel.current?.clue, 3)
    }

    func testTheFifthWrongGuessResolvesTheFilmForNothing() {
        var reel = reel()
        for n in 1...4 { XCTAssertEqual(reel.submit("No \(n)", pack: packs[0], known: packs, now: .now), .wrong) }
        XCTAssertEqual(reel.submit("No 5", pack: packs[0], known: packs, now: .now), .failed)
        XCTAssertEqual(reel.current?.points, 0)
        XCTAssertTrue(reel.isRevealing)
        XCTAssertEqual(reel.index, 0, "Waits for Continue")
    }

    func testSkippingResolvesForNothing() {
        var reel = reel()
        reel.skip()
        XCTAssertTrue(reel.isRevealing)
        XCTAssertEqual(reel.current?.isSkipped, true)
        XCTAssertEqual(reel.score, 0)
    }

    func testADoubleTapNeverScoresOrAdvancesTwice() {
        var reel = reel()
        XCTAssertEqual(reel.submit("Film One", pack: packs[0], known: packs, now: .now), .solved(.oneInAFrillion))
        XCTAssertEqual(reel.submit("Film One", pack: packs[0], known: packs, now: .now), .ignored)
        reel.revealNextClue()
        reel.skip()
        XCTAssertEqual(reel.score, 100)
        reel.advance(now: .now)
        reel.advance(now: .now)
        XCTAssertEqual(reel.index, 1, "Continue needs a resolved film")
    }

    func testEmptyRepeatedAndUnclearGuessesCostNothing() {
        let dune = [Self.pack(1, "Dune: Part Two", series: "Dune"), Self.pack(2, "Dune", series: "Dune")]
        var reel = DailyReel(id: "2026-12-21", profileID: "p", number: 1, packVersion: 1, movieIDs: [1])
        XCTAssertEqual(reel.submit("  !? ", pack: dune[0], known: dune, now: .now), .empty)
        XCTAssertEqual(reel.submit("Dune", pack: dune[0], known: dune, now: .now), .unclear)
        XCTAssertEqual(reel.current?.clue, 1)
        XCTAssertEqual(reel.submit("Arrival", pack: dune[0], known: dune, now: .now), .wrong)
        XCTAssertEqual(reel.submit("arrival!", pack: dune[0], known: dune, now: .now), .repeated)
        XCTAssertEqual(reel.current?.clue, 2)
    }

    // MARK: Answers

    private func matches(_ guess: String, _ title: String, aliases: [String] = [], known: [CluePack] = []) -> Bool {
        AnswerMatcher.judge(guess, pack: Self.pack(1, title, aliases: aliases), known: known) == .correct
    }

    func testAnswersForgiveSpellingFurniture() {
        for guess in ["spiderman", "Spider Man", "SPIDER-MAN", " spider–man "] { XCTAssertTrue(matches(guess, "Spider-Man"), guess) }
        XCTAssertTrue(matches("amelie", "Amélie"))
        XCTAssertTrue(matches("dark knight", "The Dark Knight"))
        XCTAssertTrue(matches("oceans eleven", "Ocean's Eleven"))
        XCTAssertTrue(matches("lock stock & two smoking barrels", "Lock, Stock and Two Smoking Barrels"))
        XCTAssertTrue(matches("Le fabuleux destin d'Amelie Poulain", "Amélie", aliases: ["Le Fabuleux Destin d'Amélie Poulain"]))
        XCTAssertTrue(matches("interstelar", "Interstellar"), "One slip in a long title")
        XCTAssertFalse(matches("spider", "Spider-Man"))
    }

    func testSequelNumbersMatter() {
        XCTAssertTrue(matches("Dune part 2", "Dune: Part Two"))
        XCTAssertTrue(matches("dune part ii", "Dune: Part Two"))
        XCTAssertTrue(matches("The Godfather Part II", "The Godfather Part II"))
        XCTAssertTrue(matches("Rocky 4", "Rocky IV"))
        XCTAssertFalse(matches("Dune Part Two", "Dune"))
        XCTAssertFalse(matches("The Godfather", "The Godfather Part II"))
        XCTAssertFalse(matches("The Godfather Part III", "The Godfather Part II"))
        XCTAssertFalse(matches("Toy Story 2", "Toy Story 3"))
        XCTAssertFalse(matches("Aliens", "Alien"))
        XCTAssertTrue(matches("X", "X"))
        XCTAssertFalse(matches("10", "X"), "A title that is a letter isn't a number")
    }

    func testShortTitlesNeedToBeExact() {
        XCTAssertTrue(matches("up", "Up"))
        XCTAssertTrue(matches("IT", "It"))
        XCTAssertFalse(matches("us", "Up"))
        XCTAssertEqual(AnswerMatcher.judge("m", pack: Self.pack(1, "Up"), known: []), .empty, "One stray letter isn't a guess")
        XCTAssertTrue(matches("M", "M"))
    }

    func testAKnownFilmIsNeverMistakenForATypo() {
        let known = [Self.pack(2, "Insomnia"), Self.pack(3, "Insomnie")]
        XCTAssertEqual(AnswerMatcher.judge("Insomnie", pack: known[0], known: known), .wrong)
    }

    // MARK: Hint clock

    func testTheHintArrivesAtThirtyActiveSecondsNotBefore() {
        var clock = ActiveClock()
        clock.resume(at: 100)
        XCTAssertFalse(clock.isHintDue(at: 129.9))
        XCTAssertTrue(clock.isHintDue(at: 130))
        XCTAssertEqual(clock.untilFocus(at: 110) ?? -1, 15, accuracy: 0.001)
        XCTAssertEqual(clock.untilHint(at: 110) ?? -1, 20, accuracy: 0.001)
    }

    func testTheHintClockIgnoresPausesAndCarriesOverRelaunch() {
        var clock = ActiveClock()
        clock.resume(at: 0)
        clock.pause(at: 12)
        clock.pause(at: 50)
        XCTAssertEqual(clock.elapsed(at: 500), 12)
        clock.resume(at: 1000)
        clock.resume(at: 1005)
        XCTAssertEqual(clock.elapsed(at: 1010), 22, "A second resume doesn't restart it")
        let restored = ActiveClock(banked: clock.elapsed(at: 1010))
        XCTAssertEqual(restored.elapsed(at: 9), 22)
        XCTAssertNil(restored.untilHint(at: 9), "Not running, nothing scheduled")
    }

    func testAHintIsFreeOncePerClueAndClearsWithTheNext() {
        var reel = reel()
        XCTAssertTrue(reel.showHint())
        XCTAssertFalse(reel.showHint())
        XCTAssertEqual(reel.available, 100)
        reel.revealNextClue()
        XCTAssertFalse(reel.isHintShown)
        XCTAssertEqual(reel.current?.hints, [1])
        XCTAssertEqual(reel.clueSeconds, 0)
    }

    // MARK: The daily reel

    private let library = (1...49).map { i in
        pack(i, "Title \(i)", series: i % 10 == 0 ? "Saga" : nil, reach: 1 + i % 3, language: i % 9 == 0 ? "te" : "en", director: ["Director \(i % 12)"], cast: ["Actor \(i % 15)"], genres: [["Drama", "Action", "Comedy"][i % 3]])
    }

    func testTheSameDayAndProfileAlwaysGetTheSameSeven() {
        let a = ReelBuilder.films(day: "2026-12-21", profileID: "a", library: library, taste: .init(), history: [:])
        let b = ReelBuilder.films(day: "2026-12-21", profileID: "a", library: library, taste: .init(), history: [:])
        XCTAssertEqual(a, b)
        XCTAssertEqual(Set(a).count, 7)
        XCTAssertNotEqual(a, ReelBuilder.films(day: "2026-12-22", profileID: "a", library: library, taste: .init(), history: [:]))
        XCTAssertNotEqual(a, ReelBuilder.films(day: "2026-12-21", profileID: "b", library: library, taste: .init(), history: [:]))
    }

    func testAWeekHasNoRepeatsThenTheOldestComesBackFirst() {
        var history: [String: [Int]] = [:]
        for d in 1...7 {
            let day = String(format: "2026-12-%02d", d)
            history[day] = ReelBuilder.films(day: day, profileID: "a", library: library, taste: .init(), history: history)
        }
        XCTAssertEqual(Set(history.values.flatMap { $0 }).count, 49, "49 films fill a week")
        let next = ReelBuilder.films(day: "2026-12-08", profileID: "a", library: library, taste: .init(), history: history)
        XCTAssertEqual(Set(next).count, 7)
        let recent = Set((4...7).flatMap { history[String(format: "2026-12-%02d", $0)] ?? [] })
        XCTAssertTrue(recent.isDisjoint(with: next), "Only the oldest reels are drawn on again")
    }

    func testAReelNeverClustersAFranchiseAndFollowsTaste() {
        var taste = ReelTaste()
        taste.liked = [3: 3, 7: 3, 11: 2]
        taste.directors = ["Director 5"]
        taste.excluded = [21]
        for d in 1...20 {
            let films = ReelBuilder.films(day: "2027-01-\(d)", profileID: "z", library: library, taste: taste, history: [:])
            XCTAssertLessThanOrEqual(films.filter { $0 % 10 == 0 }.count, 1, "One film per series")
            XCTAssertFalse(films.contains(21), "Exclusions are honoured")
            XCTAssertGreaterThanOrEqual(Set(films).intersection([3, 7, 11]).count, 2, "Deliberate likes lead")
            XCTAssertTrue(films.contains { id in library.first { $0.id == id }!.director == ["Director 5"] })
        }
    }

    // MARK: History

    private func finished(_ day: String, _ points: [Int]) -> DailyReel {
        var r = reel(day)
        for p in points { play(&r, points: p) }
        return r
    }

    func testStreaksAndStatistics() {
        var archive = FrillionArchive()
        for day in ["2026-12-15", "2026-12-16", "2026-12-17", "2026-12-20", "2026-12-21"] { archive.store(finished(day, [100, 85, 65, 0, 100, 40, 85])) }
        archive.store(finished("2026-12-10", Array(repeating: 100, count: 7)))
        let s = archive.statistics(today: "2026-12-21")
        XCTAssertEqual(s.currentStreak, 2)
        XCTAssertEqual(s.longestStreak, 3)
        XCTAssertEqual(s.best, 700)
        XCTAssertEqual(s.perfectReels, 1)
        XCTAssertEqual(s.average, (475 * 5 + 700) / 6)
        XCTAssertEqual(s.firstClueRate, Double(2 * 5 + 7) / 42, accuracy: 0.001)
        XCTAssertEqual(archive.statistics(today: "2026-12-22").currentStreak, 2, "Today isn't over")
        XCTAssertEqual(archive.statistics(today: "2026-12-23").currentStreak, 0)
        XCTAssertEqual(FrillionArchive().statistics(today: "2026-12-21").best, nil)
    }

    func testReopeningACompletedReelNeverCountsTwice() {
        var archive = FrillionArchive()
        let done = finished("2026-12-21", Array(repeating: 100, count: 7))
        archive.store(done)
        archive.store(done)
        XCTAssertEqual(archive.completed.count, 1)
        XCTAssertEqual(archive.statistics(today: "2026-12-21").perfectReels, 1)
    }

    func testAnUnfinishedReelSurvivesMidnightAndAnUnplayedOneDoesNot() {
        var archive = FrillionArchive()
        var started = reel("2026-12-20")
        play(&started, points: 85)
        archive.store(started)
        XCTAssertEqual(archive.open(today: "2026-12-21")?.id, "2026-12-20", "Finish yesterday's reel first")
        var untouched = FrillionArchive()
        untouched.store(reel("2026-12-20"))
        XCTAssertNil(untouched.open(today: "2026-12-21"))
    }

    func testProgressSurvivesEncoding() throws {
        var r = reel()
        play(&r, points: 65)
        _ = r.submit("Nope", pack: packs[1], known: packs, now: .now)
        r.draft = "half a ti"
        r.clueSeconds = 17.5
        _ = r.showHint()
        XCTAssertEqual(try JSONDecoder().decode(DailyReel.self, from: JSONEncoder().encode(r)), r)
    }

    // MARK: Sharing

    func testTheSharedTextGivesNothingAway() {
        let text = ShareText.make(finished("2026-12-21", [100, 85, 65, 0, 100, 40, 85]))
        XCTAssertTrue(text.contains("475 / 700"))
        XCTAssertTrue(text.contains("003"))
        for p in packs { XCTAssertFalse(text.localizedCaseInsensitiveContains(p.title)) }
        XCTAssertEqual(text.filter { ShareText.glyphs.contains($0) }.count, 7, "Exactly seven frames")
    }

    // MARK: Film travel

    func testAHundredMovesFiveTimesAsFarAsTwenty() {
        let small = FilmAdvance(start: 0, from: 0, tier: .shortFilm), big = FilmAdvance(start: 0, from: 0, tier: .oneInAFrillion)
        XCTAssertEqual(big.travel(at: 60) / small.travel(at: 60), 5, accuracy: 0.001)
        XCTAssertEqual(big.duration, 1.8)
        XCTAssertEqual(big.total(at: 60), 100)
        XCTAssertEqual(small.clicks.count, 2)
        XCTAssertEqual(big.clicks.count, 10)
        for click in big.clicks { XCTAssertEqual((big.travel(at: click) * 1).rounded(), big.travel(at: click), accuracy: 0.02, "A click as each picture seats") }
        var last = 0
        for i in 0...300 { let n = big.total(at: Double(i) / 100); XCTAssertGreaterThanOrEqual(n, last); last = n }
        let miss = FilmAdvance(start: 0, from: 220, tier: .unexposed)
        XCTAssertEqual(miss.travel(at: 5), 22, accuracy: 0.001, "A miss never moves the film")
    }
}
