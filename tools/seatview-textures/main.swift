// Generates the procedural textures for FRAME SeatView's representative auditorium.
//
// Every texture is painted from code here (noise, weaves, gradients, a painted landscape), so
// there are no downloaded assets and no licensing questions. Re-run after changing anything:
//
//   swiftc -O tools/seatview-textures/main.swift -o /tmp/seatview-textures
//   /tmp/seatview-textures FRAME/Resources/SeatView
//
// Output names are prefixed `seatview_` because synchronized folders copy resources flat into
// the app bundle.

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import simd
import UniformTypeIdentifiers

typealias RGB = SIMD3<Float>

// MARK: - Image buffer

struct Canvas {
    let width: Int
    let height: Int
    var pixels: [SIMD4<Float>]

    init(width: Int, height: Int, fill: SIMD4<Float> = [0, 0, 0, 1]) {
        self.width = width
        self.height = height
        pixels = Array(repeating: fill, count: width * height)
    }

    subscript(x: Int, y: Int) -> SIMD4<Float> {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    /// Calls `body` with normalized coordinates (u right, v down, both in [0, 1)) for every pixel.
    mutating func paint(_ body: (_ u: Float, _ v: Float, _ x: Int, _ y: Int) -> SIMD4<Float>) {
        for y in 0..<height {
            let v = Float(y) / Float(height)
            for x in 0..<width {
                pixels[y * width + x] = body(Float(x) / Float(width), v, x, y)
            }
        }
    }

    func cgImage() -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let p = simd_clamp(pixels[i], SIMD4(repeating: 0), SIMD4(repeating: 1))
            // Premultiplied for the context; ImageIO stores straight alpha in the PNG.
            bytes[i * 4 + 0] = UInt8((p.x * p.w * 255).rounded())
            bytes[i * 4 + 1] = UInt8((p.y * p.w * 255).rounded())
            bytes[i * 4 + 2] = UInt8((p.z * p.w * 255).rounded())
            bytes[i * 4 + 3] = UInt8((p.w * 255).rounded())
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
    }
}

func write(_ image: CGImage, _ name: String, to directory: URL) {
    let url = directory.appendingPathComponent("seatview_\(name).png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write \(url.path)") }
    print("wrote \(url.lastPathComponent) \(image.width)×\(image.height)")
}

func write(_ canvas: Canvas, _ name: String, to directory: URL) {
    write(canvas.cgImage(), name, to: directory)
}

// MARK: - Noise (tileable)

func hash(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
    var h = UInt32(truncatingIfNeeded: x) &* 374_761_393
    h = h &+ UInt32(truncatingIfNeeded: y) &* 668_265_263
    h = h &+ seed &* 2_246_822_519
    h = (h ^ (h >> 13)) &* 1_274_126_177
    h ^= h >> 16
    return Float(h & 0xFFFFFF) / Float(0x1000000)
}

func wrap(_ i: Int, _ period: Int) -> Int { ((i % period) + period) % period }

func fade(_ t: Float) -> Float { t * t * t * (t * (t * 6 - 15) + 10) }

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func mix(_ a: RGB, _ b: RGB, _ t: Float) -> RGB { a + (b - a) * t }

func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = min(max((x - e0) / (e1 - e0), 0), 1)
    return t * t * (3 - 2 * t)
}

/// Value noise over a lattice that repeats every `period` cells.
func valueNoise(_ x: Float, _ y: Float, period: Int, seed: UInt32) -> Float {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let tx = fade(x - Float(xi)), ty = fade(y - Float(yi))
    let x0 = wrap(xi, period), x1 = wrap(xi + 1, period)
    let y0 = wrap(yi, period), y1 = wrap(yi + 1, period)
    let a = mix(hash(x0, y0, seed), hash(x1, y0, seed), tx)
    let b = mix(hash(x0, y1, seed), hash(x1, y1, seed), tx)
    return mix(a, b, ty)
}

/// Fractal noise for normalized coordinates; tiles over [0, 1)².
func fbm(_ u: Float, _ v: Float, base: Int, octaves: Int, seed: UInt32, persistence: Float = 0.5) -> Float {
    var total: Float = 0, amplitude: Float = 1, norm: Float = 0
    var period = base
    for octave in 0..<octaves {
        total += amplitude * valueNoise(u * Float(period), v * Float(period), period: period, seed: seed &+ UInt32(octave) &* 101)
        norm += amplitude
        amplitude *= persistence
        period *= 2
    }
    return total / norm
}

/// One-dimensional fractal noise (not tiled), for ridgelines.
func fbm1(_ x: Float, octaves: Int, seed: UInt32) -> Float {
    var total: Float = 0, amplitude: Float = 1, norm: Float = 0, frequency: Float = 1
    for octave in 0..<octaves {
        let p = x * frequency
        let i = Int(floor(p))
        let t = fade(p - Float(i))
        total += amplitude * mix(hash(i, 7, seed &+ UInt32(octave)), hash(i + 1, 7, seed &+ UInt32(octave)), t)
        norm += amplitude
        amplitude *= 0.5
        frequency *= 2
    }
    return total / norm
}

/// Distances to the nearest and second-nearest feature points of a tiled cellular grid.
func worley(_ u: Float, _ v: Float, cells: Int, seed: UInt32) -> (f1: Float, f2: Float) {
    let x = u * Float(cells), y = v * Float(cells)
    let xi = Int(floor(x)), yi = Int(floor(y))
    var f1: Float = 9, f2: Float = 9
    for dy in -1...1 {
        for dx in -1...1 {
            let cx = xi + dx, cy = yi + dy
            let wx = wrap(cx, cells), wy = wrap(cy, cells)
            let px = Float(cx) + hash(wx, wy, seed)
            let py = Float(cy) + hash(wx, wy, seed &+ 17)
            let d = ((px - x) * (px - x) + (py - y) * (py - y)).squareRoot()
            if d < f1 { f2 = f1; f1 = d } else if d < f2 { f2 = d }
        }
    }
    return (f1, f2)
}

// MARK: - Height → normal map

func normalMap(size: Int, strength: Float, height: (_ u: Float, _ v: Float) -> Float) -> Canvas {
    var heights = [Float](repeating: 0, count: size * size)
    for y in 0..<size {
        for x in 0..<size {
            heights[y * size + x] = height(Float(x) / Float(size), Float(y) / Float(size))
        }
    }
    func h(_ x: Int, _ y: Int) -> Float { heights[wrap(y, size) * size + wrap(x, size)] }
    var canvas = Canvas(width: size, height: size)
    for y in 0..<size {
        for x in 0..<size {
            let dx = (h(x + 1, y - 1) + 2 * h(x + 1, y) + h(x + 1, y + 1)) - (h(x - 1, y - 1) + 2 * h(x - 1, y) + h(x - 1, y + 1))
            let dy = (h(x - 1, y + 1) + 2 * h(x, y + 1) + h(x + 1, y + 1)) - (h(x - 1, y - 1) + 2 * h(x, y - 1) + h(x + 1, y - 1))
            let n = simd_normalize(SIMD3<Float>(-dx * strength, dy * strength, 1))
            canvas[x, y] = SIMD4(n * 0.5 + 0.5, 1)
        }
    }
    return canvas
}

// MARK: - Weaves

/// A plain weave: `threads` threads each way per tile (even, so it tiles).
func weaveHeight(_ u: Float, _ v: Float, threads: Int, fuzz: Float, seed: UInt32) -> Float {
    let n = Float(threads)
    let fu = u * n - floor(u * n), fv = v * n - floor(v * n)
    let i = floor(u * n), j = floor(v * n)
    let acrossWarp = pow(sin(.pi * fu), 0.7)
    let acrossWeft = pow(sin(.pi * fv), 0.7)
    let warpLift = 0.5 + 0.5 * cos(.pi * (v * n + i))
    let weftLift = 0.5 + 0.5 * cos(.pi * (u * n + j + 1))
    let warp = acrossWarp * (0.55 + 0.45 * warpLift)
    let weft = acrossWeft * (0.55 + 0.45 * weftLift)
    return max(warp, weft) + fuzz * fbm(u, v, base: threads / 2, octaves: 3, seed: seed)
}

// MARK: - Textures

func fabricNormal() -> Canvas {
    normalMap(size: 512, strength: 1.4) { u, v in
        weaveHeight(u, v, threads: 48, fuzz: 0.35, seed: 3)
    }
}

/// Velvet pile: soft light and dark patches where the nap lies differently.
func fabricColor() -> Canvas {
    var canvas = Canvas(width: 512, height: 512)
    canvas.paint { u, v, _, _ in
        let patches = fbm(u, v, base: 1, octaves: 5, seed: 11)
        let crush = fbm(u, v * 0.5 + 0.25, base: 8, octaves: 3, seed: 29)
        let value = 0.78 + 0.18 * smoothstep(0.25, 0.75, patches) + 0.06 * (crush - 0.5)
        return SIMD4(RGB(repeating: value), 1)
    }
    return canvas
}

func leatherNormal() -> Canvas {
    normalMap(size: 512, strength: 2.2) { u, v in
        let cell = worley(u, v, cells: 40, seed: 5)
        let pebble = smoothstep(0, 0.32, cell.f2 - cell.f1)
        return pebble * 0.8 + 0.2 * fbm(u, v, base: 32, octaves: 2, seed: 9)
    }
}

func acousticNormal() -> Canvas {
    normalMap(size: 512, strength: 1.0) { u, v in
        weaveHeight(u, v, threads: 24, fuzz: 0.5, seed: 13)
    }
}

/// A classic cinema carpet: dark ground, a small lattice of burgundy diamonds with gold centres,
/// and multicoloured fibre flecks.
func carpetColor() -> Canvas {
    let ground = RGB(0.085, 0.05, 0.06)
    let burgundy = RGB(0.24, 0.055, 0.075)
    let gold = RGB(0.36, 0.25, 0.11)
    let teal = RGB(0.05, 0.12, 0.13)
    var canvas = Canvas(width: 1024, height: 1024)
    canvas.paint { u, v, _, _ in
        let motifs: Float = 6
        let mu = u * motifs, mv = v * motifs
        // Diamonds on a staggered lattice.
        let row = floor(mv)
        let shifted = mu + (Int(row) % 2 == 0 ? 0 : 0.5)
        let cu = shifted - floor(shifted) - 0.5, cv = mv - row - 0.5
        let diamond = abs(cu) + abs(cv)
        var color = ground
        color = mix(color, burgundy, 1 - smoothstep(0.30, 0.33, diamond))
        color = mix(color, ground, 1 - smoothstep(0.20, 0.23, diamond))
        color = mix(color, gold, 1 - smoothstep(0.07, 0.10, diamond))
        // Swirling teal veins between motifs.
        let warp = fbm(u, v, base: 4, octaves: 4, seed: 41)
        let vein = abs(sin((u + warp * 0.35) * .pi * 2 * motifs))
        color = mix(color, teal, (1 - smoothstep(0.0, 0.08, vein)) * 0.3 * smoothstep(0.30, 0.45, diamond))
        // Fibre flecks.
        let fleck = hash(Int(u * 1024), Int(v * 1024), 77)
        if fleck > 0.985 { color = mix(color, gold, 0.6) } else if fleck < 0.012 { color = mix(color, burgundy * 1.6, 0.7) }
        let fibre = 0.82 + 0.36 * fbm(u, v, base: 128, octaves: 2, seed: 53)
        return SIMD4(color * fibre, 1)
    }
    return canvas
}

func carpetNormal() -> Canvas {
    normalMap(size: 512, strength: 1.8) { u, v in
        0.7 * fbm(u, v, base: 64, octaves: 3, seed: 61) + 0.3 * hash(Int(u * 512), Int(v * 512), 67)
    }
}

/// Dark lacquered wood with vertical grain.
func woodColor() -> Canvas {
    let dark = RGB(0.075, 0.042, 0.026)
    let light = RGB(0.19, 0.11, 0.065)
    var canvas = Canvas(width: 512, height: 512)
    canvas.paint { u, v, _, _ in
        let warp = fbm(u, v, base: 2, octaves: 4, seed: 71)
        let t = u * 12 + warp * 2.5
        let ring = t - floor(t)
        let grain = smoothstep(0.0, 0.55, ring) * (1 - smoothstep(0.75, 1.0, ring))
        let streak = fbm(u * 1, v, base: 16, octaves: 3, seed: 73)
        var color = mix(dark, light, grain * 0.75 + streak * 0.25)
        color *= 0.9 + 0.2 * fbm(u, v, base: 64, octaves: 2, seed: 79)
        return SIMD4(color, 1)
    }
    return canvas
}

/// A painted dusk landscape for the screen: sky, sun, clouds and layered hills. Original art, not
/// a frame from any film.
func screenStill() -> Canvas {
    let width = 2048, height = 857
    let aspect = Float(width) / Float(height)
    var canvas = Canvas(width: width, height: height)
    canvas.paint { u, v, x, y in
        SIMD4(screenPixel(u: u, v: v, x: x, y: y, aspect: aspect), 1)
    }
    return canvas
}

struct HillLayer {
    let base: Float
    let amplitude: Float
    let frequency: Float
    let seed: UInt32
    let color: RGB
}

let hillLayers: [HillLayer] = [
    HillLayer(base: 0.555, amplitude: 0.07, frequency: 3.0, seed: 101, color: RGB(0.52, 0.37, 0.44)),
    HillLayer(base: 0.62, amplitude: 0.09, frequency: 2.2, seed: 103, color: RGB(0.29, 0.19, 0.27)),
    HillLayer(base: 0.72, amplitude: 0.11, frequency: 1.6, seed: 107, color: RGB(0.11, 0.075, 0.10)),
    HillLayer(base: 0.86, amplitude: 0.08, frequency: 1.1, seed: 109, color: RGB(0.045, 0.035, 0.045)),
]

func skyColor(v: Float, horizon: Float) -> RGB {
    let skyTop = RGB(0.09, 0.15, 0.27)
    let skyMid = RGB(0.45, 0.37, 0.48)
    let skyLow = RGB(0.99, 0.67, 0.38)
    let s: Float = min(v / horizon, 1)
    if s < 0.55 { return mix(skyTop, skyMid, smoothstep(0, 0.55, s)) }
    return mix(skyMid, skyLow, smoothstep(0.55, 1, s))
}

func screenPixel(u: Float, v: Float, x: Int, y: Int, aspect: Float) -> RGB {
    let horizon: Float = 0.6
    let sunU: Float = 0.63, sunV: Float = 0.55
    var color = skyColor(v: v, horizon: horizon)

    // Sun and glow.
    let du: Float = (u - sunU) * aspect
    let dv: Float = v - sunV
    let d2: Float = du * du + dv * dv
    let distance: Float = d2.squareRoot()
    let wideGlow: Float = exp(-d2 / 0.02) * 0.55
    let tightGlow: Float = exp(-d2 / 0.002) * 0.6
    color += RGB(1.0, 0.62, 0.32) * wideGlow
    color += RGB(1.0, 0.85, 0.6) * tightGlow
    if distance < 0.032 {
        color = mix(color, RGB(1.0, 0.95, 0.82), smoothstep(0.032, 0.026, distance))
    }

    // Clouds: stretched noise lit from below.
    if v < horizon {
        let cloud: Float = fbm(u * 0.5, v * 2.2, base: 3, octaves: 5, seed: 91)
        let band: Float = smoothstep(0.08, 0.3, v) * (1 - smoothstep(0.45, 0.58, v))
        let density: Float = smoothstep(0.55, 0.75, cloud) * band
        let lit = mix(RGB(0.55, 0.32, 0.42), RGB(1.0, 0.62, 0.45), smoothstep(0.2, 0.55, v))
        color = mix(color, lit, density * 0.75)
    }

    // Hills, far to near.
    for layer in hillLayers {
        let n: Float = fbm1(u * layer.frequency * 4 + Float(layer.seed), octaves: 5, seed: layer.seed)
        let ridge: Float = layer.base - layer.amplitude * n
        guard v > ridge else { continue }
        let depthShade: Float = smoothstep(ridge, ridge + 0.25, v)
        var hill = mix(layer.color * 1.12, layer.color * 0.8, depthShade)
        let rim: Float = (1 - smoothstep(0, 0.012, v - ridge)) * 0.25 * (1 - abs(u - sunU))
        hill += RGB(1.0, 0.6, 0.35) * rim
        color = hill
    }

    // Grain and vignette.
    let grain: Float = (hash(x, y, 113) - 0.5) * 0.035
    let vu: Float = (u - 0.5) * 2
    let vv: Float = (v - 0.5) * 2
    let vignette: Float = 1 - 0.28 * min(1, vu * vu * 0.6 + vv * vv * 0.8)
    return color * vignette + RGB(repeating: grain)
}

func exitSign() -> CGImage {
    let width = 256, height = 112
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0.03, green: 0.05, blue: 0.04, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setStrokeColor(CGColor(red: 0.15, green: 0.5, blue: 0.25, alpha: 1))
    context.setLineWidth(4)
    context.stroke(CGRect(x: 6, y: 6, width: width - 12, height: height - 12))
    let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 70, nil)
    let green = CGColor(red: 0.35, green: 1.0, blue: 0.55, alpha: 1)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): green,
        NSAttributedString.Key(kCTKernAttributeName as String): 6,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "EXIT", attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.setShadow(offset: .zero, blur: 10, color: green)
    context.textPosition = CGPoint(x: (CGFloat(width) - bounds.width) / 2 - bounds.minX, y: (CGFloat(height) - bounds.height) / 2 - bounds.minY)
    CTLineDraw(line, context)
    return context.makeImage()!
}

/// The International Symbol of Access, white on blue.
func wheelchairDecal() -> CGImage {
    let size = 256
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    // Opaque: painted on the floor as a square.
    context.setFillColor(CGColor(red: 0.08, green: 0.28, blue: 0.6, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setStrokeColor(CGColor(gray: 0.95, alpha: 1))
    context.setLineWidth(6)
    context.stroke(CGRect(x: 14, y: 14, width: size - 28, height: size - 28))
    context.setStrokeColor(CGColor(gray: 0.95, alpha: 1))
    context.setFillColor(CGColor(gray: 0.95, alpha: 1))
    context.setLineCap(.round)
    context.setLineJoin(.round)
    // Head.
    context.fillEllipse(in: CGRect(x: 104, y: 186, width: 30, height: 30))
    // Torso, seat, leg.
    context.setLineWidth(17)
    context.move(to: CGPoint(x: 118, y: 172))
    context.addLine(to: CGPoint(x: 112, y: 118))
    context.addLine(to: CGPoint(x: 160, y: 118))
    context.addLine(to: CGPoint(x: 180, y: 70))
    context.addLine(to: CGPoint(x: 200, y: 76))
    context.strokePath()
    // Arm.
    context.setLineWidth(13)
    context.move(to: CGPoint(x: 116, y: 152))
    context.addLine(to: CGPoint(x: 152, y: 152))
    context.strokePath()
    // Wheel.
    context.setLineWidth(14)
    context.addArc(center: CGPoint(x: 112, y: 96), radius: 46, startAngle: .pi * 0.62, endAngle: .pi * 2.28, clockwise: false)
    context.strokePath()
    return context.makeImage()!
}

/// A soft radial falloff (in colour and alpha); tinted by its material.
func glow() -> Canvas {
    var canvas = Canvas(width: 128, height: 128)
    canvas.paint { u, v, _, _ in
        let d = simd_length(SIMD2(u - 0.5, v - 0.5)) * 2
        let a = exp(-d * d * 4.5) * (1 - smoothstep(0.85, 1.0, d))
        // Colour channels carry the alpha too, so the falloff works whichever channel a
        // material reads for opacity.
        return SIMD4(a, a, a, a)
    }
    return canvas
}

/// A soft rounded rectangle (in colour and alpha), for contact shadows under seats. Materials
/// tint it black.
func contactShadow() -> Canvas {
    var canvas = Canvas(width: 256, height: 128)
    canvas.paint { u, v, _, _ in
        let du = smoothstep(0, 0.12, u) * smoothstep(0, 0.12, 1 - u)
        let dv = smoothstep(0, 0.35, v) * smoothstep(0, 0.35, 1 - v)
        let a = du * dv
        return SIMD4(a, a, a, a)
    }
    return canvas
}

/// Fading from opaque at the top to clear at the bottom (in colour and alpha), for ambient
/// occlusion along corners. Materials tint it black.
func cornerFade() -> Canvas {
    var canvas = Canvas(width: 16, height: 128)
    canvas.paint { _, v, _, _ in
        let a = pow(1 - v, 2.2)
        return SIMD4(a, a, a, a)
    }
    return canvas
}

/// An equirectangular environment of the dark auditorium for image-based lighting: the bright
/// screen ahead (centre of the image), warm sconces to the sides, near-black elsewhere.
func environment(screen: Canvas) -> Canvas {
    let width = 1024, height = 512
    var canvas = Canvas(width: width, height: height)
    canvas.paint { u, v, _, _ in
        let azimuth = (u - 0.5) * 2 * .pi           // 0 straight ahead
        let elevation = (0.5 - v) * .pi             // +π/2 up
        var color = elevation < 0 ? RGB(0.05, 0.034, 0.032) : RGB(0.03, 0.027, 0.032)
        // Screen: ±34° wide, from +3° to +22° up.
        let halfWidth: Float = 34 * .pi / 180
        let bottom: Float = 3 * .pi / 180, top: Float = 22 * .pi / 180
        if abs(azimuth) < halfWidth, elevation > bottom, elevation < top {
            let su = (azimuth + halfWidth) / (2 * halfWidth)
            let sv = 1 - (elevation - bottom) / (top - bottom)
            let px = screen[min(screen.width - 1, Int(su * Float(screen.width))), min(screen.height - 1, Int(sv * Float(screen.height)))]
            color = RGB(px.x, px.y, px.z)
        } else {
            // Spill around the screen.
            let dx = max(0, abs(azimuth) - halfWidth), dy = max(0, max(bottom - elevation, elevation - top))
            color += RGB(0.5, 0.42, 0.4) * exp(-(dx * dx + dy * dy) / 0.02) * 0.25
        }
        // Sconces along both side walls.
        for side: Float in [-1, 1] {
            for offset: Float in [-0.6, 0, 0.6] {
                let a = side * .pi / 2 + offset
                let dx = azimuth - a, dy = elevation - 0.18
                color += RGB(1.0, 0.62, 0.32) * exp(-(dx * dx * 30 + dy * dy * 60)) * 0.35
            }
        }
        // Aisle lights along the floor.
        color += RGB(1.0, 0.6, 0.3) * exp(-pow(elevation + 0.35, 2) * 80) * 0.05
        return SIMD4(color, 1)
    }
    return canvas
}

// MARK: - Main

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    print("usage: seatview-textures <output directory>")
    exit(1)
}
let output = URL(fileURLWithPath: arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let still = screenStill()
write(still, "screen", to: output)
write(environment(screen: still), "environment", to: output)
write(fabricNormal(), "fabric_normal", to: output)
write(fabricColor(), "fabric_color", to: output)
write(leatherNormal(), "leather_normal", to: output)
write(acousticNormal(), "acoustic_normal", to: output)
write(carpetColor(), "carpet_color", to: output)
write(carpetNormal(), "carpet_normal", to: output)
write(woodColor(), "wood_color", to: output)
write(exitSign(), "exit", to: output)
write(wheelchairDecal(), "wheelchair", to: output)
write(glow(), "glow", to: output)
write(contactShadow(), "contact_shadow", to: output)
write(cornerFade(), "corner_fade", to: output)
