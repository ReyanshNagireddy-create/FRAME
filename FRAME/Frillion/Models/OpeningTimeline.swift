import Foundation

/// When the title and controls appear over the day's curtains, as pure values of elapsed time.
/// The curtains, lamp and film follow the same clock in `StageDirector`.
struct OpeningTimeline: Equatable {
    var t: Double
    var reduceMotion = false

    static func duration(reduceMotion: Bool) -> Double { reduceMotion ? 0.9 : 2.9 }

    /// The landing, with the opening complete.
    static let finished = OpeningTimeline(t: .infinity)

    var isFinished: Bool { t >= Self.duration(reduceMotion: reduceMotion) }

    private func ramp(_ start: Double, _ end: Double) -> Double {
        guard t.isFinite else { return 1 }
        let x = min(max((t - start) / (end - start), 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// FRILLION developing from dim silver to ivory.
    var wordmark: Double { reduceMotion ? ramp(0.15, 0.6) : ramp(1.65, 2.35) }
    /// DAILY, just behind it.
    var daily: Double { reduceMotion ? ramp(0.25, 0.7) : ramp(1.90, 2.50) }
    /// The button and everything else.
    var interface: Double { reduceMotion ? ramp(0.4, 0.9) : ramp(2.10, 2.75) }
    /// One soft band of light across the letters as they resolve, 0...1.
    var sweep: Double { reduceMotion || !t.isFinite ? 0 : min(max((t - 2.05) / 0.8, 0), 1) }
}
