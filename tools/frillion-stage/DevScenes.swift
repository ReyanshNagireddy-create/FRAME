import CoreGraphics
import simd

/// The app's tier table, minus SwiftUI, so the stage compiles on its own.
enum PerformanceTier: Int, CaseIterable, Sendable { case unexposed = 0, shortFilm = 20, featureFilm = 40, cinemaClassic = 65, masterpiece = 85, oneInAFrillion = 100; var frames: Int { rawValue } }

/// Named moments: landing, curtain, play, hint, award-<points>, report, finale, flick.
enum DevScenes {
    static func frame(_ item: String, size: CGSize) -> StageFrame {
        let parts = item.split(separator: "@"), name = String(parts[0]), t = parts.count > 1 ? Double(parts[1])! : 3
        var d = StageDirector()
        d.layout.size = size
        // Where the words sit on a 375 x 667 phone, as measured from the app.
        if size.height < 700 {
            d.layout.hero = CGPoint(x: 171, y: 322); d.layout.heroRadius = 109
            d.layout.footer = CGRect(x: 82, y: 510, width: 212, height: 62)
            d.layout.flickResult = CGPoint(x: 176, y: 138)
            d.layout.award = CGRect(x: 32, y: 152, width: 311, height: 212)
            d.layout.pictureFloor = 589
        }
        let base = 500.0
        if name.hasPrefix("award") {
            let tier = PerformanceTier(rawValue: Int(name.dropFirst(6))!)!
            d.set(mode: .play, at: 0, animated: false)
            d.score = 220; d.artworkStart = base
            d.advance = FilmAdvance(start: base, from: 220, tier: tier)
            d.set(mode: .result, at: base)
            d.set(mood: tier == .unexposed ? .miss : .correct(tier), at: base)
            return d.frame(at: base + t, size: size)
        }
        switch name {
        case "curtain": d.openingStart = base; return d.frame(at: base + t, size: size)
        case "play": d.set(mode: .play, at: 0, animated: false); d.score = Int(t * 100)
        case "hint": d.set(mode: .play, at: 0, animated: false); d.hintStart = base; d.set(mood: .hinting, at: base); return d.frame(at: base + t, size: size)
        case "report": d.set(mode: .report, at: 0, animated: false); d.sections = [.oneInAFrillion, .masterpiece, .cinemaClassic, .unexposed, .oneInAFrillion, .featureFilm, .shortFilm]
        case "finale": d.set(mode: .finale, at: 0, animated: false); d.finaleStart = base; return d.frame(at: base + t, size: size)
        case "flick":
            var f = d.frame(at: base + t, size: size)
            f.reel = nil; f.strips = []; f.flick?.foot = SIMD2(180, 560); f.flick?.height = 300; f.beam = 0.2
            return f
        default: break
        }
        return d.frame(at: base + t, size: size)
    }
}
