import Foundation
import simd

/// A vertex as the shaders read it: position, normal, uv, material.
struct StageVertex {
    var px, py, pz, nx, ny, nz, u, v, m: Float

    init(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: SIMD2<Float> = .zero, _ m: Float = 0) {
        (px, py, pz, nx, ny, nz, u, v, self.m) = (p.x, p.y, p.z, n.x, n.y, n.z, uv.x, uv.y, m)
    }
}

/// What a part is made of; matches `material` in the shaders.
enum StageMaterial: Float {
    case brass = 1, gunmetal, steel, rubber, glass, graphite, enamel
}

struct StageMesh {
    var vertices: [StageVertex] = []

    mutating func triangle(_ a: StageVertex, _ b: StageVertex, _ c: StageVertex) { vertices += [a, b, c] }
    mutating func quad(_ a: StageVertex, _ b: StageVertex, _ c: StageVertex, _ d: StageVertex) { vertices += [a, b, c, a, c, d] }

    mutating func append(_ other: StageMesh, _ t: simd_float4x4 = matrix_identity_float4x4) {
        vertices += other.vertices.map { v in
            let p = t * SIMD4(v.px, v.py, v.pz, 1), n = t * SIMD4(v.nx, v.ny, v.nz, 0)
            var out = v
            (out.px, out.py, out.pz) = (p.x, p.y, p.z)
            let l = max(simd_length(SIMD3(n.x, n.y, n.z)), 1e-6)
            (out.nx, out.ny, out.nz) = (n.x / l, n.y / l, n.z / l)
            return out
        }
    }

    /// A flat disc in the xy plane, slightly oversized so the shader can cut its exact outline.
    static func disc(radius: Float = 1.03, segments: Int = 72, material: StageMaterial = .steel) -> StageMesh {
        var mesh = StageMesh()
        let n = SIMD3<Float>(0, 0, 1)
        for i in 0..<segments {
            let a = Float(i) / Float(segments) * 2 * .pi, b = Float(i + 1) / Float(segments) * 2 * .pi
            let p = SIMD2(cos(a), sin(a)) * radius, q = SIMD2(cos(b), sin(b)) * radius
            mesh.triangle(.init(.zero, n, .zero, material.rawValue), .init(SIMD3(p, 0), n, p, material.rawValue), .init(SIMD3(q, 0), n, q, material.rawValue))
        }
        return mesh
    }

    /// A shape turned on a lathe about z, from (radius, z) points listed centre to back. Creases
    /// sharper than about 35° stay crisp.
    static func lathe(_ profile: [SIMD2<Float>], segments: Int = 48, material: StageMaterial) -> StageMesh {
        var normals: [(SIMD2<Float>, SIMD2<Float>)] = []
        let faces = zip(profile, profile.dropFirst()).map { a, b -> SIMD2<Float> in
            let d = simd_normalize(b - a)
            return SIMD2(-d.y, d.x)
        }
        for i in faces.indices {
            let before = i > 0 ? faces[i - 1] : faces[i], after = i + 1 < faces.count ? faces[i + 1] : faces[i]
            let start = simd_dot(before, faces[i]) > 0.82 ? simd_normalize(before + faces[i]) : faces[i]
            let end = simd_dot(after, faces[i]) > 0.82 ? simd_normalize(after + faces[i]) : faces[i]
            normals.append((start, end))
        }
        var mesh = StageMesh()
        for s in 0..<segments {
            let a0 = Float(s) / Float(segments) * 2 * .pi, a1 = Float(s + 1) / Float(segments) * 2 * .pi
            func vertex(_ q: SIMD2<Float>, _ n: SIMD2<Float>, _ a: Float) -> StageVertex {
                .init(SIMD3(q.x * cos(a), q.x * sin(a), q.y), SIMD3(n.x * cos(a), n.x * sin(a), n.y), .zero, material.rawValue)
            }
            for i in faces.indices {
                mesh.quad(vertex(profile[i], normals[i].0, a0), vertex(profile[i + 1], normals[i].1, a0),
                          vertex(profile[i + 1], normals[i].1, a1), vertex(profile[i], normals[i].0, a1))
            }
        }
        return mesh
    }

    /// A ring of round section lying in the xy plane.
    static func ring(radius: Float, tube: Float, segments: Int = 96, material: StageMaterial) -> StageMesh {
        var mesh = StageMesh()
        let sides = 10
        for s in 0..<segments {
            for t in 0..<sides {
                func vertex(_ s: Int, _ t: Int) -> StageVertex {
                    let a = Float(s) / Float(segments) * 2 * .pi, b = Float(t) / Float(sides) * 2 * .pi
                    let out = SIMD3(cos(a), sin(a), 0), n = out * cos(b) + SIMD3(0, 0, sin(b))
                    return .init(out * radius + n * tube, n, .zero, material.rawValue)
                }
                mesh.quad(vertex(s, t), vertex(s + 1, t), vertex(s + 1, t + 1), vertex(s, t + 1))
            }
        }
        return mesh
    }

    /// A box with rounded edges and corners.
    static func box(_ size: SIMD3<Float>, radius: Float, material: StageMaterial) -> StageMesh {
        var mesh = StageMesh()
        let half = size / 2, r = min(radius, half.min()), inner = half - r
        func steps(_ h: Float, _ i: Float) -> [Float] {
            let corner = (0...4).map { i + r * sin(Float($0) / 4 * .pi / 2) }
            return corner.reversed().map { -$0 } + corner
        }
        let axes: [(Int, Int, Int)] = [(0, 1, 2), (1, 2, 0), (2, 0, 1)]
        for (a, b, c) in axes {
            for sign: Float in [-1, 1] {
                let us = steps(half[a], inner[a]), vs = steps(half[b], inner[b])
                func vertex(_ u: Float, _ v: Float) -> StageVertex {
                    var q = SIMD3<Float>()
                    q[a] = u; q[b] = v; q[c] = sign * half[c]
                    let core = simd_clamp(q, -inner, inner)
                    var n = q - core
                    n = simd_length(n) > 1e-6 ? simd_normalize(n) : SIMD3(repeating: 0)
                    return .init(core + n * r, n, .zero, material.rawValue)
                }
                for (u0, u1) in zip(us, us.dropFirst()) {
                    for (v0, v1) in zip(vs, vs.dropFirst()) { mesh.quad(vertex(u0, v0), vertex(u1, v0), vertex(u1, v1), vertex(u0, v1)) }
                }
            }
        }
        return mesh
    }

    /// A thin strip following `points`, `width` across z.
    static func strip(_ points: [SIMD2<Float>], width: Float, material: StageMaterial) -> StageMesh {
        var mesh = StageMesh()
        for (a, b) in zip(points, points.dropFirst()) {
            let d = simd_normalize(b - a), n = SIMD3(-d.y, d.x, 0), h = width / 2
            mesh.quad(.init(SIMD3(a, -h), n, .zero, material.rawValue), .init(SIMD3(b, -h), n, .zero, material.rawValue),
                      .init(SIMD3(b, h), n, .zero, material.rawValue), .init(SIMD3(a, h), n, .zero, material.rawValue))
        }
        return mesh
    }

    /// Round glass facing +z; uv runs -1...1 across it.
    static func glass(radius: Float) -> StageMesh {
        var mesh = StageMesh()
        for i in 0..<32 {
            let a = Float(i) / 32 * 2 * .pi, b = Float(i + 1) / 32 * 2 * .pi
            let p = SIMD2(cos(a), sin(a)), q = SIMD2(cos(b), sin(b)), n = SIMD3<Float>(0, 0, 1), m = StageMaterial.glass.rawValue
            mesh.triangle(.init(SIMD3(0, 0, radius * 0.25), n, .zero, m), .init(SIMD3(p * radius, 0), n, p, m), .init(SIMD3(q * radius, 0), n, q, m))
        }
        return mesh
    }

    /// uv grid for the curtain, whose shape is computed on the GPU.
    static func grid(_ columns: Int, _ rows: Int) -> StageMesh {
        var mesh = StageMesh()
        mesh.vertices.reserveCapacity(columns * rows * 6)
        func vertex(_ i: Int, _ j: Int) -> StageVertex { .init(.zero, .zero, SIMD2(Float(i) / Float(columns), Float(j) / Float(rows))) }
        for j in 0..<rows { for i in 0..<columns { mesh.quad(vertex(i, j), vertex(i + 1, j), vertex(i + 1, j + 1), vertex(i, j + 1)) } }
        return mesh
    }
}

// MARK: - Ribbon

/// The film's path: a point the strip passes through and the direction its width faces there.
struct RibbonKnot: Equatable, Sendable {
    var p: SIMD3<Float>
    var w: SIMD3<Float>

    init(_ x: Float, _ y: Float, _ z: Float, _ wx: Float, _ wy: Float, _ wz: Float) {
        p = SIMD3(x, y, z)
        w = SIMD3(wx, wy, wz)
    }

    static func mix(_ a: RibbonKnot, _ b: RibbonKnot, _ t: Float) -> RibbonKnot {
        var k = a
        k.p = a.p + (b.p - a.p) * t
        k.w = a.w + (b.w - a.w) * t
        return k
    }
}

enum Ribbon {
    static let segments = 280
    static let columns = 6
    static let vertexCount = (segments + 1) * (columns + 1)

    /// Two triangles per cell of the strip.
    static let indices: [UInt32] = {
        var out: [UInt32] = []
        out.reserveCapacity(segments * columns * 6)
        let row = UInt32(columns + 1)
        for i in 0..<UInt32(segments) {
            for j in 0..<UInt32(columns) {
                let a = i * row + j
                out += [a, a + row, a + row + 1, a, a + row + 1, a + 1]
            }
        }
        return out
    }()

    private static func spline(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        let t2 = t * t, t3 = t2 * t
        let k0 = b * 2, k1 = (c - a) * t, k2 = (a * 2 - b * 5 + c * 4 - d) * t2, k3 = (b * 3 - a - c * 3 + d) * t3
        return (k0 + k1 + k2 + k3) * 0.5
    }

    /// Where the strip is after `s` film widths, for placing things on it.
    struct Station {
        var p: SIMD3<Float>
        var t: SIMD3<Float>
        var w: SIMD3<Float>
        var s: Float
    }

    static func stations(_ knots: [RibbonKnot], width: Float, time: Float, sway: Float) -> [Station] {
        guard knots.count > 3 else { return [] }
        // Slow breathing in the slack parts; the ends stay put.
        let moved = knots.enumerated().map { i, k -> RibbonKnot in
            var k = k
            let f = Float(i)
            k.p += SIMD3(sin(time * 0.31 + f * 1.7), sin(time * 0.23 + f * 2.3 + 1), sin(time * 0.27 + f * 1.1 + 2)) * SIMD3(0.012, 0.010, 0.020) * sway
            k.w += SIMD3(0, 0.06, 0.10) * sin(time * 0.21 + f) * sway
            return k
        }
        let spans = Float(moved.count - 3)
        var out: [Station] = []
        out.reserveCapacity(segments + 1)
        var s: Float = 0
        for i in 0...segments {
            let u = Float(i) / Float(segments) * spans, k = min(Int(u), moved.count - 4), f = u - Float(k)
            let p = spline(moved[k].p, moved[k + 1].p, moved[k + 2].p, moved[k + 3].p, f)
            let w = spline(moved[k].w, moved[k + 1].w, moved[k + 2].w, moved[k + 3].w, f)
            if let last = out.last { s += simd_length(p - last.p) / width }
            out.append(Station(p: p, t: .zero, w: w, s: s))
        }
        for i in out.indices {
            let a = out[max(i - 1, 0)].p, b = out[min(i + 1, out.count - 1)].p
            let t = simd_normalize(b - a)
            out[i].t = t
            out[i].w = simd_normalize(out[i].w - t * simd_dot(out[i].w, t))
        }
        return out
    }

    static func write(_ stations: [Station], width: Float, curl: Float, into buffer: UnsafeMutablePointer<StageVertex>) {
        var k = 0
        for st in stations {
            let n = simd_normalize(simd_cross(st.t, st.w))
            for j in 0...columns {
                let v = Float(j) / Float(columns), x = v - 0.5
                // A shallow cup across the width, as acetate film has.
                let p = st.p + st.w * x * width + n * (x * x - 0.08) * width * curl
                buffer[k] = StageVertex(p, simd_normalize(n - st.w * 2 * x * curl), SIMD2(st.s, v))
                k += 1
            }
        }
    }
}
