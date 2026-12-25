import ComposableArchitecture
import simd
import XCTest

@testable import FRAME

/// The day's curtains, the scene behind them, and Flick, as pure values of time.
@MainActor
final class FrillionOpeningTests: XCTestCase {
    private let size = CGSize(width: 390, height: 844)

    private func opening(_ t: Double, reduceMotion: Bool = false) -> StageFrame {
        var d = StageDirector()
        d.reduceMotion = reduceMotion
        d.openingStart = 100
        return d.frame(at: 100 + t, size: size)
    }

    func testTheCurtainsHangThenPartThenAreGone() {
        XCTAssertLessThan(opening(0.02).curtainVisible, 0.05, "Near black at first")
        XCTAssertEqual(opening(1.0).curtainVisible, 1, accuracy: 0.01)
        XCTAssertEqual(opening(2.8).curtainVisible, 0, accuracy: 0.01)
        XCTAssertNotNil(opening(0.0).reel, "The room is behind them from the first frame")
    }

    func testTheLampWarmsAsTheCurtainsPart() {
        XCTAssertEqual(opening(1.0).beam, 0, accuracy: 0.001)
        XCTAssertGreaterThan(opening(2.2).beam, 0.5)
    }

    func testTheTitleDevelopsAfterTheCurtainsMove() {
        XCTAssertEqual(OpeningTimeline(t: 1.6).wordmark, 0)
        let title = OpeningTimeline(t: 2.05)
        XCTAssertGreaterThan(title.wordmark, title.daily, "DAILY follows FRILLION")
        XCTAssertEqual(OpeningTimeline(t: 2.0).interface, 0)
        XCTAssertEqual(OpeningTimeline(t: 2.8).interface, 1)
        XCTAssertFalse(OpeningTimeline(t: 2.6).isFinished)
        XCTAssertTrue(OpeningTimeline(t: 2.9).isFinished)
    }

    func testReduceMotionDissolvesWithoutCurtains() {
        XCTAssertNil(opening(0.6, reduceMotion: true).curtain)
        XCTAssertLessThan(OpeningTimeline.duration(reduceMotion: true), 1.5)
        XCTAssertEqual(OpeningTimeline(t: 0.9, reduceMotion: true).interface, 1)
        XCTAssertEqual(opening(3, reduceMotion: true).time, opening(9, reduceMotion: true).time, "A still scene")
    }

    func testOneMomentAlwaysDrawsTheSamePicture() {
        var d = StageDirector()
        d.set(mode: .play, at: 10)
        d.advance = FilmAdvance(start: 12, from: 100, tier: .masterpiece)
        let a = d.frame(at: 13.1, size: size), _ = d.frame(at: 20, size: size), b = d.frame(at: 13.1, size: size)
        XCTAssertEqual(a.reel, b.reel)
        XCTAssertEqual(a.flick, b.flick)
        XCTAssertEqual(a.strips[0].scroll, b.strips[0].scroll)
    }

    func testTheFilmNeverJumpsBetweenScreens() {
        var d = StageDirector()
        d.set(mode: .play, at: 50)
        d.set(mode: .landing, at: 60)
        let before = d.frame(at: 90, size: size).strips[0].scroll
        d.set(mode: .play, at: 90)
        XCTAssertEqual(d.frame(at: 90, size: size).strips[0].scroll, before, accuracy: 0.001)
    }

    func testATapFinishesTheMovementAndKeepsTheScore() {
        var d = StageDirector()
        d.advance = FilmAdvance(start: 10, from: 185, tier: .oneInAFrillion)
        XCTAssertLessThan(d.advance!.total(at: 11), 285)
        d.finishMovement(at: 11)
        XCTAssertEqual(d.advance!.total(at: 11), 285)
        XCTAssertEqual(d.advance!.travel(at: 60), 28.5, accuracy: 0.001)
        d.finishMovement(at: 12)
        XCTAssertEqual(d.advance!.total(at: 12), 285, "A second tap changes nothing")
    }

    func testReelTurnAndFilmTravelTogether() {
        var d = StageDirector()
        d.set(mode: .result, at: 0, animated: false)
        d.advance = FilmAdvance(start: 10, from: 0, tier: .oneInAFrillion)
        let a = d.frame(at: 11, size: size), b = d.frame(at: 11.6, size: size), c = d.frame(at: 30, size: size)
        let film1 = b.strips[0].scroll - a.strips[0].scroll, film2 = c.strips[0].scroll - a.strips[0].scroll
        let turn1 = b.reel!.spin - a.reel!.spin, turn2 = c.reel!.spin - a.reel!.spin
        XCTAssertEqual(turn1 / film1, turn2 / film2, accuracy: 0.001, "Rotation is travel over the wound radius")
    }

    /// However long the landing idled first, the solved film's picture seats in the same clear
    /// stretch of strip, never off the screen.
    func testThePictureLandsInViewAfterALongIdle() {
        func place(idle: Double) -> Float {
            var d = StageDirector()
            d.set(mode: .play, at: 0, animated: false)
            d.set(mode: .landing, at: 0, animated: false)
            d.set(mode: .play, at: idle, animated: false)
            d.advance = FilmAdvance(start: idle + 5, from: 100, tier: .masterpiece)
            d.set(mode: .result, at: idle + 5, animated: false)
            let strip = d.frame(at: idle + 20, size: size).strips[0]
            return strip.artFrame * StageFrame.Strip.cell + strip.scroll
        }
        XCTAssertEqual(place(idle: 0), place(idle: 190), accuracy: StageFrame.Strip.cell)
        XCTAssertEqual(place(idle: 0), place(idle: 3_600), accuracy: StageFrame.Strip.cell)
    }

    /// Where the words really sit on a 375 x 667 phone and on a tall one, measured from captures.
    private var phones: [(size: CGSize, layout: StageLayout, footer: CGRect, lines: CGRect)] {
        var small = StageLayout()
        small.size = CGSize(width: 375, height: 667)
        small.hero = CGPoint(x: 171, y: 322)
        small.heroRadius = 109
        small.footer = CGRect(x: 82, y: 510, width: 212, height: 62)
        small.award = CGRect(x: 32, y: 152, width: 311, height: 212)
        small.pictureFloor = 589
        var tall = StageLayout()
        tall.size = CGSize(width: 402, height: 874)
        tall.hero = CGPoint(x: 183, y: 430)
        tall.heroRadius = 120
        tall.footer = CGRect(x: 95, y: 684, width: 212, height: 62)
        tall.award = CGRect(x: 32, y: 212, width: 338, height: 180)
        tall.pictureFloor = 762
        return [
            (small.size, small, small.footer, CGRect(x: 57, y: 312, width: 262, height: 52)),
            (tall.size, tall, tall.footer, CGRect(x: 78, y: 340, width: 245, height: 50)),
        ]
    }

    /// The film never runs through the words, however short the screen.
    func testTheRibbonStaysClearOfTheWords() {
        func crossing(_ frame: StageFrame, _ words: CGRect, _ size: CGSize) -> Int {
            let strip = frame.strips[0]
            return Ribbon.stations(strip.knots, width: strip.width, time: 0, sway: 0).filter { st in
                (-4...4).contains { step in
                    let p = StageRenderer.screen(st.p + st.w * strip.width / 2 * Float(step) / 4, size: size)
                    return words.contains(CGPoint(x: Double(p.x), y: Double(p.y)))
                }
            }.count
        }
        for phone in phones {
            var d = StageDirector()
            d.layout = phone.layout
            XCTAssertEqual(crossing(d.frame(at: 50, size: phone.size), phone.footer, phone.size), 0, "Landing at \(phone.size)")
            d.set(mode: .result, at: 0, animated: false)
            XCTAssertEqual(crossing(d.frame(at: 50, size: phone.size), phone.lines, phone.size), 0, "Award at \(phone.size)")
        }
    }

    /// A replay waits for its sheet to leave. Meanwhile the room only gets darker.
    func testAReplayFadesToBlackBeforeTheCurtains() {
        for reduceMotion in [false, true] {
            var d = StageDirector()
            d.reduceMotion = reduceMotion
            d.openingStart = 100.4
            var last: Float = 2
            for i in 0..<40 {
                let f = d.frame(at: 100 + Double(i) * 0.01, size: size)
                XCTAssertLessThanOrEqual(f.exposure * f.key, last)
                last = f.exposure * f.key
            }
            XCTAssertEqual(last, 0, "Black before the curtains are lit")
        }
    }

    /// Reduce Motion: a change of screen dims and returns. Nothing crosses the room.
    func testReducedMotionNeverSlidesTheReel() {
        var d = StageDirector()
        d.reduceMotion = true
        let before = d.frame(at: 99, size: size).reel!.center
        d.set(mode: .play, at: 100)
        let after = d.frame(at: 110, size: size).reel!.center
        XCTAssertGreaterThan(simd_distance(before, after), 100)
        var darkest: Float = 1
        for i in 0...40 {
            let f = d.frame(at: 100 + Double(i) * 0.01, size: size)
            XCTAssertTrue(f.reel!.center == before || f.reel!.center == after, "Halfway across at \(i * 10) ms")
            if i > 0, f.reel!.center != d.frame(at: 100 + Double(i - 1) * 0.01, size: size).reel!.center { darkest = min(darkest, f.exposure) }
        }
        XCTAssertLessThan(darkest, 0.15, "The cut is hidden in the dark")
        XCTAssertEqual(d.frame(at: 101, size: size).exposure, d.frame(at: 110, size: size).exposure)
    }

    func testFlickMoodsStayCalm() {
        for mood in [FlickMood.idle, .typing, .thinking, .focusing, .hinting, .miss, .correct(.oneInAFrillion)] {
            var d = StageDirector()
            d.set(mood: mood, at: 100)
            for i in 0..<120 {
                let f = d.frame(at: 100 + Double(i) / 20, size: size).flick!
                XCTAssertLessThan(abs(f.lift), 12, "\(mood)")
                XCTAssertLessThan(abs(f.tilt), 0.25, "\(mood)")
                XCTAssertGreaterThanOrEqual(f.lens, 0, "\(mood)")
            }
            let rest = d.frame(at: 160, size: size).flick!
            if mood != .typing { XCTAssertLessThan(abs(rest.tilt) + abs(rest.lean), 0.06, "\(mood) settles") }
        }
    }

    func testMotesStayFewAndTheStageBuilds() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal here") }
        let renderer = try StageRenderer(device: device)
        let image = try XCTUnwrap(renderer.image(StageDirector().frame(at: 3, size: size), pixelScale: 1))
        XCTAssertEqual(image.width, 390)
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        // Colour only: the fourth byte of each pixel is its opacity.
        let colour = data.enumerated().filter { $0.offset % 4 != 3 }.map { Int($0.element) }
        XCTAssertGreaterThan(colour.max() ?? 0, 150, "Something is lit")
        XCTAssertLessThan(colour.reduce(0, +) / colour.count, 40, "And the room is still dark")
    }
}
