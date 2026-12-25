import RealityKit
import simd

/// Procedural geometry for SeatView, built on any thread and turned into RealityKit meshes on the
/// main actor.
///
/// Primitives are generated in their own local space; `append(_:transform:uv:)` places them and
/// gives every vertex texture coordinates and a tangent frame, so normal-mapped materials work.
struct MeshBuilder: Sendable {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var tangents: [SIMD3<Float>] = []
    var bitangents: [SIMD3<Float>] = []
    var indices: [UInt32] = []

    var vertexCount: Int { positions.count }
    var triangleCount: Int { indices.count / 3 }
    var isEmpty: Bool { indices.isEmpty }

    /// How appended geometry gets its texture coordinates.
    enum UVMapping: Sendable {
        /// Projected along the dominant axis of each vertex normal, in metres times `scale`, so
        /// tiling textures keep a constant real-world size on every surface.
        case box(scale: Float = 1)
        /// Uses the primitive's own coordinates (screens, signs, decals).
        case explicit
    }

    // MARK: Assembly

    mutating func append(_ piece: MeshBuilder, transform: simd_float4x4 = matrix_identity_float4x4, uv: UVMapping = .box()) {
        let base = UInt32(positions.count)
        let normalMatrix = simd_transpose(simd_inverse(Self.upperLeft(transform)))
        // A mirroring transform flips the winding; undo it so faces stay outward.
        let mirrored = simd_determinant(Self.upperLeft(transform)) < 0
        var placed: [SIMD3<Float>] = []
        var placedNormals: [SIMD3<Float>] = []
        placed.reserveCapacity(piece.positions.count)
        placedNormals.reserveCapacity(piece.positions.count)
        for (position, normal) in zip(piece.positions, piece.normals) {
            let p = transform * SIMD4(position, 1)
            placed.append(SIMD3(p.x, p.y, p.z))
            placedNormals.append(Self.safeNormalize(normalMatrix * normal))
        }
        positions += placed
        normals += placedNormals

        switch uv {
        case let .box(scale):
            for (position, normal) in zip(placed, placedNormals) {
                let frame = Self.boxFrame(position: position, normal: normal, scale: scale)
                uvs.append(frame.uv)
                tangents.append(frame.tangent)
                bitangents.append(frame.bitangent)
            }
        case .explicit:
            let pieceUVs = piece.uvs.count == piece.positions.count ? piece.uvs : Array(repeating: .zero, count: piece.positions.count)
            uvs += pieceUVs
            let frames = Self.triangleTangents(positions: placed, normals: placedNormals, uvs: pieceUVs, indices: piece.indices)
            tangents += frames.tangents
            bitangents += frames.bitangents
        }

        var index = 0
        while index + 2 < piece.indices.count {
            let a = piece.indices[index], b = piece.indices[index + 1], c = piece.indices[index + 2]
            indices += mirrored ? [base + a, base + c, base + b] : [base + a, base + b, base + c]
            index += 3
        }
    }

    mutating func append(_ piece: MeshBuilder, at position: SIMD3<Float>, uv: UVMapping = .box()) {
        append(piece, transform: Self.translation(position), uv: uv)
    }

    /// The RealityKit description of this geometry, with every face using one material slot.
    func descriptor(name: String, material: UInt32 = 0) -> MeshDescriptor {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        if uvs.count == positions.count {
            descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        }
        if tangents.count == positions.count, bitangents.count == positions.count {
            descriptor.tangents = MeshBuffers.Tangents(tangents)
            descriptor.bitangents = MeshBuffers.Tangents(bitangents)
        }
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .allFaces(material)
        return descriptor
    }

    // MARK: Deformations (local space, before appending)

    /// Bends the piece around the vertical axis so its ±x edges curve toward −z, like a seat back
    /// shaped around the sitter.
    mutating func bendAroundY(radius: Float) {
        for i in positions.indices {
            let p = positions[i]
            let angle = p.x / radius
            let s = sin(angle), c = cos(angle)
            positions[i] = SIMD3(radius * s + p.z * s, p.y, -radius * (1 - c) + p.z * c)
            let n = normals[i]
            normals[i] = SIMD3(n.x * c + n.z * s, n.y, -n.x * s + n.z * c)
        }
    }

    /// Puffs the face pointing along `direction` outward, most at its centre, like a cushion.
    /// `halfExtents` are the piece's half sizes; normals are rebuilt afterwards.
    mutating func bulge(_ amount: Float, direction: SIMD3<Float>, halfExtents: SIMD3<Float>) {
        let axis = simd_normalize(direction)
        for i in positions.indices {
            let facing = simd_dot(normals[i], axis)
            guard facing > 0 else { continue }
            let p = positions[i]
            // Falloff across the face: the two coordinates perpendicular to the axis.
            let across = p - axis * simd_dot(p, axis)
            let scaled = across / simd_max(halfExtents, SIMD3(repeating: 0.0001))
            let falloff = max(0, 1 - scaled.x * scaled.x) * max(0, 1 - scaled.y * scaled.y) * max(0, 1 - scaled.z * scaled.z)
            positions[i] += axis * amount * falloff * facing * facing
        }
        recomputeNormals()
    }

    /// Smooth normals from the triangles, sharing them between vertices at the same position.
    mutating func recomputeNormals() {
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>((p * 20_000).rounded(.toNearestOrEven)) }
        var accumulated: [SIMD3<Int32>: SIMD3<Float>] = [:]
        var index = 0
        while index + 2 < indices.count {
            let a = positions[Int(indices[index])], b = positions[Int(indices[index + 1])], c = positions[Int(indices[index + 2])]
            let faceNormal = simd_cross(b - a, c - a)   // Area-weighted.
            for corner in [a, b, c] { accumulated[key(corner), default: .zero] += faceNormal }
            index += 3
        }
        for i in positions.indices {
            if let sum = accumulated[key(positions[i])], simd_length(sum) > 1e-12 {
                normals[i] = simd_normalize(sum)
            }
        }
    }

    // MARK: Helpers

    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    static func scale(_ s: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(diagonal: SIMD4(s, 1))
    }

    static func rotation(degrees: Float, axis: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: degrees * .pi / 180, axis: simd_normalize(axis)))
    }

    /// Translation, then rotation, then scale applied to the piece (TRS order).
    static func transform(at t: SIMD3<Float>, rotation r: simd_float4x4 = matrix_identity_float4x4, scale s: SIMD3<Float> = [1, 1, 1]) -> simd_float4x4 {
        translation(t) * r * scale(s)
    }

    private static func upperLeft(_ m: simd_float4x4) -> simd_float3x3 {
        simd_float3x3(
            SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z),
            SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
            SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z)
        )
    }

    static func safeNormalize(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(v)
        return length > 1e-9 ? v / length : SIMD3(0, 1, 0)
    }

    /// Box-projected coordinates and the matching tangent frame for one vertex.
    private static func boxFrame(position p: SIMD3<Float>, normal n: SIMD3<Float>, scale: Float) -> (uv: SIMD2<Float>, tangent: SIMD3<Float>, bitangent: SIMD3<Float>) {
        let a = simd_abs(n)
        let uAxis: SIMD3<Float>, vAxis: SIMD3<Float>
        if a.x >= a.y, a.x >= a.z {
            uAxis = SIMD3(0, 0, n.x > 0 ? -1 : 1)
            vAxis = SIMD3(0, 1, 0)
        } else if a.y >= a.z {
            uAxis = SIMD3(1, 0, 0)
            vAxis = SIMD3(0, 0, n.y > 0 ? -1 : 1)
        } else {
            uAxis = SIMD3(n.z > 0 ? 1 : -1, 0, 0)
            vAxis = SIMD3(0, 1, 0)
        }
        let uv = SIMD2(simd_dot(p, uAxis), simd_dot(p, vAxis)) * scale
        let tangent = safeNormalize(uAxis - n * simd_dot(n, uAxis))
        var bitangent = vAxis - n * simd_dot(n, vAxis) - tangent * simd_dot(tangent, vAxis)
        bitangent = simd_length(bitangent) > 1e-6 ? simd_normalize(bitangent) : simd_cross(n, tangent)
        return (uv, tangent, bitangent)
    }

    /// Tangent frames from texture-coordinate derivatives, for explicitly mapped geometry.
    private static func triangleTangents(positions: [SIMD3<Float>], normals: [SIMD3<Float>], uvs: [SIMD2<Float>], indices: [UInt32]) -> (tangents: [SIMD3<Float>], bitangents: [SIMD3<Float>]) {
        var tangentSum = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var bitangentSum = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var index = 0
        while index + 2 < indices.count {
            let i0 = Int(indices[index]), i1 = Int(indices[index + 1]), i2 = Int(indices[index + 2])
            let e1 = positions[i1] - positions[i0], e2 = positions[i2] - positions[i0]
            let d1 = uvs[i1] - uvs[i0], d2 = uvs[i2] - uvs[i0]
            let det = d1.x * d2.y - d2.x * d1.y
            if abs(det) > 1e-12 {
                let r = 1 / det
                let t = (e1 * d2.y - e2 * d1.y) * r
                let b = (e2 * d1.x - e1 * d2.x) * r
                for i in [i0, i1, i2] {
                    tangentSum[i] += t
                    bitangentSum[i] += b
                }
            }
            index += 3
        }
        var tangents: [SIMD3<Float>] = []
        var bitangents: [SIMD3<Float>] = []
        for i in positions.indices {
            let n = normals[i]
            var t = tangentSum[i] - n * simd_dot(n, tangentSum[i])
            if simd_length(t) < 1e-9 {
                t = abs(n.y) < 0.9 ? simd_cross(SIMD3(0, 1, 0), n) : simd_cross(SIMD3(1, 0, 0), n)
            }
            t = simd_normalize(t)
            var b = simd_cross(n, t)
            if simd_dot(b, bitangentSum[i]) < 0 { b = -b }
            tangents.append(t)
            bitangents.append(b)
        }
        return (tangents, bitangents)
    }

    /// Flips any triangle whose winding disagrees with its vertex normals.
    mutating func orientToNormals() {
        var index = 0
        while index + 2 < indices.count {
            let a = Int(indices[index]), b = Int(indices[index + 1]), c = Int(indices[index + 2])
            let face = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            let average = normals[a] + normals[b] + normals[c]
            if simd_dot(face, average) < 0 {
                indices.swapAt(index + 1, index + 2)
            }
            index += 3
        }
    }
}

// MARK: - Primitives

extension MeshBuilder {
    /// A box with evenly rounded edges and corners, centred on the origin.
    ///
    /// Each face is a grid whose lines bunch toward the edges (spaced by equal angles around the
    /// rounding), and every grid point is pulled onto the rounded surface. `interior` adds lines
    /// across the flat middle so the box can later be bent or bulged smoothly.
    static func roundedBox(size: SIMD3<Float>, radius: Float, segments: Int = 2, interior: SIMD3<Int32> = [1, 1, 1]) -> MeshBuilder {
        let half = size / 2
        let r = max(0.0001, min(radius, half.min()))
        let inner = simd_max(half - r, SIMD3(repeating: 0))
        let lines = (0..<3).map { axis in axisLines(inner: inner[axis], radius: r, segments: max(1, segments), interior: max(1, Int(interior[axis]))) }

        var mesh = MeshBuilder()
        // (normal axis, sign, u axis, v axis) with u × v = normal.
        let faces: [(Int, Float, SIMD3<Float>, SIMD3<Float>)] = [
            (0, 1, [0, 0, -1], [0, 1, 0]), (0, -1, [0, 0, 1], [0, 1, 0]),
            (1, 1, [1, 0, 0], [0, 0, -1]), (1, -1, [1, 0, 0], [0, 0, 1]),
            (2, 1, [1, 0, 0], [0, 1, 0]), (2, -1, [-1, 0, 0], [0, 1, 0]),
        ]
        for (axis, sign, uDirection, vDirection) in faces {
            let uAxis = uDirection.x != 0 ? 0 : (uDirection.y != 0 ? 1 : 2)
            let vAxis = vDirection.x != 0 ? 0 : (vDirection.y != 0 ? 1 : 2)
            let uLines = lines[uAxis], vLines = lines[vAxis]
            let base = UInt32(mesh.positions.count)
            for v in vLines {
                for u in uLines {
                    var p = SIMD3<Float>(repeating: 0)
                    p[axis] = sign * half[axis]
                    p += uDirection * u
                    p += vDirection * v
                    let q = simd_clamp(p, -inner, inner)
                    let n = safeNormalize(p - q)
                    mesh.positions.append(q + n * r)
                    mesh.normals.append(n)
                }
            }
            let columns = UInt32(uLines.count)
            for j in 0..<UInt32(vLines.count - 1) {
                for i in 0..<(columns - 1) {
                    let a = base + j * columns + i, b = a + 1, c = a + columns + 1, d = a + columns
                    mesh.indices += [a, b, c, a, c, d]
                }
            }
        }
        return mesh
    }

    /// Grid lines along one axis: bevel lines at r·tan(θ) for even angular steps, plus the flat
    /// middle split into `interior` spans.
    private static func axisLines(inner: Float, radius r: Float, segments: Int, interior: Int) -> [Float] {
        var lines: [Float] = []
        for k in stride(from: segments, through: 1, by: -1) {
            lines.append(-inner - r * tan(Float(k) / Float(segments) * .pi / 4))
        }
        if inner > 0 {
            for k in 0...interior { lines.append(-inner + 2 * inner * Float(k) / Float(interior)) }
        } else {
            lines.append(0)
        }
        for k in 1...segments {
            lines.append(inner + r * tan(Float(k) / Float(segments) * .pi / 4))
        }
        return lines
    }

    /// A sharp-edged box centred on the origin, six flat faces.
    static func box(size: SIMD3<Float>) -> MeshBuilder {
        let half = size / 2
        var mesh = MeshBuilder()
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            ([1, 0, 0], [0, 0, -1], [0, 1, 0]), ([-1, 0, 0], [0, 0, 1], [0, 1, 0]),
            ([0, 1, 0], [1, 0, 0], [0, 0, -1]), ([0, -1, 0], [1, 0, 0], [0, 0, 1]),
            ([0, 0, 1], [1, 0, 0], [0, 1, 0]), ([0, 0, -1], [-1, 0, 0], [0, 1, 0]),
        ]
        for (normal, u, v) in faces {
            let center = normal * simd_dot(simd_abs(normal), half)
            let du = u * simd_dot(simd_abs(u), half)
            let dv = v * simd_dot(simd_abs(v), half)
            let base = UInt32(mesh.positions.count)
            mesh.positions += [center - du - dv, center + du - dv, center + du + dv, center - du + dv]
            mesh.normals += [normal, normal, normal, normal]
            mesh.uvs += [[0, 0], [1, 0], [1, 1], [0, 1]]
            mesh.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        return mesh
    }

    /// A flat panel in the XY plane, thickness along z, with a rounded-rectangle outline
    /// (per-corner radii: bottom-left, bottom-right, top-right, top-left) and rounded edges.
    static func slab(width: Float, height: Float, thickness: Float, corners: SIMD4<Float>, bevel: Float, bevelSegments: Int = 2, cornerSegments: Int = 4) -> MeshBuilder {
        let b = min(bevel, thickness / 2 * 0.98)
        let radii = simd_clamp(corners, SIMD4(repeating: b + 0.0005), SIMD4(repeating: min(width, height) / 2))
        let halfW = width / 2, halfH = height / 2
        let centers: [SIMD2<Float>] = [
            [-halfW + radii[0], -halfH + radii[0]], [halfW - radii[1], -halfH + radii[1]],
            [halfW - radii[2], halfH - radii[2]], [-halfW + radii[3], halfH - radii[3]],
        ]
        let startAngles: [Float] = [.pi, .pi * 1.5, 0, .pi * 0.5]
        // Outline directions (outward normals) and corner indices, counter-clockwise from +z.
        var outline: [(corner: Int, direction: SIMD2<Float>)] = []
        for corner in 0..<4 {
            for k in 0...cornerSegments {
                let angle = startAngles[corner] + Float(k) / Float(cornerSegments) * .pi / 2
                outline.append((corner, SIMD2(cos(angle), sin(angle))))
            }
        }
        // Rings from the back face (most negative z) to the front.
        var rings: [(inset: Float, z: Float, nz: Float, nr: Float)] = []
        let flatZ = thickness / 2 - b
        for k in stride(from: bevelSegments, through: 0, by: -1) {
            let theta = Float(k) / Float(bevelSegments) * .pi / 2
            rings.append((b * (1 - cos(theta)), -(flatZ + b * sin(theta)), -sin(theta), cos(theta)))
        }
        for k in 0...bevelSegments {
            let theta = Float(k) / Float(bevelSegments) * .pi / 2
            rings.append((b * (1 - cos(theta)), flatZ + b * sin(theta), sin(theta), cos(theta)))
        }
        var mesh = MeshBuilder()
        let count = UInt32(outline.count)
        for ring in rings {
            for point in outline {
                let radius = radii[point.corner] - ring.inset
                let xy = centers[point.corner] + point.direction * radius
                mesh.positions.append(SIMD3(xy.x, xy.y, ring.z))
                mesh.normals.append(safeNormalize(SIMD3(point.direction.x * ring.nr, point.direction.y * ring.nr, ring.nz)))
            }
        }
        for r in 0..<UInt32(rings.count - 1) {
            for i in 0..<count {
                let next = (i + 1) % count
                let a = r * count + i, b = r * count + next, c = (r + 1) * count + next, d = (r + 1) * count + i
                mesh.indices += [a, b, c, a, c, d]
            }
        }
        // Caps: fans from the centre.
        let backCenter = UInt32(mesh.positions.count)
        mesh.positions.append(SIMD3(0, 0, -thickness / 2))
        mesh.normals.append(SIMD3(0, 0, -1))
        let frontCenter = backCenter + 1
        mesh.positions.append(SIMD3(0, 0, thickness / 2))
        mesh.normals.append(SIMD3(0, 0, 1))
        let lastRing = UInt32(rings.count - 1) * count
        for i in 0..<count {
            let next = (i + 1) % count
            mesh.indices += [backCenter, next, i]
            mesh.indices += [frontCenter, lastRing + i, lastRing + next]
        }
        mesh.orientToNormals()
        return mesh
    }

    /// A surface of revolution around the y axis from a profile of (radius, height) points.
    static func lathe(profile: [SIMD2<Float>], segments: Int) -> MeshBuilder {
        var mesh = MeshBuilder()
        let ring = UInt32(segments + 1)
        for (index, point) in profile.enumerated() {
            let previous = profile[max(0, index - 1)], next = profile[min(profile.count - 1, index + 1)]
            let tangent = next - previous
            let normal2 = simd_normalize(SIMD2(tangent.y, -tangent.x))
            for s in 0...segments {
                let angle = Float(s) / Float(segments) * 2 * .pi
                let c = cos(angle), sn = sin(angle)
                mesh.positions.append(SIMD3(point.x * c, point.y, point.x * sn))
                mesh.normals.append(safeNormalize(SIMD3(normal2.x * c, normal2.y, normal2.x * sn)))
                mesh.uvs.append(SIMD2(Float(s) / Float(segments), Float(index) / Float(max(1, profile.count - 1))))
            }
        }
        for p in 0..<UInt32(profile.count - 1) {
            for s in 0..<UInt32(segments) {
                let a = p * ring + s, b = a + 1, c = a + ring + 1, d = a + ring
                mesh.indices += [a, b, c, a, c, d]
            }
        }
        mesh.orientToNormals()
        return mesh
    }

    /// A closed cylinder along y, centred on the origin.
    static func cylinder(radius: Float, height: Float, segments: Int) -> MeshBuilder {
        let h = height / 2
        var mesh = lathe(profile: [[radius, -h], [radius, h]], segments: segments)
        // Flat-shaded sides: the profile normals are already horizontal.
        for (y, normal) in [(h, SIMD3<Float>(0, 1, 0)), (-h, SIMD3<Float>(0, -1, 0))] {
            let center = UInt32(mesh.positions.count)
            mesh.positions.append(SIMD3(0, y, 0))
            mesh.normals.append(normal)
            mesh.uvs.append([0.5, 0.5])
            for s in 0...segments {
                let angle = Float(s) / Float(segments) * 2 * .pi
                mesh.positions.append(SIMD3(radius * cos(angle), y, radius * sin(angle)))
                mesh.normals.append(normal)
                mesh.uvs.append([0.5 + 0.5 * cos(angle), 0.5 + 0.5 * sin(angle)])
            }
            for s in 0..<UInt32(segments) {
                mesh.indices += [center, center + 1 + s, center + 2 + s]
            }
        }
        mesh.orientToNormals()
        return mesh
    }

    /// A tube between two points (handrails, beams).
    static func tube(from start: SIMD3<Float>, to end: SIMD3<Float>, radius: Float, segments: Int) -> MeshBuilder {
        let unit = cylinder(radius: radius, height: simd_distance(start, end), segments: segments)
        let rotation = simd_float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(end - start)))
        var placed = MeshBuilder()
        placed.append(unit, transform: translation((start + end) / 2) * rotation, uv: .box())
        return placed
    }

    /// A flat quad from four corners (counter-clockwise when seen from the front), with explicit
    /// texture coordinates from (0, 0) at the first corner to (1, 1) at the third.
    static func quad(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ p3: SIMD3<Float>, uv: (SIMD2<Float>, SIMD2<Float>) = ([0, 0], [1, 1])) -> MeshBuilder {
        let normal = safeNormalize(simd_cross(p1 - p0, p3 - p0))
        var mesh = MeshBuilder()
        mesh.positions = [p0, p1, p2, p3]
        mesh.normals = [normal, normal, normal, normal]
        let (lo, hi) = uv
        mesh.uvs = [[lo.x, lo.y], [hi.x, lo.y], [hi.x, hi.y], [lo.x, hi.y]]
        mesh.indices = [0, 1, 2, 0, 2, 3]
        return mesh
    }

    /// A vertical strip of a cylinder of `radius` centred at z = `radius` + `offset`, spanning
    /// x0…x1 and y0…y1, facing +z and curving toward +z at its sides (a curved cinema screen and
    /// its masking). Texture coordinates run 0…1 left to right and bottom to top.
    static func curvedPanel(x0: Float, x1: Float, y0: Float, y1: Float, radius: Float, offset: Float, columns: Int, rows: Int = 1) -> MeshBuilder {
        var mesh = MeshBuilder()
        let ring = UInt32(columns + 1)
        for row in 0...rows {
            let t = Float(row) / Float(rows)
            let y = y0 + (y1 - y0) * t
            for column in 0...columns {
                let s = Float(column) / Float(columns)
                let x = x0 + (x1 - x0) * s
                let z = offset + radius - (radius * radius - x * x).squareRoot()
                mesh.positions.append(SIMD3(x, y, z))
                mesh.normals.append(simd_normalize(SIMD3(-x, 0, radius - (z - offset))))
                mesh.uvs.append(SIMD2(s, t))
            }
        }
        for row in 0..<UInt32(rows) {
            for column in 0..<UInt32(columns) {
                let a = row * ring + column, b = a + 1, c = a + ring + 1, d = a + ring
                mesh.indices += [a, b, c, a, c, d]
            }
        }
        mesh.orientToNormals()
        return mesh
    }
}
