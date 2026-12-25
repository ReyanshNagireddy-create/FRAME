import MetalKit
import Observation
import QuartzCore
import SwiftUI

/// The live stage: one clock and one director, shared by the 3D scene and the SwiftUI interface
/// over it, so the counter, lettering, film, sound and haptics all read the same moment.
@MainActor
@Observable
final class StageModel {
    /// The scene can draw. Until then the screen stays as dark as the opening's first frame.
    private(set) var isReady = false
    /// This device can't draw the scene; the game plays on over a plain backdrop.
    private(set) var hasFailed = false

    /// When the day's curtains began, for the title over them. nil once it's all settled.
    var openingStart: Double? { didSet { director.openingStart = openingStart } }
    /// An award's film is still running.
    private(set) var isMoving = false

    /// Changes here don't re-render SwiftUI: the scene reads it every frame.
    @ObservationIgnored var director = StageDirector()
    @ObservationIgnored private(set) var renderer: StageRenderer?
    /// The interface is being scrolled, so the film follows it exactly rather than easing.
    @ObservationIgnored var isScrolling = false
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var movementTask: Task<Void, Never>?

    var now: Double { CACurrentMediaTime() }

    /// Compiled once for the app's lifetime, away from the main thread.
    private static let shared = Task.detached(priority: .utility) { () -> StageRenderer? in
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return try? StageRenderer(device: device)
    }

    func load() async {
        guard renderer == nil, !hasFailed else { return }
        if let shared = await Self.shared.value {
            renderer = shared
            isReady = true
        } else {
            hasFailed = true
        }
    }

    /// Keeps the scene's idea of where things are in step with the interface.
    func place(_ change: (inout StageLayout) -> Void) {
        var layout = director.layout
        change(&layout)
        director.set(layout: layout, at: now, animated: !isScrolling && layout.size == director.layout.size)
    }

    // MARK: Awards

    /// Runs an award from the total before it. The score is already saved; this only shows it.
    func beginAward(from: Int, tier: PerformanceTier, animated: Bool) {
        let t = now
        director.leaveStart = nil
        director.advance = FilmAdvance(start: animated ? t : t - 100, from: from, tier: tier)
        director.set(mood: tier == .unexposed ? .miss : .correct(tier), at: animated ? t : t - 100)
        director.set(mode: .result, at: t, animated: animated)
        movementTask?.cancel()
        isMoving = animated
        guard animated, let end = director.advance?.end else { return }
        movementTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.director.reduceMotion == true ? 0.5 : max(end, t + 1.1) - t + 0.12))
            if !Task.isCancelled { self?.isMoving = false }
        }
    }

    /// A tap: the film lands where it was going, and the answer stays.
    func finishMovement() {
        guard isMoving else { return }
        movementTask?.cancel()
        isMoving = false
        director.finishMovement(at: now)
        FrillionSound.shared.stop()
    }

    func endAward(score: Int) {
        movementTask?.cancel()
        isMoving = false
        director.leaveStart = now
        director.score = score
        director.set(mood: .idle, at: now)
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { self?.clearArtwork() }
        }
    }

    /// The total on screen: counting while film runs, then the saved score.
    func total(_ saved: Int) -> Int { isMoving ? director.advance?.total(at: now) ?? saved : saved }

    /// Fetches the solved film's picture. Called only once the answer is showing.
    func showArtwork(_ url: URL?) {
        clearArtwork()
        guard let url, let renderer else { return }
        artworkTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled else { return }
            let options: [MTKTextureLoader.Option: Any] = [.SRGB: true, .generateMipmaps: true, .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue]
            guard let texture = try? await MTKTextureLoader(device: renderer.device).newTexture(data: data, options: options), !Task.isCancelled, let self else { return }
            renderer.artwork = texture
            self.director.artworkStart = self.now
        }
    }

    func clearArtwork() {
        artworkTask?.cancel()
        artworkTask = nil
        director.artworkStart = nil
        renderer?.artwork = nil
    }

    func frame(_ size: CGSize) -> StageFrame { director.frame(at: now, size: size) }
}

/// The 3D scene. Draws only while its tab is showing and the app is in front.
struct StageView: UIViewRepresentable {
    let model: StageModel
    var isRunning: Bool
    var graphics: FrillionGraphicsMode

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> StageMetalView {
        let view = StageMetalView(frame: .zero, device: model.renderer?.device ?? MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = StageRenderer.format
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = StageRenderer.samples
        #if !targetEnvironment(simulator)
        // Depth is only needed while the one pass runs, so it never leaves the GPU's tile memory.
        view.depthStencilStorageMode = .memoryless
        #endif
        view.clearColor = MTLClearColorMake(0.0021, 0.0024, 0.0033, 1)
        view.autoResizeDrawable = false
        view.isUserInteractionEnabled = false
        view.isOpaque = true
        view.backgroundColor = UIColor(FrillionTheme.obsidian)
        view.delegate = context.coordinator
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: StageMetalView, context: Context) {
        view.resolution = graphics.resolution
        view.preferredFramesPerSecond = graphics == .minimal ? 30 : 60
        view.isPaused = !isRunning || model.renderer == nil
        model.director.detail = Float(graphics.particleScale)
        view.setNeedsLayout()
    }

    static func dismantleUIView(_ view: StageMetalView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        let model: StageModel

        init(model: StageModel) { self.model = model }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let renderer = model.renderer, view.bounds.width > 1, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
            renderer.present(model.frame(view.bounds.size), pass: pass, drawable: drawable, pixelScale: Float(view.drawableSize.width / view.bounds.width))
        }
    }
}

final class StageMetalView: MTKView {
    /// Pixels per point to draw at.
    var resolution = 2.5

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = min(resolution, window?.screen.scale ?? 3)
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size != drawableSize { drawableSize = size }
    }
}
