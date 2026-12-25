import AVFoundation
import CoreHaptics
import Foundation

/// FRILLION's sound and touch, synthesised on the device (no audio files, nothing to license): the
/// opening's motor and curtains, and a click for every picture that passes the gate. Uses the
/// ambient category, so it mixes with other audio, obeys the silent switch and never takes over a
/// trailer's playback session.
@MainActor
final class FrillionSound {
    static let shared = FrillionSound()

    private var engine: AVAudioEngine?
    private var stopTask: Task<Void, Never>?
    private var haptics: CHHapticEngine?
    private var hapticPlayer: CHHapticPatternPlayer?

    enum Cue: Equatable {
        /// An award's film travel, or a miss.
        case advance(FilmAdvance)
        /// A new clue: one picture through the gate.
        case clue
        /// The free hint sliding down and seating.
        case hint
        /// The day's reel finished: the last of the film winding on.
        case wind
        case finale
    }

    func playOpening(reduceMotion: Bool) {
        let length = reduceMotion ? 1.3 : 3.3
        start(length: length + 0.2) { format, rate in
            Self.makeSource(format: format, synth: OpeningSynth(sampleRate: rate, length: length, reduced: reduceMotion))
        }
    }

    /// Plays a cue's sound and matching touch. Both come from the same click times.
    func play(_ cue: Cue, sound: Bool, touch: Bool) {
        let score = Score(cue)
        if touch { playHaptics(score) }
        guard sound else { return }
        start(length: score.length + 0.15) { format, rate in
            let node = AVAudioPlayerNode()
            guard let buffer = score.render(format: format, rate: rate) else { return nil }
            return Player(node: node, buffer: buffer)
        }
    }

    private struct Player { let node: AVAudioPlayerNode; let buffer: AVAudioPCMBuffer }

    private func start(length: Double, _ make: (AVAudioFormat, Double) -> Any?) {
        stopSound()
        let session = AVAudioSession.sharedInstance()
        // Never interrupt someone else's audio.
        guard !session.isOtherAudioPlaying else { return }
        if session.category != .ambient { try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers]) }
        let engine = AVAudioEngine()
        let output = engine.outputNode.inputFormat(forBus: 0)
        let rate = output.sampleRate > 0 ? output.sampleRate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let made = make(format, rate) else { return }
        let node: AVAudioNode
        if let player = made as? Player { node = player.node } else if let source = made as? AVAudioSourceNode { node = source } else { return }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.9
        guard (try? engine.start()) != nil else { return }
        if let player = made as? Player {
            player.node.scheduleBuffer(player.buffer)
            player.node.play()
        }
        self.engine = engine
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(length))
            guard !Task.isCancelled else { return }
            self?.stopSound()
        }
    }

    /// Silences everything, on exit or when movement is cut short.
    func stop() {
        stopSound()
        try? hapticPlayer?.stop(atTime: CHHapticTimeImmediate)
        hapticPlayer = nil
    }

    private func stopSound() {
        stopTask?.cancel()
        stopTask = nil
        engine?.stop()
        engine = nil
    }

    private func playHaptics(_ score: Score) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if haptics == nil {
            haptics = try? CHHapticEngine()
            haptics?.playsHapticsOnly = true
            haptics?.isAutoShutdownEnabled = true
        }
        let events = score.clicks.map { click in
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(click.strength)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: click.isLatch ? 0.35 : 0.75),
            ], relativeTime: click.time)
        }
        guard !events.isEmpty, let pattern = try? CHHapticPattern(events: events, parameters: []) else { return }
        try? haptics?.start()
        hapticPlayer = try? haptics?.makePlayer(with: pattern)
        try? hapticPlayer?.start(atTime: CHHapticTimeImmediate)
    }

    /// Built outside the main actor: the render block runs on the real-time audio thread.
    nonisolated private static func makeSource(format: AVAudioFormat, synth: OpeningSynth) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, buffers -> OSStatus in
            synth.render(frameCount: Int(frameCount), into: UnsafeMutableAudioBufferListPointer(buffers))
            return noErr
        }
    }
}

/// One cue as clicks and a motor, shared by sound and touch.
private struct Score {
    struct Click { var time: Double; var strength: Double; var isLatch = false }

    var clicks: [Click] = []
    /// When the motor runs, and how hard.
    var motor: (from: Double, to: Double, level: Double)?
    /// A soft low thud: the lamp dropping on a miss.
    var thud: Double?
    /// Seconds.
    var length = 0.4

    init(_ cue: FrillionSound.Cue) {
        switch cue {
        case let .advance(a) where a.points == 0:
            thud = 0.12
            clicks = [Click(time: 0.12, strength: 0.35, isLatch: true)]
            length = 0.9
        case let .advance(a):
            let times = a.clicks, level = 0.35 + 0.65 * Double(a.points) / 100
            clicks = times.enumerated().map { i, t in Click(time: t, strength: 0.35 + 0.35 * level * sin(Double(i + 1) / Double(times.count + 1) * .pi)) }
            // The last picture seats with a firmer shutter.
            clicks.append(Click(time: a.delay + a.duration, strength: 0.55 + 0.45 * level, isLatch: true))
            motor = (a.delay - 0.05, a.delay + a.duration, level)
            length = a.delay + a.duration + 0.5
        case .clue:
            clicks = [Click(time: 0.02, strength: 0.45), Click(time: 0.10, strength: 0.6, isLatch: true)]
        case .hint:
            clicks = [Click(time: 0.25, strength: 0.25), Click(time: 0.55, strength: 0.3), Click(time: 0.95, strength: 0.3), Click(time: 1.65, strength: 0.6, isLatch: true)]
            motor = (0.05, 1.3, 0.25)
            length = 2.1
        case .wind:
            clicks = (0..<14).map { Click(time: 0.15 + pow(Double($0) / 14, 0.8) * 1.3, strength: 0.3) } + [Click(time: 1.6, strength: 0.9, isLatch: true)]
            motor = (0.05, 1.5, 0.8)
            length = 2.1
        case .finale:
            clicks = [Click(time: 0.6, strength: 0.7, isLatch: true)] + (0..<20).map { Click(time: 1.7 + Double($0) * 0.075, strength: 0.25 + 0.02 * Double($0)) } + [Click(time: 3.3, strength: 1, isLatch: true)]
            motor = (1.0, 3.2, 1)
            length = 4.0
        }
    }

    func render(format: AVAudioFormat, rate: Double) -> AVAudioPCMBuffer? {
        let count = Int(length * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        var seed: UInt32 = 0x2468_ACE1, phase = 0.0, low = 0.0
        for i in 0..<count {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            low += (Double(seed) / Double(UInt32.max) * 2 - 1 - low) * 0.05
            guard let motor, case let t = Double(i) / rate, t > motor.from, t < motor.to + 0.25 else { out[i] = 0; continue }
            let x = min((t - motor.from) / max(motor.to - motor.from, 0.1), 1)
            // Winds up fast, then runs down with the film.
            let speed = sin(pow(x, 0.55) * .pi), tail = t > motor.to ? 1 - (t - motor.to) / 0.25 : 1
            phase += 2 * .pi * (44 + 70 * speed) / rate
            out[i] = Float((sin(phase) * 0.030 + sin(phase * 3.01) * 0.008 + low * 0.10 * speed) * motor.level * tail * min(x * 8, 1))
        }
        for click in clicks {
            // A metal tick: filtered noise over two short, slightly detuned rings.
            let start = Int(click.time * rate), span = Int((click.isLatch ? 0.11 : 0.035) * rate), pitch = click.isLatch ? 1_150.0 : 2_600.0
            for k in 0..<span where start + k < count {
                seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
                let t = Double(k) / rate, noise = Double(seed) / Double(UInt32.max) * 2 - 1
                let ring = sin(2 * .pi * pitch * t) * exp(-t * (click.isLatch ? 55 : 190)) + 0.6 * sin(2 * .pi * pitch * 1.53 * t) * exp(-t * 230)
                let body = click.isLatch ? sin(2 * .pi * 120 * t) * exp(-t * 45) * 0.9 : 0
                out[start + k] += Float((noise * exp(-t * 850) * 0.5 + ring * 0.20 + body * 0.35) * click.strength * 0.26)
            }
        }
        if let thud {
            for k in 0..<Int(0.5 * rate) where Int(thud * rate) + k < count {
                let t = Double(k) / rate
                out[Int(thud * rate) + k] += Float(sin(2 * .pi * (92 - 60 * t) * t) * exp(-t * 11) * min(t * 90, 1) * 0.12)
            }
        }
        return buffer
    }
}

/// The real-time synthesis state. Touched only from the audio render thread after creation.
private final class OpeningSynth: @unchecked Sendable {
    let sampleRate: Double
    let length: Double
    let reduced: Bool
    private var frame = 0
    private var noise: UInt32 = 0x1234_5678
    private var nextClick = 0.12
    private var clickAge = 1.0
    private var phase = 0.0
    private var low = 0.0
    private var lower = 0.0

    init(sampleRate: Double, length: Double, reduced: Bool) {
        self.sampleRate = sampleRate
        self.length = length
        self.reduced = reduced
    }

    private func white() -> Double {
        noise ^= noise << 13
        noise ^= noise >> 17
        noise ^= noise << 5
        return Double(noise) / Double(UInt32.max) * 2 - 1
    }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    func render(frameCount: Int, into buffers: UnsafeMutableAudioBufferListPointer) {
        guard let channel = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        let dt = 1 / sampleRate
        for i in 0..<frameCount {
            let t = Double(frame) * dt
            frame += 1
            guard t < length else {
                channel[i] = 0
                continue
            }
            let fadeOut = Self.smooth(length, length - 0.6, t)
            // Motor: two low partials rising in pitch as the lamp warms.
            let spin = reduced ? Self.smooth(0, 0.6, t) : Self.smooth(0.05, 2.0, t)
            phase += 2 * .pi * (38 + 26 * spin) * dt
            let motor = (sin(phase) * 0.6 + sin(phase * 2.01) * 0.25) * 0.035 * spin * fadeOut

            // Clicks: a short filtered tick, quickening from ~5 to ~13 per second.
            if t >= nextClick, t < length - 0.5 {
                clickAge = 0
                nextClick = t + 1 / (5 + 8 * spin)
            }
            clickAge += dt
            let tick = clickAge < 0.006 ? white() * exp(-clickAge * 900) * 0.11 * (0.4 + 0.6 * spin) * fadeOut : 0

            // Curtains: low, soft noise swelling while the fabric travels.
            low += (white() - low) * 0.02
            lower += (low - lower) * 0.05
            let travel = reduced ? 0 : Self.smooth(0.6, 1.15, t) * Self.smooth(2.0, 1.4, t)
            let curtain = lower * 0.5 * travel

            channel[i] = Float(motor + tick + curtain)
        }
        for index in 1..<buffers.count {
            if let other = buffers[index].mData?.assumingMemoryBound(to: Float.self) {
                other.update(from: channel, count: frameCount)
            }
        }
    }
}
