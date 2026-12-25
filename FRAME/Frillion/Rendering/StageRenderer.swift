import CoreGraphics
import Foundation
import Metal
import simd

/// Everything one picture of FRILLION's stage depends on. Same value in, same picture out, so time
/// can be frozen, scrubbed and tested. Screen positions are in points from the top left.
struct StageFrame: Sendable {
    struct Reel: Sendable, Equatable {
        var center = SIMD2<Float>(195, 400)
        var radius: Float = 118
        var yaw: Float = -0.62
        var pitch: Float = 0.16
        var spin: Float = 0
        var z: Float = 0
        var dim: Float = 1
        /// How much film is wound on it, 0...1.
        var fill: Float = 0.62
        /// 1 takes the front plate off, so the wound film shows.
        var open: Float = 0
        /// Up to seven films wound on it: colour, and 0...1 developed.
        var sections: [SIMD4<Float>] = []
        /// 1 for the platinum reel of a perfect 700.
        var platinum: Float = 0
    }

    struct Strip: Sendable {
        var knots: [RibbonKnot] = []
        var width: Float = 0.25
        /// Travel along the strip, in film widths.
        var scroll: Float = 0
        var dim: Float = 1
        var sharpness: Float = 1
        var sway: Float = 1
        /// Artwork on one picture frame, and how far it has developed.
        var artFrame: Float = 0
        var artAmount: Float = 0
        /// Frames lit in the tier's colour as they're earned.
        var developedFrame: Float = -1000
        var developed: Float = 0
        /// Picture length along the strip, in film widths; a hint is one long picture.
        var picture: Float = Strip.cell
        /// How far the pictures are cleared to a dark window for text.
        var clear: Float = 0

        /// 35 mm film: four perforations to a picture.
        static let cell: Float = 0.1357 * 4
    }

    struct Flick: Sendable, Equatable {
        /// Where the feet stand.
        var foot = SIMD2<Float>(150, 300)
        var height: Float = 52
        var yaw: Float = -0.6
        var tilt: Float = 0
        var lean: Float = 0
        var lift: Float = 0
        var brow: Float = 0
        var focus: Float = 0
        var reelA: Float = 0
        var reelB: Float = 0
        var lens: Float = 1
        var tint = SIMD3<Float>(1, 0.72, 0.36)
        var opacity: Float = 1
        var z: Float = 0.45
    }

    struct Gear: Sendable {
        var center: SIMD2<Float>
        var radius: Float
        var spin: Float
        var teeth: Float
        var z: Float
        var dim: Float
        var brass: Bool
    }

    struct Matte: Sendable {
        var rect: CGRect
        var feather: Float
        var amount: Float
    }

    var size = CGSize(width: 390, height: 844)
    var time: Double = 0

    var reel: Reel? = Reel()
    var strips: [Strip] = []
    var gears: [Gear] = []
    var flick: Flick? = Flick()
    var mattes: [Matte] = []
    /// The hint's own piece of film, drawn in front of the mattes.
    var hint: Strip?

    /// Flick's beam: where it lands, how wide, how strong. It starts at the lens.
    var beamEnd = SIMD2<Float>(420, 330)
    var beamWidth = SIMD2<Float>(7, 74)
    var beam: Float = 1
    var lampOnFilm: Float = 1

    var key: Float = 1
    var fill: Float = 1
    var exposure: Float = 1
    var grain: Float = 0.055
    var metal: Float = 1
    var gloss: Float = 1
    var keySwing: Float = 0
    var sweep = SIMD2<Float>(-3, 0)

    var tier = SIMD3<Float>(1, 0.72, 0.36)
    var tierAmount: Float = 0
    var miss: Float = 0
    var progress: Float = 0
    /// Position (film widths along the strip), width and strength of the light in the perforations.
    var wave = SIMD3<Float>(0, 1, 0)

    /// Regions where motes fade so text stays clean.
    var quiet: [CGRect] = []
    var quietAmount: Float = 0.92
    var dust: Float = 1
    var dustSpeed: Float = 1
    var dustDensity: Float = 1

    /// Seconds into the curtain opening; nil once the curtains are away.
    var curtain: Double?
    var curtainVisible: Float = 1
    var footlight: Float = 1
}

enum StageError: Error { case unavailable }

/// Draws a `StageFrame` with Metal: real meshes, a depth buffer and 4x multisampling.
final class StageRenderer: @unchecked Sendable {
    static let format = MTLPixelFormat.bgra8Unorm_srgb
    static let samples = 4
    static let eyeDistance: Float = 4.2

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let gate = DispatchSemaphore(value: 3)

    private struct Uniforms {
        var vp = matrix_identity_float4x4
        var eye = SIMD4<Float>(), view = SIMD4<Float>(), beam = SIMD4<Float>(), beamB = SIMD4<Float>()
        var lamp = SIMD4<Float>(), light = SIMD4<Float>(), tier = SIMD4<Float>(), room = SIMD4<Float>()
        var quiet0 = SIMD4<Float>(), quiet1 = SIMD4<Float>(), quietB = SIMD4<Float>()
        var curtain = SIMD4<Float>(), wave = SIMD4<Float>(), sweep = SIMD4<Float>()
    }

    private struct Draw {
        var model = matrix_identity_float4x4
        var a = SIMD4<Float>(), b = SIMD4<Float>(), c = SIMD4<Float>(), d = SIMD4<Float>(1, 0, 1, 0)
    }

    private struct Mesh {
        let buffer: MTLBuffer
        let count: Int
    }

    private let plate, pack, part, film, curtain, room, floor, beamPipe, glow, dust, matte: MTLRenderPipelineState
    private let writeDepth, readDepth, noDepth: MTLDepthStencilState
    private let disc, packMesh, rim, hub, body, brow, barrel, glass, miniHub, bridge, roller, clothMesh: Mesh
    private let ribbonIndices: MTLBuffer
    private var ribbonBuffers: [MTLBuffer] = []
    private var ribbonSlot = 0
    private static let maxStrips = 4
    private let blank: MTLTexture
    /// The solved film's picture, set when a round is revealed.
    var artwork: MTLTexture?

    init(device: MTLDevice) throws {
        guard let queue = device.makeCommandQueue() else { throw StageError.unavailable }
        self.device = device
        self.queue = queue
        let options = MTLCompileOptions()
        let library = try device.makeLibrary(source: StageShaders.source, options: options)

        func pipeline(_ vertex: String, _ fragment: String, coverage: Bool = false, blend: Blend = .none) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.rasterSampleCount = Self.samples
            d.isAlphaToCoverageEnabled = coverage
            d.depthAttachmentPixelFormat = .depth32Float
            let color = d.colorAttachments[0]!
            color.pixelFormat = Self.format
            if blend != .none {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = blend == .add ? .one : .sourceAlpha
                color.destinationRGBBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
                color.sourceAlphaBlendFactor = .zero
                color.destinationAlphaBlendFactor = .one
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        plate = try pipeline("meshV", "plateF", coverage: true)
        pack = try pipeline("meshV", "packF")
        part = try pipeline("meshV", "partF")
        film = try pipeline("meshV", "filmF", coverage: true)
        curtain = try pipeline("curtainV", "curtainF")
        room = try pipeline("fullV", "roomF")
        floor = try pipeline("fullV", "floorF", blend: .over)
        beamPipe = try pipeline("beamV", "beamF", blend: .add)
        glow = try pipeline("glowV", "glowF", blend: .add)
        dust = try pipeline("dustV", "dustF", blend: .add)
        matte = try pipeline("matteV", "matteF", blend: .over)

        func depth(_ compare: MTLCompareFunction, write: Bool) throws -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = write
            guard let state = device.makeDepthStencilState(descriptor: d) else { throw StageError.unavailable }
            return state
        }
        writeDepth = try depth(.less, write: true)
        readDepth = try depth(.lessEqual, write: false)
        noDepth = try depth(.always, write: false)

        func upload(_ mesh: StageMesh) throws -> Mesh {
            guard let buffer = device.makeBuffer(bytes: mesh.vertices, length: mesh.vertices.count * MemoryLayout<StageVertex>.stride) else { throw StageError.unavailable }
            return Mesh(buffer: buffer, count: mesh.vertices.count)
        }
        disc = try upload(.disc())
        packMesh = try upload(StageParts.pack())
        rim = try upload(.ring(radius: 0.992, tube: 0.021, material: .brass))
        hub = try upload(StageParts.hub())
        body = try upload(StageParts.flickBody())
        brow = try upload(StageParts.flickBrow())
        barrel = try upload(StageParts.flickBarrel())
        glass = try upload(.glass(radius: 0.098))
        miniHub = try upload(StageParts.miniHub())
        bridge = try upload(StageParts.flickBridge())
        roller = try upload(StageParts.roller())
        clothMesh = try upload(.grid(240, 36))

        guard let indices = device.makeBuffer(bytes: Ribbon.indices, length: Ribbon.indices.count * 4) else { throw StageError.unavailable }
        ribbonIndices = indices
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(length: Ribbon.vertexCount * Self.maxStrips * MemoryLayout<StageVertex>.stride, options: .storageModeShared) else { throw StageError.unavailable }
            ribbonBuffers.append(buffer)
        }
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: t) else { throw StageError.unavailable }
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 20, count: 4), bytesPerRow: 4)
        blank = texture
    }

    private enum Blend { case none, add, over }

    // MARK: Projection

    /// The world point at depth `z` that appears at a screen point.
    static func world(_ p: SIMD2<Float>, z: Float, size: CGSize) -> SIMD3<Float> {
        let half = Float(size.width) / 2, k = (eyeDistance - z) / eyeDistance
        return SIMD3((p.x - half) / half * k, (Float(size.height) / 2 - p.y) / half * k, z)
    }

    static func screen(_ p: SIMD3<Float>, size: CGSize) -> SIMD2<Float> {
        let half = Float(size.width) / 2, k = eyeDistance / (eyeDistance - p.z)
        return SIMD2(half + p.x * k * half, Float(size.height) / 2 - p.y * k * half)
    }

    private static func camera(_ size: CGSize) -> simd_float4x4 {
        let aspect = Float(size.height / size.width), near: Float = 0.4, far: Float = 14, d = eyeDistance
        // x is ±1 at z = 0 whatever the screen's shape.
        return simd_float4x4(columns: (
            SIMD4(d, 0, 0, 0), SIMD4(0, d / aspect, 0, 0),
            SIMD4(0, 0, -far / (far - near), -1),
            SIMD4(0, 0, (d * far - far * near) / (far - near), d)
        ))
    }

    // MARK: Drawing

    func encode(_ f: StageFrame, pass: MTLRenderPassDescriptor, pixelScale: Float, buffer: MTLCommandBuffer) {
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u = Uniforms()
        u.vp = Self.camera(f.size)
        u.eye = SIMD4(0, 0, Self.eyeDistance, Float(f.time.truncatingRemainder(dividingBy: 7200)))
        u.view = SIMD4(Float(f.size.width), Float(f.size.height), Float(f.size.height / f.size.width), pixelScale)
        let flick = f.flick.map { FlickRig($0, size: f.size) }
        let lens = flick?.lensPoint ?? SIMD2(-100, -100)
        let flicker = 1 + 0.018 * sin(Float(f.time) * 9.1) + 0.012 * sin(Float(f.time) * 14.7 + 1)
        u.beam = SIMD4(lowHalf: lens, highHalf: f.beamEnd)
        u.beamB = SIMD4(f.beamWidth.x, f.beamWidth.y, flick == nil ? 0 : f.beam * flicker, 0)
        let tint = f.flick?.tint ?? SIMD3(1, 0.72, 0.36)
        u.lamp = SIMD4(tint, f.lampOnFilm)
        u.light = SIMD4(f.key, f.fill, f.exposure, f.grain)
        u.tier = SIMD4(f.tier, f.tierAmount)
        u.room = SIMD4(f.progress, f.miss, f.metal, f.gloss)
        func rect(_ i: Int) -> SIMD4<Float> {
            guard f.quiet.indices.contains(i) else { return SIMD4(-900, -900, 1, 1) }
            let r = f.quiet[i]
            return SIMD4(Float(r.minX), Float(r.minY), Float(r.width), Float(r.height))
        }
        u.quiet0 = rect(0)
        u.quiet1 = rect(1)
        u.quietB = SIMD4(f.quietAmount, f.quietAmount, f.dust, f.dustSpeed)
        u.curtain = SIMD4(Float(f.curtain ?? 99), f.curtainVisible, f.footlight, 1)
        u.wave = SIMD4(f.wave, 0)
        u.sweep = SIMD4(f.sweep.x, f.sweep.y, f.keySwing, 0)

        e.setFrontFacing(.counterClockwise)
        e.setCullMode(.none)
        e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)

        e.setDepthStencilState(noDepth)
        e.setRenderPipelineState(room)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        e.setDepthStencilState(writeDepth)
        for g in f.gears { gear(g, e, f.size) }
        if let reel = f.reel, reel.dim > 0.01 { draw(reel, e, f.size) }
        strips(f, e)

        e.setDepthStencilState(noDepth)
        for m in f.mattes where m.amount > 0.001 {
            var d = Draw()
            d.a = SIMD4(m.feather, 0, 0, m.amount)
            d.b = SIMD4(Float(m.rect.minX), Float(m.rect.minY), Float(m.rect.width), Float(m.rect.height))
            quad(matte, &d, e)
        }
        if let hint = f.hint {
            e.setDepthStencilState(writeDepth)
            ribbon(hint, slot: Self.maxStrips - 1, f, e)
        }
        if let flick, let pose = f.flick, pose.opacity > 0.01 {
            e.setDepthStencilState(writeDepth)
            draw(flick, pose, e)
        }
        e.setDepthStencilState(readDepth)
        if f.beam > 0.004, flick != nil {
            e.setRenderPipelineState(beamPipe)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        if let pose = f.flick, let flick, pose.lens > 0.01 {
            var d = Draw()
            d.a = SIMD4(pose.tint * 0.5, pose.lens * pose.opacity)
            d.b = SIMD4(flick.lensPoint.x, flick.lensPoint.y, pose.height * 0.62, 0)
            e.setDepthStencilState(noDepth)
            quad(glow, &d, e)
        }
        if f.dust > 0.01 {
            e.setDepthStencilState(noDepth)
            e.setRenderPipelineState(dust)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(70 * f.dustDensity))
        }
        if let t = f.curtain, f.curtainVisible > 0.001 {
            if t < 2.2 {
                e.setDepthStencilState(noDepth)
                e.setRenderPipelineState(floor)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            e.setDepthStencilState(writeDepth)
            e.setRenderPipelineState(curtain)
            for side: Float in [-1, 1] {
                var d = Draw()
                d.a.x = side
                e.setVertexBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
                e.setVertexBuffer(clothMesh.buffer, offset: 0, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: clothMesh.count)
            }
        }
        e.endEncoding()
    }

    private func quad(_ pipe: MTLRenderPipelineState, _ d: inout Draw, _ e: MTLRenderCommandEncoder) {
        e.setRenderPipelineState(pipe)
        e.setVertexBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
        e.setFragmentBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func mesh(_ mesh: Mesh, _ pipe: MTLRenderPipelineState, _ d: Draw, _ e: MTLRenderCommandEncoder) {
        var d = d
        e.setRenderPipelineState(pipe)
        e.setVertexBuffer(mesh.buffer, offset: 0, index: 0)
        e.setVertexBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
        e.setFragmentBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.count, instanceCount: max(1, Int(d.d.x)))
    }

    /// A spool: two cut plates with thickness, the wound film between them, rims and a spindle.
    private func spool(_ m: simd_float4x4, spin: Float, fill: Float, dim: Float, hero: Bool, open: Float = 0, sections: [SIMD4<Float>] = [], platinum: Float = 0, _ e: MTLRenderCommandEncoder) {
        let turned = m * .rotation(z: spin)
        let cuts = hero ? SIMD4<Float>(5, 0.355, 0.850, 0.058) : SIMD4<Float>(4, 0.34, 0.80, 0.085)
        let gap: Float = hero ? 0.125 : 0.16
        var plateDraw = Draw()
        plateDraw.a = hero ? SIMD4(0.40, 0.345, 0.275, 0.13) : SIMD4(0.46, 0.44, 0.42, 0.20)
        plateDraw.a = simd_mix(plateDraw.a, SIMD4(0.80, 0.80, 0.83, 0.09), SIMD4(repeating: platinum))
        plateDraw.b = cuts
        plateDraw.c = SIMD4(hero ? 0.058 : 0.07, 0, 0, hero ? 1 : 0)
        plateDraw.d = SIMD4(hero ? 9 : 4, hero ? 0.042 : 0.05, dim, 0)
        plateDraw.model = turned * .translation(0, 0, -gap)
        mesh(disc, plate, plateDraw, e)
        var film = Draw()
        film.model = turned * .translation(0, 0, gap * 0.62) * .scale(SIMD3(fill, fill, gap * 1.45))
        film.b = SIMD4(fill, gap * 0.38, 0, 0)
        film.c = cuts
        film.d = SIMD4(1, 0, dim, sections.isEmpty ? 0 : open)
        var films = Array((sections + Array(repeating: SIMD4<Float>(), count: 7)).prefix(7))
        e.setFragmentBytes(&films, length: MemoryLayout<SIMD4<Float>>.stride * 7, index: 3)
        mesh(packMesh, pack, film, e)
        plateDraw.model = turned * .translation(0, 0, gap)
        plateDraw.d.w = open
        if open < 0.99 { mesh(disc, plate, plateDraw, e) }
        var metal = Draw()
        metal.b.y = dim
        for z in [-gap - 0.018, gap - 0.018] {
            metal.model = turned * .translation(0, 0, z)
            mesh(rim, part, metal, e)
        }
        metal.model = turned * .translation(0, 0, gap)
        mesh(hero ? hub : miniHub, part, metal, e)
    }

    private func draw(_ r: StageFrame.Reel, _ e: MTLRenderCommandEncoder, _ size: CGSize) {
        let center = Self.world(r.center, z: r.z, size: size)
        let scale = r.radius / (Float(size.width) / 2) * (Self.eyeDistance - r.z) / Self.eyeDistance
        let m = simd_float4x4.translation(center) * .rotation(y: r.yaw) * .rotation(x: r.pitch) * .scale(SIMD3(repeating: scale))
        spool(m, spin: r.spin, fill: r.fill, dim: r.dim, hero: true, open: r.open, sections: r.sections, platinum: r.platinum, e)
    }

    private func gear(_ g: StageFrame.Gear, _ e: MTLRenderCommandEncoder, _ size: CGSize) {
        let center = Self.world(g.center, z: g.z, size: size)
        let scale = g.radius / (Float(size.width) / 2) * (Self.eyeDistance - g.z) / Self.eyeDistance
        var d = Draw()
        d.model = simd_float4x4.translation(center) * .rotation(y: -0.5) * .rotation(x: 0.12) * .scale(SIMD3(repeating: scale)) * .rotation(z: g.spin)
        d.a = g.brass ? SIMD4(0.62, 0.45, 0.23, 0.26) : SIMD4(0.40, 0.39, 0.39, 0.28)
        d.b = SIMD4(6, 0.30, 0.70, 0.07)
        d.c = SIMD4(0.05, g.teeth, 0.11, 0.3)
        d.d = SIMD4(6, 0.16, g.dim, 0)
        mesh(disc, plate, d, e)
        var metal = Draw()
        metal.b.y = g.dim
        metal.model = d.model
        mesh(miniHub, part, metal, e)
    }

    private func strips(_ f: StageFrame, _ e: MTLRenderCommandEncoder) {
        ribbonSlot = (ribbonSlot + 1) % ribbonBuffers.count
        for (i, strip) in f.strips.prefix(Self.maxStrips - 1).enumerated() { ribbon(strip, slot: i, f, e) }
    }

    private func ribbon(_ strip: StageFrame.Strip, slot: Int, _ f: StageFrame, _ e: MTLRenderCommandEncoder) {
        let stations = Ribbon.stations(strip.knots, width: strip.width, time: Float(f.time.truncatingRemainder(dividingBy: 7200)), sway: strip.sway)
        guard !stations.isEmpty, strip.dim > 0.01 else { return }
        let buffer = ribbonBuffers[ribbonSlot], offset = slot * Ribbon.vertexCount
        Ribbon.write(stations, width: strip.width, curl: 0.10, into: buffer.contents().bindMemory(to: StageVertex.self, capacity: Ribbon.vertexCount * Self.maxStrips) + offset)
        var d = Draw()
        d.a = SIMD4(strip.scroll, strip.sharpness, strip.dim, 0.55)
        d.b = SIMD4(strip.artFrame, artwork == nil ? 0 : strip.artAmount, strip.developedFrame, strip.developed)
        d.c = SIMD4(strip.picture, strip.clear, 0, 0)
        e.setRenderPipelineState(film)
        e.setFragmentTexture(artwork ?? blank, index: 0)
        e.setVertexBuffer(buffer, offset: offset * MemoryLayout<StageVertex>.stride, index: 0)
        e.setVertexBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
        e.setFragmentBytes(&d, length: MemoryLayout<Draw>.stride, index: 2)
        e.drawIndexedPrimitives(type: .triangle, indexCount: Ribbon.indices.count, indexType: .uint32, indexBuffer: ribbonIndices, indexBufferOffset: 0)
    }

    private func draw(_ rig: FlickRig, _ pose: StageFrame.Flick, _ e: MTLRenderCommandEncoder) {
        var d = Draw()
        d.a = SIMD4(pose.tint, pose.lens)
        d.b = SIMD4(pose.focus, pose.opacity, 0.8, 0)
        d.c = SIMD4(rig.lensWorld, 1)
        d.model = rig.root
        mesh(body, part, d, e)
        mesh(bridge, part, d, e)
        d.model = rig.brow
        mesh(brow, part, d, e)
        d.model = rig.barrel
        mesh(barrel, part, d, e)
        d.model = rig.glass
        mesh(glass, part, d, e)
        spool(rig.reelA, spin: pose.reelA, fill: 0.66, dim: pose.opacity, hero: false, e)
        spool(rig.reelB, spin: pose.reelB, fill: 0.50, dim: pose.opacity, hero: false, e)
    }

    // MARK: Pictures

    /// Renders one frame to an image (share cards, previews, evidence).
    func image(_ f: StageFrame, pixelScale: CGFloat) -> CGImage? {
        let w = Int(f.size.width * pixelScale), h = Int(f.size.height * pixelScale)
        func texture(_ format: MTLPixelFormat, samples: Int, usage: MTLTextureUsage, storage: MTLStorageMode) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            d.textureType = samples > 1 ? .type2DMultisample : .type2D
            d.sampleCount = samples
            d.usage = usage
            d.storageMode = storage
            return device.makeTexture(descriptor: d)
        }
        guard let color = texture(Self.format, samples: Self.samples, usage: .renderTarget, storage: .private),
              let resolve = texture(Self.format, samples: 1, usage: [.renderTarget, .shaderRead], storage: .shared),
              let depth = texture(.depth32Float, samples: Self.samples, usage: .renderTarget, storage: .private),
              let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = resolve
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        encode(f, pass: pass, pixelScale: Float(pixelScale), buffer: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        resolve.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Draws into a live view's pass and presents it, never more than three frames ahead.
    func present(_ f: StageFrame, pass: MTLRenderPassDescriptor, drawable: MTLDrawable, pixelScale: Float) {
        guard let buffer = queue.makeCommandBuffer() else { return }
        gate.wait()
        let gate = gate
        buffer.addCompletedHandler { _ in gate.signal() }
        encode(f, pass: pass, pixelScale: pixelScale, buffer: buffer)
        buffer.present(drawable)
        buffer.commit()
    }
}

// MARK: - Transforms

extension simd_float4x4 {
    static func translation(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 { translation(SIMD3(x, y, z)) }
    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }
    static func scale(_ s: SIMD3<Float>) -> simd_float4x4 { simd_float4x4(diagonal: SIMD4(s, 1)) }
    static func rotation(x a: Float) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, cos(a), sin(a), 0), SIMD4(0, -sin(a), cos(a), 0), SIMD4(0, 0, 0, 1)))
    }
    static func rotation(y a: Float) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(cos(a), 0, -sin(a), 0), SIMD4(0, 1, 0, 0), SIMD4(sin(a), 0, cos(a), 0), SIMD4(0, 0, 0, 1)))
    }
    static func rotation(z a: Float) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(cos(a), sin(a), 0, 0), SIMD4(-sin(a), cos(a), 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)))
    }
}
