import AVFoundation
import CoreGraphics
import Observation
import simd
import UIKit

/// A video FRAME may project onto the virtual cinema's screen.
///
/// Only sources FRAME owns or is authorized to stream directly can be projected. TMDB lists
/// trailers as YouTube or Vimeo keys, which must play in those services' own players instead;
/// they are never turned into a `CinemaSource`.
struct CinemaSource: Equatable, Sendable {
    enum Origin: Equatable, Sendable {
        /// A file shipped in the app that FRAME owns.
        case bundled(resource: String, fileExtension: String)
        /// A direct video file or HLS stream FRAME holds the rights to play.
        case authorizedURL(URL)
    }

    var origin: Origin
    var title: String
    /// A short note on what this is and where it's from, shown in the cinema.
    var credit: String

    var url: URL? {
        switch origin {
        case let .bundled(resource, fileExtension): Bundle.main.url(forResource: resource, withExtension: fileExtension)
        case let .authorizedURL(url): url
        }
    }
}

/// Plays one video for the virtual cinema.
///
/// The service is separate from the auditorium and the seat: the screen shows `player` through a
/// `VideoMaterial`, and changing seats only moves the camera, so playback never restarts. Call
/// `release()` when leaving the cinema to stop sound and free the decoder.
@MainActor
@Observable
final class CinemaPlaybackService {
    enum State: Equatable {
        case idle
        case loading
        /// Loaded and waiting to start.
        case ready
        case playing
        case paused
        /// Playing, but waiting for data.
        case buffering
        case ended
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var source: CinemaSource?
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    /// Width ÷ height of the video's picture, once it's known.
    private(set) var videoAspect: Double?
    private(set) var isMuted = false
    /// Increases with every video loaded, so the screen knows when to rebuild its picture.
    private(set) var loadID = 0
    /// The house lights are down: from the start of the show (or Play) until the video ends.
    /// Pausing keeps them down, as in a real cinema.
    private(set) var isShowing = false
    /// Why the last video couldn't play, in viewer terms.
    private(set) var failureIssue: CinemaTrailerIssue?

    /// Loading gives up after this long (a stalled connection), so the cinema can say so.
    static let loadTimeout: Duration = .seconds(20)

    /// The screen's average colour and brightness right now (0–1), sampled a few times a second
    /// while playing, for light spilling into the room. Not observed: the scene reads it each frame.
    @ObservationIgnored private(set) var screenColor = SIMD3<Float>(repeating: 1)
    @ObservationIgnored private(set) var screenLevel: Float = 0.5
    /// How loud the cinema plays at the current seat (0–1), before mute and the device volume.
    @ObservationIgnored private(set) var seatVolume: Float = 1

    @ObservationIgnored let player: AVPlayer
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []
    @ObservationIgnored private let audioSession: AVAudioSession?
    /// Reads tiny frames for the screen's colour, separately from playback. (An output attached to
    /// the projected item would starve RealityKit's `VideoMaterial` of frames.)
    @ObservationIgnored private var frameReader: AVAssetImageGenerator?
    @ObservationIgnored private var sampler: Task<Void, Never>?
    /// Whether to resume when an interruption (a call, Siri) ends.
    @ObservationIgnored private var resumeAfterInterruption = false
    /// The load in progress; a newer load or a timeout replaces it.
    @ObservationIgnored private var currentLoad: UUID?

    /// Screen colour samples per second while playing.
    static let samplesPerSecond: Double = 4

    init(player: AVPlayer = AVPlayer(), audioSession: AVAudioSession? = .sharedInstance()) {
        self.player = player
        self.audioSession = audioSession
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true
    }

    var hasVideo: Bool { source != nil && videoAspect != nil }
    var isPlaying: Bool { state == .playing || state == .buffering }
    var remaining: Double { max(0, duration - currentTime) }

    // MARK: Loading

    /// Loads a video and reads its picture shape and length. Doesn't start playback.
    func load(_ source: CinemaSource) async {
        tearDownItem()
        self.source = source
        state = .loading
        failureIssue = nil
        currentTime = 0
        duration = 0
        videoAspect = nil
        guard let url = source.url else {
            fail(.invalidSource)
            return
        }
        let token = UUID()
        currentLoad = token
        let timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.loadTimeout)
            guard !Task.isCancelled, let self, self.currentLoad == token, self.state == .loading else { return }
            self.currentLoad = nil
            self.fail(.temporaryNetwork)
        }
        defer { timeout.cancel() }
        let asset = AVURLAsset(url: url)
        do {
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                guard currentLoad == token else { return }
                fail(.unsupportedFormat)
                return
            }
            let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
            let shown = size.applying(transform)
            let length = try await asset.load(.duration)
            // A newer load (or the timeout) may have taken over while this one waited.
            guard currentLoad == token, self.source == source else { return }
            videoAspect = abs(shown.height) > 0 ? abs(Double(shown.width / shown.height)) : 16.0 / 9.0
            duration = length.seconds.isFinite ? length.seconds : 0
            let item = AVPlayerItem(asset: asset)
            // A 32×18 frame near the current time, a few times a second, for the screen's colour.
            // Nearby keyframes are close enough: the room's light is smoothed over 0.6 s anyway.
            let reader = AVAssetImageGenerator(asset: asset)
            reader.maximumSize = CGSize(width: 32, height: 18)
            reader.appliesPreferredTrackTransform = true
            reader.requestedTimeToleranceBefore = CMTime(seconds: 0.3, preferredTimescale: 600)
            reader.requestedTimeToleranceAfter = CMTime(seconds: 0.3, preferredTimescale: 600)
            frameReader = reader
            // System spatial audio (e.g. AirPods) may render the soundtrack; the mix itself is kept.
            item.allowedAudioSpatializationFormats = .monoStereoAndMultichannel
            observe(item)
            player.replaceCurrentItem(with: item)
            player.volume = seatVolume
            configureAudioSession()
            loadID += 1
            state = .ready
        } catch {
            guard currentLoad == token, self.source == source else { return }
            fail(TrailerIssueClassifier.issue(for: error))
        }
    }

    private func fail(_ issue: CinemaTrailerIssue) {
        failureIssue = issue
        state = .failed(issue.message)
        isShowing = false
    }

    // MARK: Controls

    func play() {
        guard player.currentItem != nil else { return }
        if state == .ended { seek(to: 0) }
        try? audioSession?.setActive(true)
        isShowing = true
        player.play()
        startSampling()
    }

    /// Starts the show: the house lights go down now; call `play()` once they have.
    func beginShow() {
        guard player.currentItem != nil else { return }
        isShowing = true
    }

    /// Sets how loud the cinema plays from a seat this far from the screen: a little louder near
    /// the front and a little quieter at the back, never more than a few decibels apart.
    func setSeat(distanceToScreen metres: Double) {
        seatVolume = Self.seatVolume(distanceToScreen: metres)
        player.volume = seatVolume
    }

    nonisolated static func seatVolume(distanceToScreen metres: Double) -> Float {
        guard metres.isFinite, metres > 0 else { return 0.9 }
        // Inverse fourth root of distance, around 12 m: about ±1.5 dB across a typical room.
        let level = 0.9 * pow(12 / metres, 0.25)
        return Float(min(1, max(0.75, level)))
    }

    func pause() {
        player.pause()
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    /// Back to the start, playing.
    func restart() {
        seek(to: 0)
        play()
    }

    func seek(to seconds: Double) {
        let clamped = min(max(0, seconds), duration > 0 ? duration : seconds)
        currentTime = clamped
        if state == .ended { state = .paused }
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        player.isMuted = muted
    }

    /// Stops playback, silences the cinema and frees the video. Call when leaving the cinema.
    func release() {
        currentLoad = nil
        failureIssue = nil
        tearDownItem()
        isShowing = false
        source = nil
        videoAspect = nil
        currentTime = 0
        duration = 0
        state = .idle
        try? audioSession?.setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Observation

    private func observe(_ item: AVPlayerItem) {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, time.seconds.isFinite else { return }
                self.currentTime = time.seconds
            }
        }
        observations.append(player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor [weak self] in self?.statusChanged(status) }
        })
        observations.append(item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let issue = item.error.map(TrailerIssueClassifier.issue(for:)) ?? .unsupportedFormat
            Task { @MainActor [weak self] in self?.fail(issue) }
        })
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = self.duration
                self.state = .ended
                // The show is over: the house lights come back up.
                self.isShowing = false
            }
        })
        // A call or Siri pauses the cinema; it resumes afterwards if the system says it may.
        tokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                guard let self else { return }
                if type == AVAudioSession.InterruptionType.began.rawValue {
                    self.resumeAfterInterruption = self.isPlaying
                    self.pause()
                } else if type == AVAudioSession.InterruptionType.ended.rawValue {
                    let shouldResume = AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
                    if shouldResume && self.resumeAfterInterruption { self.play() }
                    self.resumeAfterInterruption = false
                }
            }
        })
        // Unplugging headphones pauses, so sound never jumps to the speaker unexpectedly.
        tokens.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
            }
        })
        tokens.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        })
    }

    private func statusChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            state = .playing
            startSampling()
        case .waitingToPlayAtSpecifiedRate:
            state = .buffering
        case .paused:
            if state == .playing || state == .buffering { state = .paused }
        @unknown default:
            break
        }
    }

    private func configureAudioSession() {
        // Cinema sound plays even with the ring switch set to silent, like any video app.
        try? audioSession?.setCategory(.playback, mode: .moviePlayback)
    }

    // MARK: Screen colour

    private func startSampling() {
        guard sampler == nil, frameReader != nil else { return }
        sampler = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isPlaying, let reader = self.frameReader else { break }
                let time = self.player.currentTime()
                if let frame = try? await reader.image(at: time).image,
                   let sample = ScreenColorSampler.average(of: frame) {
                    self.screenColor = sample.color
                    self.screenLevel = sample.luminance
                }
                try? await Task.sleep(for: .seconds(1 / Self.samplesPerSecond))
            }
            self?.sampler = nil
        }
    }

    private func tearDownItem() {
        sampler?.cancel()
        sampler = nil
        frameReader?.cancelAllCGImageGeneration()
        frameReader = nil
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        observations.forEach { $0.invalidate() }
        observations = []
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        tokens = []
        player.replaceCurrentItem(with: nil)
    }
}

extension CinemaPlaybackService {
    /// "1:05" style times for the controls.
    nonisolated static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The average colour of a video frame, for light spilling from the screen into the room.
enum ScreenColorSampler {
    struct Sample: Equatable {
        /// Linear-ish RGB, 0–1.
        var color: SIMD3<Float>
        /// Relative luminance, 0–1.
        var luminance: Float
    }

    /// Averages a (small) frame on the CPU: it's drawn into a tiny sRGB bitmap and summed.
    static func average(of image: CGImage) -> Sample? {
        let width = min(image.width, 32), height = min(image.height, 32)
        guard width > 0, height > 0,
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let data = context.data
        else { return nil }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var sum = SIMD3<Float>(repeating: 0)
        for index in 0..<(width * height) {
            let offset = index * 4
            sum += SIMD3<Float>(Float(pixels[offset]), Float(pixels[offset + 1]), Float(pixels[offset + 2]))
        }
        let color = sum / Float(width * height * 255)
        let luminance = simd_dot(color, SIMD3<Float>(0.2126, 0.7152, 0.0722))
        return Sample(color: color, luminance: luminance)
    }
}
