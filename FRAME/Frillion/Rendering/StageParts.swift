import CoreGraphics
import simd

/// The machined parts: the hero reel's spindle and film pack, and Flick.
enum StageParts {
    /// Wound film: a disc face at z = 0 and its side running back to z = -1.
    static func pack() -> StageMesh {
        var mesh = StageMesh.disc(radius: 1, segments: 96)
        mesh.append(.lathe([SIMD2(1, 0), SIMD2(1, -1)], segments: 96, material: .rubber))
        return mesh
    }

    static func hub() -> StageMesh {
        var mesh = StageMesh.lathe([
            SIMD2(0.0001, 0.115), SIMD2(0.034, 0.115), SIMD2(0.046, 0.104), SIMD2(0.048, 0.055), SIMD2(0.082, 0.052),
            SIMD2(0.094, 0.044), SIMD2(0.096, 0.030), SIMD2(0.150, 0.028), SIMD2(0.160, 0.034), SIMD2(0.176, 0.034),
            SIMD2(0.190, 0.022), SIMD2(0.194, 0.0), SIMD2(0.194, -0.02),
        ], segments: 72, material: .brass)
        mesh.append(.lathe([SIMD2(0.192, 0.010), SIMD2(0.232, 0.010), SIMD2(0.244, 0.0), SIMD2(0.244, -0.02)], segments: 72, material: .gunmetal))
        // Drive key across the spindle, and three screws.
        mesh.append(.box(SIMD3(0.070, 0.013, 0.02), radius: 0.004, material: .rubber), .translation(0, 0, 0.112))
        for i in 0..<3 {
            let a = Float(i) / 3 * 2 * .pi + 0.5
            let at = SIMD3(cos(a) * 0.122, sin(a) * 0.122, 0.028)
            mesh.append(.lathe([SIMD2(0.0001, 0.010), SIMD2(0.012, 0.009), SIMD2(0.017, 0.003), SIMD2(0.018, 0)], segments: 18, material: .steel), .translation(at))
            mesh.append(.box(SIMD3(0.026, 0.0045, 0.006), radius: 0.001, material: .rubber), .translation(at + SIMD3(0, 0, 0.009)) * .rotation(z: a * 1.7))
        }
        return mesh
    }

    static func miniHub() -> StageMesh {
        .lathe([SIMD2(0.0001, 0.16), SIMD2(0.07, 0.15), SIMD2(0.10, 0.10), SIMD2(0.12, 0.05), SIMD2(0.22, 0.04), SIMD2(0.25, 0.0)], segments: 28, material: .brass)
    }

    /// A film roller: two flanges and a waisted barrel, lying along x.
    static func roller() -> StageMesh {
        var mesh = StageMesh()
        mesh.append(.lathe([SIMD2(0.0001, 0.62), SIMD2(0.20, 0.62), SIMD2(0.24, 0.58), SIMD2(0.24, 0.48), SIMD2(0.17, 0.46), SIMD2(0.15, 0.30), SIMD2(0.15, -0.30),
                            SIMD2(0.17, -0.46), SIMD2(0.24, -0.48), SIMD2(0.24, -0.58), SIMD2(0.20, -0.62), SIMD2(0.0001, -0.62)], segments: 36, material: .gunmetal), .rotation(y: .pi / 2))
        return mesh
    }

    // Flick is built one unit tall, standing on y = 0, looking along +x.

    static func flickBody() -> StageMesh {
        var m = StageMesh()
        for x: Float in [-0.155, 0.155] {
            m.append(.box(SIMD3(0.15, 0.055, 0.30), radius: 0.022, material: .rubber), .translation(x, 0.030, 0))
            m.append(.box(SIMD3(0.055, 0.06, 0.20), radius: 0.015, material: .brass), .translation(x, 0.080, 0))
        }
        m.append(.box(SIMD3(0.52, 0.060, 0.32), radius: 0.024, material: .gunmetal), .translation(0, 0.128, 0))
        m.append(.box(SIMD3(0.50, 0.335, 0.30), radius: 0.075, material: .graphite), .translation(0, 0.315, 0))
        m.append(.box(SIMD3(0.507, 0.016, 0.307), radius: 0.007, material: .brass), .translation(0, 0.190, 0))
        for side: Float in [-1, 1] {
            // Side plate, cooling slots, a brass knob and rivets.
            m.append(.box(SIMD3(0.295, 0.205, 0.022), radius: 0.010, material: .enamel), .translation(-0.055, 0.330, side * 0.152))
            for i in 0..<3 { m.append(.box(SIMD3(0.13, 0.017, 0.010), radius: 0.005, material: .rubber), .translation(-0.110, 0.283 + Float(i) * 0.044, side * 0.163)) }
            let knob = StageMesh.lathe([SIMD2(0.0001, 0.048), SIMD2(0.026, 0.046), SIMD2(0.036, 0.036), SIMD2(0.038, 0.010), SIMD2(0.050, 0.006), SIMD2(0.052, 0)], segments: 24, material: .brass)
            m.append(knob, .translation(0.040, 0.330, side * 0.162) * .rotation(y: side > 0 ? 0 : .pi))
        }
        // Reel arms rising from the lid.
        m.append(.box(SIMD3(0.055, 0.250, 0.050), radius: 0.018, material: .gunmetal), .translation(-0.150, 0.570, -0.02) * .rotation(z: 0.20))
        m.append(.box(SIMD3(0.050, 0.220, 0.050), radius: 0.018, material: .gunmetal), .translation(0.140, 0.560, -0.02) * .rotation(z: -0.22))
        m.append(.box(SIMD3(0.330, 0.036, 0.180), radius: 0.016, material: .brass), .translation(0, 0.487, 0))
        // The seat the lens barrel slides in.
        m.append(.lathe([SIMD2(0.150, 0.045), SIMD2(0.158, 0.030), SIMD2(0.160, -0.05)], segments: 36, material: .gunmetal), .translation(0.245, 0.325, 0) * .rotation(y: .pi / 2))
        return m
    }

    /// The little hood over the lens: Flick's eyebrow.
    static func flickBrow() -> StageMesh {
        .box(SIMD3(0.135, 0.020, 0.215), radius: 0.009, material: .enamel)
    }

    /// Barrel, knurled brass focus ring and hood, along +z from the seat.
    static func flickBarrel() -> StageMesh {
        var m = StageMesh.lathe([
            SIMD2(0.098, 0.186), SIMD2(0.112, 0.196), SIMD2(0.130, 0.194), SIMD2(0.136, 0.182), SIMD2(0.136, 0.140), SIMD2(0.124, 0.132), SIMD2(0.124, 0.0),
        ], segments: 40, material: .gunmetal)
        m.append(.lathe([SIMD2(0.128, 0.122), SIMD2(0.146, 0.116), SIMD2(0.149, 0.108), SIMD2(0.149, 0.056), SIMD2(0.146, 0.048), SIMD2(0.128, 0.042)], segments: 40, material: .brass))
        for i in 0..<20 {
            let a = Float(i) / 20 * 2 * .pi
            m.append(.box(SIMD3(0.012, 0.010, 0.050), radius: 0.003, material: .brass), .rotation(z: a) * .translation(0.150, 0, 0.082))
        }
        m.append(.lathe([SIMD2(0.092, 0.150), SIMD2(0.098, 0.186)], segments: 40, material: .rubber))
        return m
    }

    /// Film looping from one reel to the other and down into the gate.
    static func flickBridge() -> StageMesh {
        var points: [SIMD2<Float>] = []
        for i in 0...22 {
            let t = Float(i) / 22
            points.append(SIMD2(-0.185 + 0.36 * t, 0.968 - 0.028 * t - 0.050 * sin(t * .pi)))
        }
        let gate = [SIMD2<Float>(0.265, 0.700), SIMD2(0.285, 0.62), SIMD2(0.270, 0.55), SIMD2(0.215, 0.500)]
        var m = StageMesh()
        // Thin solid links rather than a flat strip, so it never breaks up when seen edge-on.
        for (p, q) in Array(zip(points, points.dropFirst())) + Array(zip(gate, gate.dropFirst())) {
            let d = q - p, l = simd_length(d)
            m.append(.box(SIMD3(l + 0.006, 0.013, 0.085), radius: 0.004, material: .rubber), .translation(SIMD3((p + q) / 2, 0)) * .rotation(z: atan2(d.y, d.x)))
        }
        return m
    }
}

/// Flick's joints for one pose: where each part goes and where the lens ends up on screen.
struct FlickRig {
    let root, brow, barrel, glass, reelA, reelB: simd_float4x4
    let lensWorld: SIMD3<Float>
    let lensPoint: SIMD2<Float>

    init(_ p: StageFrame.Flick, size: CGSize) {
        let half = Float(size.width) / 2, k = (StageRenderer.eyeDistance - p.z) / StageRenderer.eyeDistance
        let unit = p.height / half * k
        let at = StageRenderer.world(p.foot - SIMD2(0, p.lift), z: p.z, size: size)
        root = .translation(at) * .rotation(z: p.lean) * .rotation(x: 0.20) * .rotation(y: p.yaw) * .rotation(z: p.tilt) * .scale(SIMD3(repeating: unit))
        let seat = root * .translation(0.245, 0.325, 0) * .rotation(y: .pi / 2)
        barrel = seat * .translation(0, 0, -0.03 + p.focus * 0.035) * .rotation(z: p.focus * 1.6)
        glass = barrel * .translation(0, 0, 0.165)
        brow = root * .translation(0.340 + p.focus * 0.02, 0.482 + p.brow * 0.03, 0) * .rotation(z: -0.10 + p.brow * 0.45)
        reelA = root * .translation(-0.195, 0.775, 0.015) * .scale(SIMD3(repeating: 0.200))
        reelB = root * .translation(0.180, 0.765, 0.015) * .scale(SIMD3(repeating: 0.178))
        let lens = glass * SIMD4(0, 0, 0.02, 1)
        lensWorld = SIMD3(lens.x, lens.y, lens.z)
        lensPoint = StageRenderer.screen(lensWorld, size: size)
    }
}
