import CoreGraphics
import Foundation
import simd

/// Where Flick's attention is.
enum FlickMood: Equatable, Sendable {
    case idle, typing, thinking, focusing, hinting, miss
    case correct(PerformanceTier)
}

/// One award's film travel. The counter, strip, reel, clicks, haptics and light all read this one
/// curve, so they start, slow and stop together.
struct FilmAdvance: Equatable, Sendable {
    /// Picture frames of film per point: 100 points move ten pictures, 20 move two.
    static let picturesPerPoint = 0.1

    var start: Double
    var from: Int
    var tier: PerformanceTier

    var points: Int { tier.frames }
    /// The answer develops first; a perfect one holds its breath a moment longer.
    var delay: Double { tier == .oneInAFrillion ? 0.60 : 0.45 }
    var duration: Double {
        switch tier {
        case .unexposed: 0
        case .shortFilm: 0.65
        case .featureFilm: 0.90
        case .cinemaClassic: 1.15
        case .masterpiece: 1.45
        case .oneInAFrillion: 1.80
        }
    }
    var end: Double { start + delay + duration }

    /// 0...1: heavy start, peak, long deceleration.
    func progress(at t: Double) -> Double {
        guard duration > 0 else { return t >= start + delay ? 1 : 0 }
        let x = min(max((t - start - delay) / duration, 0), 1)
        return 1 - pow(1 - pow(x, 1.7), 2.5)
    }

    /// The displayed total: never past the committed score.
    func total(at t: Double) -> Int { from + Int((Double(points) * progress(at: t)).rounded(.down)) }

    /// Film travel in pictures, with a tiny mechanical settle as the claw seats. Display only.
    func travel(at t: Double) -> Double {
        let settle = t > end && points > 0 ? 0.045 * exp(-16 * (t - end)) * sin(38 * (t - end)) : 0
        return (Double(from) + Double(points) * progress(at: t)) * Self.picturesPerPoint + settle
    }

    /// 0...1, how fast the film runs relative to its peak.
    func speed(at t: Double) -> Double {
        guard duration > 0 else { return 0 }
        let dt = 1.0 / 240
        return min(1, max(0, (progress(at: t + dt) - progress(at: t - dt)) / (2 * dt) * duration / 1.95))
    }

    /// Seconds after `start` when each picture passes the gate: one shutter click each.
    var clicks: [Double] {
        guard points > 0 else { return [] }
        let count = Int(Double(points) * Self.picturesPerPoint)
        return (1...max(count, 1)).map { n in
            let target = Double(n) / (Double(points) * Self.picturesPerPoint)
            // Inverse of `progress`.
            let x = pow(1 - pow(1 - min(target, 1), 1 / 2.5), 1 / 1.7)
            return delay + x * duration
        }
    }
}

/// Screen positions the stage follows, measured from the SwiftUI layout.
struct StageLayout: Equatable, Sendable {
    var size = CGSize(width: 390, height: 844)
    var hero = CGPoint(x: 180, y: 392)
    var heroRadius: CGFloat = 116
    /// The words under the landing's button.
    var footer = CGRect(x: 90, y: 660, width: 212, height: 62)
    /// The clue's text, kept clear of film and motes.
    var clue = CGRect(x: 22, y: 190, width: 292, height: 150)
    /// Controls below the clue.
    var controls = CGRect(x: 22, y: 560, width: 346, height: 180)
    /// The solved film's picture lands on the strip just above this height; 0 for a guess.
    var pictureFloor: CGFloat = 0
    /// Total, frames, sound and pause.
    var hud = CGRect(x: 20, y: 60, width: 350, height: 44)
    var hint = CGRect(x: 22, y: 360, width: 300, height: 66)
    var flickPlay = CGPoint(x: 52, y: 548)
    /// Flick's height in play; he shrinks a little when the keyboard needs the room.
    var flickSize: CGFloat = 50
    var flickResult = CGPoint(x: 195, y: 236)
    var award = CGRect(x: 30, y: 250, width: 330, height: 190)
    /// The finished reel's place in the report.
    var report = CGRect(x: 85, y: 170, width: 220, height: 220)

    static func mix(_ a: StageLayout, _ b: StageLayout, _ t: CGFloat) -> StageLayout {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        func m(_ x: CGPoint, _ y: CGPoint) -> CGPoint { CGPoint(x: m(x.x, y.x), y: m(x.y, y.y)) }
        func m(_ x: CGRect, _ y: CGRect) -> CGRect { CGRect(x: m(x.minX, y.minX), y: m(x.minY, y.minY), width: m(x.width, y.width), height: m(x.height, y.height)) }
        var l = b
        l.hero = m(a.hero, b.hero)
        l.heroRadius = m(a.heroRadius, b.heroRadius)
        l.footer = m(a.footer, b.footer)
        l.clue = m(a.clue, b.clue)
        l.controls = m(a.controls, b.controls)
        l.hud = m(a.hud, b.hud)
        l.pictureFloor = m(a.pictureFloor, b.pictureFloor)
        l.hint = m(a.hint, b.hint)
        l.flickPlay = m(a.flickPlay, b.flickPlay)
        l.flickSize = m(a.flickSize, b.flickSize)
        l.flickResult = m(a.flickResult, b.flickResult)
        l.award = m(a.award, b.award)
        l.report = m(a.report, b.report)
        return l
    }
}

/// Turns the game's state and a time into a `StageFrame`. It holds only what is happening and when
/// it began, never integrated motion, so any moment can be frozen and drawn again.
struct StageDirector: Sendable {
    enum Mode: Equatable, Sendable { case landing, play, result, report, finale }

    var layout = StageLayout()
    private var oldLayout: StageLayout?
    private var layoutStart = -100.0
    private(set) var mode = Mode.landing
    private var previousMode = Mode.landing
    private var modeStart = -100.0
    private var driftBase: Float = 0
    private var driftStart = 0.0
    private(set) var mood = FlickMood.idle
    private var previousMood = FlickMood.idle
    private var moodStart = -100.0

    /// When the day's curtain began to open.
    var openingStart: Double?
    /// The 700 finale's start.
    var finaleStart: Double?
    /// A short lamp-up in place of the curtains, for later visits the same day.
    var revealStart: Double?
    /// Nothing lit yet: the renderer is ready before the day's opening begins.
    var isDark = false
    /// When the player continued past an award: its light and picture fade out.
    var leaveStart: Double?
    /// The finished reel's seven films, for the report: tier colour and how much developed.
    var sections: [PerformanceTier] = []
    /// Points already earned before the current award.
    var score = 0
    var advance: FilmAdvance?
    var hintStart: Double?
    /// When the hinted clue was left: its piece of film fades.
    var hintEnd: Double?
    var reduceMotion = false
    /// When the solved film's picture arrived, if it has.
    var artworkStart: Double?
    /// Dust and extras by graphics mode, 0...1.
    var detail: Float = 1
    var tuning = StageTuning()

    mutating func set(mode new: Mode, at t: Double, animated: Bool = true) {
        guard new != mode else { return }
        // The landing's slow drift stops where it is, so the film never jumps between screens.
        driftBase = drift(at: t)
        driftStart = t
        previousMode = mode
        mode = new
        modeStart = animated ? t : -100
    }

    /// Follows the interface. Small moves such as the keyboard's are blended; scrolling isn't.
    mutating func set(layout new: StageLayout, at t: Double, animated: Bool) {
        guard new != layout else { return }
        oldLayout = animated && new.size == layout.size ? blendedLayout(at: t) : nil
        layout = new
        layoutStart = t
    }

    /// The interface moves on this same curve (`StageEase`), so words stay on their film.
    static let layoutDuration = 0.32
    /// Reduce Motion's way between screens: this long into the dark, then back.
    static let dip = 0.14

    private func blendedLayout(at t: Double) -> StageLayout {
        guard let oldLayout, t - layoutStart < Self.layoutDuration else { return layout }
        let x = min(max((t - layoutStart) / Self.layoutDuration, 0), 1)
        return .mix(oldLayout, layout, CGFloat(1 - pow(1 - x, 3)))
    }

    mutating func set(mood new: FlickMood, at t: Double) {
        guard new != mood else { return }
        previousMood = mood
        mood = new
        moodStart = t
    }

    /// Ends the award's movement at once, leaving everything where it was going.
    mutating func finishMovement(at t: Double) {
        guard var a = advance, t < a.end else { return }
        a.start = t - a.delay - a.duration
        advance = a
    }

    private func drift(at t: Double) -> Float {
        driftBase + (mode == .landing && !reduceMotion ? Float((t - driftStart).truncatingRemainder(dividingBy: 7200)) * 0.016 : 0)
    }

    private static func ease(_ x: Double) -> Float {
        let x = Float(min(max(x, 0), 1))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    private static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Float {
        let x = Float(min(max((t - a) / (b - a), 0), 1))
        return x * x * (3 - 2 * x)
    }

    // MARK: Poses

    /// Everything that differs between screens, so moving between them is one blend.
    private struct Pose {
        var reel = StageFrame.Reel()
        var knots: [RibbonKnot] = []
        var width: Float = 0.27
        var stripDim: Float = 1
        var foot = SIMD2<Float>()
        var flick: Float = 50
        var yaw: Float = -0.6
        var beamEnd = SIMD2<Float>()
        var beamWidth = SIMD2<Float>(7, 74)
        var beam: Float = 1
        var key: Float = 1
        var clueMatte: Float = 0
        var awardMatte: Float = 0
        var controlMatte: Float = 0

        static func mix(_ a: Pose, _ b: Pose, _ t: Float) -> Pose {
            func m(_ x: Float, _ y: Float) -> Float { x + (y - x) * t }
            func m(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { x + (y - x) * t }
            var p = Pose()
            p.reel.center = m(a.reel.center, b.reel.center)
            p.reel.radius = m(a.reel.radius, b.reel.radius)
            p.reel.yaw = m(a.reel.yaw, b.reel.yaw)
            p.reel.pitch = m(a.reel.pitch, b.reel.pitch)
            p.reel.z = m(a.reel.z, b.reel.z)
            p.reel.dim = m(a.reel.dim, b.reel.dim)
            p.reel.fill = m(a.reel.fill, b.reel.fill)
            p.reel.open = m(a.reel.open, b.reel.open)
            p.knots = zip(a.knots, b.knots).map { RibbonKnot.mix($0, $1, t) }
            p.width = m(a.width, b.width)
            p.stripDim = m(a.stripDim, b.stripDim)
            p.foot = m(a.foot, b.foot) - SIMD2(0, sin(t * .pi) * 26)
            p.flick = m(a.flick, b.flick)
            p.yaw = m(a.yaw, b.yaw)
            p.beamEnd = m(a.beamEnd, b.beamEnd)
            p.beamWidth = m(a.beamWidth, b.beamWidth)
            p.beam = m(a.beam, b.beam)
            p.key = m(a.key, b.key)
            p.clueMatte = m(a.clueMatte, b.clueMatte)
            p.awardMatte = m(a.awardMatte, b.awardMatte)
            p.controlMatte = m(a.controlMatte, b.controlMatte)
            return p
        }
    }

    private func pose(_ mode: Mode) -> Pose {
        let w = Float(layout.size.width), h = Float(layout.size.height), tall = h / w
        var p = Pose()
        switch mode {
        case .landing, .finale:
            let c = SIMD2(Float(layout.hero.x), Float(layout.hero.y)), r = Float(layout.heroRadius)
            p.reel = .init(center: c, radius: r, yaw: -0.62, pitch: 0.16, spin: 0, z: 0, dim: 1, fill: 0.62)
            // Laid out around the reel in its own radii, so the hero keeps its shape on any phone.
            let o = StageRenderer.world(c, z: 0, size: layout.size), k = r / (w / 2) / 0.60
            func knot(_ x: Float, _ y: Float, _ z: Float, _ wx: Float, _ wy: Float, _ wz: Float) -> RibbonKnot {
                RibbonKnot(o.x + x * k, o.y + y * k, z * k, wx, wy, wz)
            }
            p.knots = [
                knot(2.75, 2.85, -2.6, 1, 0.1, 0.3), knot(2.10, 1.80, -1.9, 1, 0.1, 0.5), knot(1.08, 1.08, -1.25, 0.9, 0.3, 0.6),
                knot(1.10, 0.48, -0.78, 0.7, -0.3, 0.9), knot(0.60, 0.14, -0.55, 0.2, 0.9, 0.5), knot(-0.15, 0.0, -0.55, 0, 1, 0.2),
                knot(-0.82, -0.30, -0.22, 0.3, 0.9, 0.7), knot(-0.56, -0.74, 0.30, 0.7, 0.8, 0.5), knot(0.10, -0.80, 0.60, 0.25, 0.9, 0.5),
                knot(0.72, -0.93, 0.72, 0.6, 0.85, 0.3), knot(1.18, -1.42, 0.80, 0.9, 0.4, 0.4), knot(1.75, -2.10, 0.9, 1, 0.2, 0.4),
            ]
            p.width = 0.27 * k
            // On a short phone the words sit close under the reel, so the tail runs out higher.
            let near = StageRenderer.world(SIMD2(w / 2, Float(layout.footer.minY)), z: 0, size: layout.size).y
            let lift = max(0, near + 0.46 - p.knots[8].p.y)
            for (i, share) in [7: 0.6, 8: 1, 9: 1.15, 10: 1.7, 11: 1.9] as [Int: Float] { p.knots[i].p.y += lift * share }
            // Flick rides the lit upper-left rim and throws his beam across to the film.
            p.foot = c + SIMD2(-0.50, -0.885) * r
            p.flick = 54
            p.beamEnd = SIMD2(w + 40, c.y - r * 0.62)
        case .play:
            p.reel = .init(center: SIMD2(w * 0.97, h * 0.005), radius: w * 0.215, yaw: -0.50, pitch: -0.10, spin: 0, z: -0.75, dim: 0.40, fill: 0.60)
            let y = tall
            p.knots = [
                RibbonKnot(0.98, y * 1.35, -1.0, 1, 0, 0.2), RibbonKnot(0.98, y * 1.12, -0.95, 1, 0, 0.3), RibbonKnot(0.95, y * 0.88, -0.80, 1, 0.1, -0.2),
                RibbonKnot(0.99, y * 0.62, -0.30, 0.95, 0.1, 0.5), RibbonKnot(1.03, y * 0.34, 0.05, 0.85, -0.05, 0.6), RibbonKnot(0.95, y * 0.08, 0.20, 0.95, 0.05, 0.15),
                RibbonKnot(0.84, -y * 0.18, 0.22, 0.95, 0.12, -0.35), RibbonKnot(0.93, -y * 0.44, 0.15, 0.9, 0.05, -0.55), RibbonKnot(1.04, -y * 0.70, 0.0, 1, 0, 0.1),
                RibbonKnot(0.90, -y * 0.95, 0, 1, 0, 0.4), RibbonKnot(0.7, -y * 1.2, 0, 1, 0, 0.3), RibbonKnot(0.6, -y * 1.5, 0, 1, 0, 0.3),
            ]
            p.width = 0.36
            p.stripDim = 0.80
            p.foot = SIMD2(Float(layout.flickPlay.x), Float(layout.flickPlay.y))
            p.flick = Float(layout.flickSize)
            p.yaw = -0.55
            p.beamEnd = SIMD2(w * 1.02, p.foot.y - h * 0.24)
            p.beamWidth = SIMD2(6, 48)
            p.beam = 0.55
            p.key = 0.80
            p.clueMatte = 1
            p.controlMatte = 0.75
        case .result:
            p.reel = .init(center: SIMD2(w * 0.95, h * 0.012), radius: w * 0.225, yaw: -0.50, pitch: -0.10, spin: 0, z: -0.75, dim: 0.55, fill: 0.60)
            let y = tall
            p.knots = [
                RibbonKnot(0.95, y * 1.35, -1.0, 1, 0, 0.2), RibbonKnot(0.95, y * 1.12, -0.95, 1, 0, 0.3), RibbonKnot(0.92, y * 0.88, -0.80, 1, 0.1, -0.2),
                RibbonKnot(1.05, y * 0.58, -0.45, 0.9, 0.2, 0.6), RibbonKnot(1.17, y * 0.28, -0.20, 0.7, 0.3, 0.8), RibbonKnot(0.76, y * -0.02, 0.0, 0.8, 0.45, 0.5),
                RibbonKnot(0.16, -y * 0.24, 0.20, 0.97, 0.22, 0.12), RibbonKnot(-0.02, -y * 0.50, 0.32, 1, 0.05, -0.04), RibbonKnot(-0.10, -y * 0.80, 0.30, 0.98, -0.06, -0.25),
                RibbonKnot(-0.30, -y * 1.10, 0.2, 0.95, -0.1, -0.4), RibbonKnot(-0.6, -y * 1.4, 0, 1, 0, 0.3), RibbonKnot(-0.8, -y * 1.7, 0, 1, 0, 0.3),
            ]
            p.width = 0.78
            // Below the award's words: on a short phone the crossing drops and the film narrows,
            // so the picture still lands whole above the button.
            let under = StageRenderer.world(SIMD2(w / 2, Float(layout.award.maxY)), z: 0, size: layout.size).y
            let drop = 1.15 * max(0, p.knots[6].p.y - under + 0.74)
            for (i, share) in [4: 0.35, 5: 0.9, 6: 1, 7: 0.7, 8: 0.4] as [Int: Float] { p.knots[i].p.y -= drop * share }
            let short = min(drop / 0.4, 1)
            p.width -= 0.20 * short
            // Falling straighter leaves the bend above the picture instead of under it.
            for (i, shift) in [6: 0.26, 7: 0.30, 8: 0.30, 9: 0.30] as [Int: Float] { p.knots[i].p.x += shift * short }
            p.foot = SIMD2(Float(layout.flickResult.x), Float(layout.flickResult.y))
            p.flick = 62
            p.yaw = -0.75
            p.beamEnd = SIMD2(w * 0.60, h * 0.72)
            p.beamWidth = SIMD2(7, 96)
            p.beam = 0.75
            p.awardMatte = 0.86
        case .report:
            p = pose(.play)
            p.reel = .init(center: SIMD2(Float(layout.report.midX), Float(layout.report.midY)), radius: Float(min(layout.report.width, layout.report.height)) * 0.5, yaw: -0.36, pitch: 0.12, spin: 0, z: 0.1, dim: 1, fill: 0.90, open: 1)
            p.stripDim = 0
            // Flick stands on the reel's upper-left rim, as he does on the landing.
            p.foot = p.reel.center + SIMD2(-0.56, -0.83) * p.reel.radius
            p.flick = 46
            p.beamEnd = SIMD2(w * 1.05, p.foot.y + 34)
            p.beam = 0.6
            p.clueMatte = 0
            p.controlMatte = 0
        }
        return p
    }

    // MARK: Flick

    private func flick(_ mood: FlickMood, t: Double, since: Double) -> StageFrame.Flick {
        var f = StageFrame.Flick()
        let s = Float(since), time = Float(t.truncatingRemainder(dividingBy: 7200)), still: Float = reduceMotion ? 0 : 1
        f.lift = (1.2 * sin(time * 0.9) + 0.5 * sin(time * 0.53 + 1)) * still
        f.focus = (0.5 + 0.5 * sin(time * 0.23)) * 0.5
        f.lens = 0.92 + 0.05 * sin(time * 0.7)
        f.reelA = -time * 0.5 * still
        f.reelB = -time * 0.62 * still
        f.brow = 0.25 + 0.12 * sin(time * 0.31)
        func spring(_ k: Float, _ w: Float) -> Float { 1 - exp(-k * s) * cos(w * s) }
        switch mood {
        case .idle: break
        case .typing:
            f.lean = -0.10 * spring(9, 8)
            f.brow = 0.75
            f.focus = 0.7
        case .thinking:
            // One curious tilt, then back to rest.
            f.tilt = 0.16 * sin(min(s, 1.8) / 1.8 * .pi)
            f.brow = 0.9
        case .focusing:
            f.focus = 0.9 * spring(5, 5) + 0.1
            f.brow = 0.55
            f.lens = 1.0 + 0.25 * min(s / 4, 1)
        case .hinting:
            f.focus = 0.8
            f.lens = 1.45 - 0.45 * min(max(s - 2.5, 0) / 1.5, 1)
            f.brow = 1
            f.lean = 0.05 * spring(6, 7)
        case .miss:
            f.lens = 0.92 - 0.72 * exp(-pow(s - 0.55, 2) * 3.2)
            f.lift -= 4 * exp(-pow(s - 0.6, 2) * 2.2)
            f.tilt = -0.09 * exp(-pow(s - 0.6, 2) * 2.0)
            f.brow = -0.5 + 0.75 * min(s / 2.4, 1)
        case let .correct(tier):
            let e = Float(tier.frames) / 100, up = exp(-s * 1.1)
            f.lift += (3 + 5 * e) * abs(sin(s * 6.2)) * exp(-s * 2.6)
            f.lens = 1.05 + 0.75 * e * up
            f.brow = 1
            f.focus = 0.3 + 0.5 * up
            f.tilt = 0.07 * e * sin(s * 5) * up
            let c = tier.light
            f.tint = simd_mix(f.tint, simd_max(c * 1.6, SIMD3(repeating: 0.12)), SIMD3(repeating: tier == .oneInAFrillion ? 0.35 : 0.72 * min(1, s / 0.4)))
        }
        if case .miss = mood { f.tint = simd_mix(f.tint, SIMD3(0.75, 0.20, 0.24), SIMD3(repeating: 0.6 * exp(-s * 0.7))) }
        return f
    }

    // MARK: Frame

    func frame(at t: Double, size: CGSize) -> StageFrame {
        var d = self
        d.layout = blendedLayout(at: t)
        d.layout.size = size
        return d.compose(at: t, size: size)
    }

    private func compose(at t: Double, size: CGSize) -> StageFrame {
        var f = StageFrame()
        f.size = size
        f.time = reduceMotion ? 40 : t * Double(tuning.motion)
        // Reduce Motion: every change is a short dip to dark, and nothing travels.
        let blend = reduceMotion ? (t - modeStart < Self.dip ? 0 : 1) : Self.ease((t - modeStart) / 1.05)
        let p = blend >= 1 ? pose(mode) : Pose.mix(pose(previousMode), pose(mode), blend)
        let w = Float(size.width)

        // Film position: the score itself, plus slow idle drift on the landing only.
        let still = reduceMotion ? advance.map { t - $0.start < Self.dip ? $0.start : $0.end + 60 } : nil
        let travel = advance?.travel(at: still ?? t) ?? Double(score) * FilmAdvance.picturesPerPoint
        let scroll = Float(travel) * StageFrame.Strip.cell + drift(at: t)
        let speed = Float(advance?.speed(at: still ?? t) ?? 0)

        var reel = p.reel
        // Paid out film turns the reel by travel over the wound radius.
        let radius = reel.radius / (w / 2) * reel.fill
        reel.spin = 0.35 - scroll * p.width / max(radius, 0.05)
        // The finished reel winds up and locks with the first film at the top.
        if mode == .report { reel.spin = reduceMotion ? 0 : -7 * (1 - Self.ease((t - modeStart) / 1.9)) }
        reel.sections = sections.map { SIMD4($0.light, Float($0.frames) / 100) }
        f.reel = reel

        var strip = StageFrame.Strip()
        strip.knots = tuning.curl == 1 ? p.knots : p.knots.map { k in var k = k; k.p.z *= tuning.curl; return k }
        strip.width = p.width
        strip.scroll = scroll
        strip.dim = p.stripDim
        strip.sway = reduceMotion ? 0 : 1
        f.strips = [strip]

        // Flick: this mood over the last one.
        let since = t - moodStart
        var flickPose = flick(mood, t: t, since: since)
        let settle = Float(min(max(since / 0.35, 0), 1))
        if settle < 1 {
            let old = flick(previousMood, t: t, since: 60)
            func m(_ a: Float, _ b: Float) -> Float { a + (b - a) * settle }
            flickPose.lean = m(old.lean, flickPose.lean)
            flickPose.brow = m(old.brow, flickPose.brow)
            flickPose.focus = m(old.focus, flickPose.focus)
            flickPose.lens = m(old.lens, flickPose.lens)
        }
        flickPose.reelA -= Float(travel) * 1.9
        flickPose.reelB -= Float(travel) * 2.3
        flickPose.foot = p.foot
        flickPose.height = p.flick
        flickPose.yaw = p.yaw
        f.flick = flickPose

        f.beamEnd = p.beamEnd
        f.beamWidth = p.beamWidth
        f.beam = p.beam * tuning.beam * flickPose.lens
        f.key = p.key
        f.metal = tuning.metal
        f.dust = tuning.dust
        f.dustSpeed = reduceMotion ? 0 : tuning.dustSpeed
        f.dustDensity = detail * tuning.density
        f.progress = Float(score) / 100

        let clue = p.clueMatte, controls = p.controlMatte, award = p.awardMatte
        // The counters and icons stay readable over the reel.
        if mode == .play || mode == .result { f.mattes.append(.init(rect: layout.hud, feather: 22, amount: 0.72 * blend)) }
        if clue > 0.01 { f.mattes.append(.init(rect: layout.clue.insetBy(dx: -6, dy: -4), feather: 46, amount: 0.90 * clue)) }
        if controls > 0.01 { f.mattes.append(.init(rect: layout.controls, feather: 50, amount: 0.92 * controls)) }
        if award > 0.01 { f.mattes.append(.init(rect: layout.award, feather: 60, amount: award)) }
        f.quiet = mode == .result ? [layout.award] : mode == .play ? [layout.clue.union(layout.hint), layout.controls] : []

        machinery(&f, score: Float(advance?.total(at: t) ?? score), t: t)
        if let advance { light(&f, advance, t: reduceMotion ? t + advance.end - advance.start : t, speed: speed, width: p.width) }
        if let hintStart, mode == .play { hint(&f, since: t - hintStart, knots: p.knots, width: p.width) }
        if let revealStart, t - revealStart < 1.2 {
            let s = t - revealStart
            f.exposure *= Self.ramp(s, 0, reduceMotion ? 0.3 : 0.55)
            f.flick?.lens *= 0.15 + 0.85 * Self.ramp(s, 0.25, 0.8)
            f.beam *= Self.ramp(s, 0.3, 0.95)
        }
        if reduceMotion, t >= modeStart, t - modeStart < 0.45 {
            let s = t - modeStart
            f.exposure *= s < Self.dip ? 1 - Float(s / Self.dip) : Self.ramp(s, Self.dip, 0.45)
        }
        if isDark { f.exposure = 0 }
        if let openingStart { opening(&f, t: t - openingStart) }
        if mode == .report, sections.count == 7, sections.allSatisfy({ $0 == .oneInAFrillion }) { f.reel?.platinum = 1 }
        if let finaleStart { finale(&f, t: t - finaleStart) }
        return f
    }

    // MARK: Room by progress

    /// The booth fills in as the score climbs: rollers and distant film, then gears, brass, silver.
    /// Everything blends over 100 points and stays in the background.
    private func machinery(_ f: inout StageFrame, score: Float, t: Double) {
        guard mode == .play || mode == .result, detail > 0.5 else { return }
        let w = Float(layout.size.width), h = Float(layout.size.height), tall = h / w
        func stage(_ n: Float) -> Float { min(max(score / 100 - n, 0), 1) }
        let spin = -f.strips[0].scroll * 0.55
        if stage(1) > 0.01 {
            var far = StageFrame.Strip()
            far.knots = [
                RibbonKnot(-1.7, tall * 1.6, -2.2, 1, 0, 0.2), RibbonKnot(-1.45, tall * 1.25, -2.2, 1, 0, 0.3), RibbonKnot(-1.05, tall * 0.6, -2.1, 1, 0.1, 0.5),
                RibbonKnot(-1.25, 0, -2.0, 0.9, 0, 0.7), RibbonKnot(-0.95, -tall * 0.6, -2.0, 1, 0, 0.2), RibbonKnot(-1.3, -tall * 1.3, -2.0, 1, 0, 0.2),
                RibbonKnot(-1.4, -tall * 1.8, -2, 1, 0, 0.2),
            ]
            far.width = 0.30
            far.scroll = f.strips[0].scroll * 0.4
            far.sharpness = 0.35
            far.dim = 0.75 * stage(1)
            f.strips.append(far)
        }
        func gear(_ x: Float, _ y: Float, _ r: Float, _ teeth: Float, _ n: Float, _ dir: Float, _ brass: Bool, _ dim: Float) {
            guard stage(n) > 0.01 else { return }
            f.gears.append(.init(center: SIMD2(w * x, h * y), radius: r, spin: spin * dir * 30 / teeth + 0.1, teeth: teeth, z: -1.5, dim: dim * stage(n), brass: brass))
        }
        gear(0.02, 0.965, 58, 30, 0, 1, false, 0.30)
        gear(0.235, 1.005, 34, 18, 2, -1, false, 0.32)
        gear(-0.02, 0.10, 44, 24, 3, -1, true, 0.30)
        gear(0.13, 0.045, 24, 14, 4, 1, true, 0.34)
        f.key *= 1 + 0.12 * stage(5)
        f.metal *= 1 + 0.15 * stage(5)
        if stage(6) > 0 { f.curtain = 99; f.curtainVisible = 0.55 * stage(6); f.footlight = 0.4 }
    }

    // MARK: Awards

    private func light(_ f: inout StageFrame, _ a: FilmAdvance, t: Double, speed: Float, width: Float) {
        let s = t - a.start, tier = a.tier
        f.tier = tier.light
        let on = Self.ramp(s, 0.05, 0.5), off = 1 - Self.ramp(t, a.end + 0.15, a.end + 1.1)
        let leaving = leaveStart.map { 1 - Self.ramp(t, $0, $0 + 0.55) } ?? 1
        guard leaving > 0 else { return }
        f.tierAmount = on * (0.22 + 0.78 * off) * (tier == .unexposed ? 0 : 1) * leaving
        // The picture develops on one frame as the film seats: the last whole one above Continue.
        let height = Float(layout.size.height), half = Float(layout.size.width) / 2
        let target = layout.pictureFloor > 0 ? Float(layout.pictureFloor) : height * 0.85
        let stations = Ribbon.stations(f.strips[0].knots, width: width, time: Float(f.time.truncatingRemainder(dividingBy: 7200)), sway: 0)
        if !stations.isEmpty {
            func away(_ s: Ribbon.Station) -> Float {
                abs(height / 2 - s.p.y * StageRenderer.eyeDistance / (StageRenderer.eyeDistance - s.p.z) * half - target)
            }
            // From the middle of the strip on: the top of it passes that height too on some phones.
            let i = (stations.count / 3..<stations.count).min { away(stations[$0]) < away(stations[$1]) } ?? 0
            let final = Float(Double(a.from + a.points) * FilmAdvance.picturesPerPoint) * StageFrame.Strip.cell + drift(at: t)
            f.strips[0].artFrame = ((stations[i].s - final) / StageFrame.Strip.cell).rounded(.down) - 1
            f.strips[0].artAmount = (artworkStart.map { Self.ramp(t, $0, $0 + 0.6) } ?? 0) * Self.ramp(t, a.end - 0.25, a.end + 0.75) * leaving
            f.strips[0].developedFrame = f.strips[0].artFrame + 1
            f.strips[0].developed = on * (tier == .unexposed ? 0 : tier == .masterpiece ? 0.5 : 0.75) * leaving
            let whole = stations.last?.s ?? 10
            let pass = Float(min(max((s - 0.35) / max(a.duration + 0.25, 0.4), 0), 1.4))
            switch tier {
            case .unexposed: break
            case .shortFilm: f.sweep = SIMD2(-1.4 + 2.8 * pass, 0.55 * off)
            case .featureFilm:
                f.sweep = SIMD2(-1.4 + 2.8 * pass, 0.6 * off)
                f.wave = SIMD3(pass * whole, 2.6, 0.30 * off)
            case .cinemaClassic: f.wave = SIMD3(pass * whole, 1.0, 1.0 * off)
            case .masterpiece:
                f.wave = SIMD3(pass * whole, 1.7, 0.34 * off)
                f.key *= 1 - 0.30 * on * off
            case .oneInAFrillion:
                f.wave = SIMD3(pass * whole * 1.1, 1.3, 1.0 * off)
                f.sweep = SIMD2(-1.4 + 2.8 * pass, 1.2 * off)
                f.beam *= 1 + 0.9 * on * off
            }
        }
        if tier == .unexposed {
            f.miss = Self.ramp(s, 0.05, 0.9) * (1 - 0.45 * Self.ramp(s, 1.6, 3.0)) * leaving
            f.key *= 1 - 0.38 * Self.ramp(s, 0, 0.6) * leaving
        }
        f.keySwing = 0.10 * speed
    }

    // MARK: Hint

    /// A piece of film slides down the strip, turns, slows and settles under the clue.
    private func hint(_ f: inout StageFrame, since s: Double, knots: [RibbonKnot], width: Float) {
        guard s >= 0 else { return }
        let size = layout.size, r = layout.hint, z: Float = 0.35
        let center = StageRenderer.world(SIMD2(Float(r.midX), Float(r.midY)), z: z, size: size)
        let unit = (StageRenderer.eyeDistance - z) / StageRenderer.eyeDistance / (Float(size.width) / 2)
        let long = Float(r.width) * unit, film = Float(r.height) * unit
        let slide = reduceMotion ? 1 : Self.ease(min(s / 1.0, 1)), turn = reduceMotion ? 1 : Self.ease((s - 0.55) / 1.15)
        let stations = Ribbon.stations(knots, width: width, time: 0, sway: 0)
        guard !stations.isEmpty else { return }
        let from = 0.20 as Float, to = 0.47 as Float
        let st = stations[min(Int((from + (to - from) * slide) * Float(stations.count)), stations.count - 1)]
        let swing = reduceMotion ? 0 : 0.05 * exp(-Float(max(s - 1.5, 0)) * 2.4) * sin(Float(s) * 5.5)
        let idle = reduceMotion ? 0 : 0.012 * sin(Float(s) * 0.8)
        let angle = turn * .pi / 2 + swing * turn
        let p = simd_mix(st.p + SIMD3(-0.10, 0, 0.12), center, SIMD3(repeating: turn))
        // Along the strip at first; level under the clue at the end.
        let along = SIMD3<Float>(sin(angle), -cos(angle), 0.25 * (1 - turn) + idle), across = SIMD3<Float>(cos(angle), sin(angle), 0.30 * (1 - turn) + idle)
        let grow = 0.42 + 0.58 * turn, length = long * grow
        var piece = StageFrame.Strip()
        piece.width = film * grow
        piece.sway = 0
        let bow = 0.05 * (1 - turn) + 0.012
        piece.knots = (0..<7).map { i in
            let u = (Float(i) - 1) / 4 - 0.5
            let q = p + along * u * length - SIMD3(0, 0, 1) * u * u * bow * 4 * length
            return RibbonKnot(q.x, q.y, q.z, across.x, across.y, across.z)
        }
        piece.picture = length / piece.width
        piece.clear = 0.55 + 0.45 * turn
        piece.dim = Self.ramp(s, 0, 0.25) * (hintEnd.map { 1 - Self.ramp(s + (hintStart ?? 0), $0, $0 + 0.3) } ?? 1)
        // Reopened with its hint already out: the film arrives with the words, not before them.
        if let hintStart, hintStart < modeStart, !reduceMotion { piece.dim *= Self.ramp(s + hintStart, modeStart + 0.55, modeStart + 1.0) }
        guard piece.dim > 0.01 else { return }
        f.hint = piece
        if s < 5 { f.beamEnd = simd_mix(f.beamEnd, SIMD2(Float(r.midX), Float(r.midY)), SIMD2(repeating: turn * (1 - Self.ramp(s, 3.6, 5)))) }
    }

    // MARK: Opening and finale

    private func opening(_ f: inout StageFrame, t: Double) {
        guard t < 4 else { return }
        if t < 0 {
            // A replay, waiting for its sheet to leave.
            f.exposure *= 1 - Self.ramp(t, -0.4, -0.1)
            return
        }
        if reduceMotion {
            f.exposure = Self.ramp(t, 0, 0.5)
            return
        }
        f.curtain = t
        f.curtainVisible = Self.ramp(t, 0.02, 0.62) * (1 - Self.ramp(t, 2.05, 2.7))
        f.footlight = Self.ramp(t, 0.0, 0.30) * (1 - 0.8 * Self.ramp(t, 1.3, 2.2))
        let lamp = Self.ramp(t, 1.10, 2.10)
        f.flick?.lens *= lamp * (1 + 0.35 * exp(-pow(Float(t) - 1.95, 2) * 30))
        f.beam *= lamp
        f.dust *= 0.15 + 0.85 * lamp
        f.key *= 0.10 + 0.90 * Self.ramp(t, 0.9, 2.2)
        f.sweep = SIMD2(-1.4 + 2.8 * Self.ramp(t, 1.25, 2.35), 0.9 * Self.ramp(t, 1.1, 1.5) * (1 - Self.ramp(t, 2.1, 2.5)))
    }

    private func finale(_ f: inout StageFrame, t: Double) {
        f.tier = PerformanceTier.oneInAFrillion.light
        f.mattes = []
        f.reel?.platinum = 1
        if reduceMotion { return }
        // Curtains shut on the room, the platinum reel locks in, then the velvet parts.
        f.curtain = max(0.70, t - 0.35)
        f.curtainVisible = Self.ramp(t, 0, 0.35) * (1 - Self.ramp(t, 2.0, 2.7))
        let lamp = Self.ramp(t, 1.1, 2.2)
        f.flick?.lens *= 0.2 + 1.5 * lamp
        f.beam *= 0.1 + 1.7 * lamp
        f.key *= 0.25 + 1.0 * Self.ramp(t, 1.0, 2.3)
        f.tierAmount = 0.8 * Self.ramp(t, 1.2, 2.4) * (1 - 0.6 * Self.ramp(t, 3.6, 5.5))
        f.sweep = SIMD2(-1.4 + 2.8 * Self.ramp(t, 1.7, 3.1), 1.4 * Self.ramp(t, 1.6, 2.0) * (1 - Self.ramp(t, 2.8, 3.4)))
        f.wave = SIMD3(Self.ramp(t, 1.8, 4.2) * 16, 1.8, 1.2)
        f.reel?.spin -= 5 * (1 - Self.ease(t / 2.0))
        f.metal *= 1.18
    }
}

/// How strong each part of the scene is.
struct StageTuning: Equatable, Sendable {
    var beam: Float = 1
    var dust: Float = 1
    var dustSpeed: Float = 1
    /// Share of the motes drawn, 0...1.
    var density: Float = 1
    /// How deep the ribbon's curves run.
    var curl: Float = 1
    var metal: Float = 1
    var motion: Float = 1
}

extension PerformanceTier {
    /// The tier's colour as light (linear), for the scene.
    var light: SIMD3<Float> {
        func linear(_ hex: UInt32) -> SIMD3<Float> {
            func c(_ v: UInt32) -> Float { pow(Float(v & 0xFF) / 255, 2.2) }
            let full = SIMD3(c(hex >> 16), c(hex >> 8), c(hex))
            // Light through emulsion, not neon: a quarter of the way to grey.
            return simd_mix(full, SIMD3(repeating: simd_dot(full, SIMD3(0.21, 0.72, 0.07))), SIMD3(repeating: 0.26))
        }
        switch self {
        case .unexposed: return linear(0x78384B)
        case .shortFilm: return linear(0x9AA4B3)
        case .featureFilm: return linear(0x4FA79D)
        case .cinemaClassic: return linear(0x6A6DD2)
        case .masterpiece: return linear(0xA0659A)
        case .oneInAFrillion: return linear(0xF3D79A)
        }
    }
}
