import simd

/// How finely a seat is modelled: full detail near the viewer, simpler farther away.
enum SeatDetail: String, Sendable, CaseIterable {
    case high
    case low

    /// Seats within this distance of the viewer's own seat get full detail.
    static let highDetailRadius: Float = 6
}

/// Procedural stadium seating, built from rounded, upholstered parts rather than blocks.
///
/// Seats face −z (toward the screen) with the origin on the floor under the seat's centre. The
/// armrest unit is a separate model placed at every seat boundary, so neighbours share armrests
/// the way real rows do.
enum SeatModels {
    /// Material slots of the seat model.
    enum SeatSlot: Int, CaseIterable {
        /// Cushions and headrest.
        case upholstery
        /// The moulded back shell, which is most of what the row behind sees.
        case shell
        /// The seat pan's underside.
        case plastic
    }

    /// Material slots of the armrest unit.
    enum ArmSlot: Int, CaseIterable {
        case pad
        case plastic
        case metal
        case cupholder
    }

    /// Seated back height, from the floor to the top of the shell.
    static let backTop: Float = 1.12

    /// The seat's parts, indexed by `SeatSlot`.
    static func seat(_ detail: SeatDetail, pitch: Float) -> [MeshBuilder] {
        let high = detail == .high
        let segments = high ? 2 : 1
        let width = pitch - 0.09
        var upholstery = MeshBuilder(), shell = MeshBuilder(), plastic = MeshBuilder()

        // Seat cushion, tilted so its front edge rises a little, with a padded top.
        let seatTilt = MeshBuilder.rotation(degrees: 4, axis: [1, 0, 0])
        var cushion = MeshBuilder.roundedBox(size: [width, 0.12, 0.48], radius: 0.05, segments: segments, interior: high ? [3, 1, 3] : [1, 1, 1])
        if high { cushion.bulge(0.014, direction: [0, 1, 0], halfExtents: [width / 2, 0.06, 0.24]) }
        upholstery.append(cushion, transform: .transform(at: [0, 0.44, -0.05], rotation: seatTilt))
        plastic.append(
            .roundedBox(size: [width - 0.02, 0.05, 0.44], radius: 0.02, segments: 1),
            transform: .transform(at: [0, 0.365, -0.04], rotation: seatTilt)
        )

        // Backrest, built upright from its bottom edge, then curved and reclined.
        var back = MeshBuilder()
        if high {
            // A centre panel between two firmer side bolsters, separated by seams.
            var panel = MeshBuilder.roundedBox(size: [0.30, 0.50, 0.085], radius: 0.035, segments: 2, interior: [4, 4, 1])
            panel.bulge(0.012, direction: [0, 0, -1], halfExtents: [0.15, 0.25, 0.0425])
            back.append(panel, at: [0, 0.25, 0])
            let bolsterWidth = (width - 0.30 - 0.012) / 2
            for side: Float in [-1, 1] {
                let bolster = MeshBuilder.roundedBox(size: [bolsterWidth, 0.50, 0.11], radius: 0.04, segments: 2, interior: [1, 4, 1])
                back.append(bolster, at: [side * (0.15 + 0.006 + bolsterWidth / 2), 0.25, -0.012])
            }
        } else {
            back.append(.roundedBox(size: [width, 0.50, 0.09], radius: 0.035, segments: 1, interior: [2, 2, 1]), at: [0, 0.25, 0])
        }
        // Headrest pad above a seam.
        back.append(
            .roundedBox(size: [width - 0.05, 0.13, 0.10], radius: 0.05, segments: segments, interior: high ? [3, 1, 1] : [1, 1, 1]),
            at: [0, 0.573, -0.004]
        )
        back.bendAroundY(radius: 1.4)

        // The shell behind the cushions, with a softly rounded top.
        let backShell = MeshBuilder.slab(
            width: width + 0.03, height: 0.74, thickness: 0.05,
            corners: [0.03, 0.03, 0.15, 0.15], bevel: 0.018,
            bevelSegments: high ? 2 : 1, cornerSegments: high ? 6 : 3
        )

        let recline = MeshBuilder.transform(at: [0, 0.43, 0.215], rotation: .rotation(degrees: 14, axis: [1, 0, 0]))
        upholstery.append(back, transform: recline)
        var placedShell = MeshBuilder()
        placedShell.append(backShell, at: [0, 0.34, 0.075])
        shell.append(placedShell, transform: recline)

        return [upholstery, shell, plastic]
    }

    /// The armrest unit at a seat boundary, indexed by `ArmSlot`.
    static func arm(_ detail: SeatDetail) -> [MeshBuilder] {
        let high = detail == .high
        var pad = MeshBuilder(), plastic = MeshBuilder(), metal = MeshBuilder(), cupholder = MeshBuilder()

        pad.append(
            .roundedBox(size: [0.07, 0.045, 0.40], radius: 0.02, segments: high ? 2 : 1, interior: [1, 1, high ? 3 : 1]),
            at: [0, 0.655, 0.02]
        )
        // The side standard: a panel in the YZ plane with rounded top corners.
        let standard = MeshBuilder.slab(
            width: 0.50, height: 0.63, thickness: 0.05,
            corners: [0.012, 0.012, 0.07, 0.07], bevel: 0.012,
            bevelSegments: high ? 2 : 1, cornerSegments: high ? 4 : 2
        )
        plastic.append(standard, transform: .transform(at: [0, 0.315, 0.02], rotation: .rotation(degrees: 90, axis: [0, 1, 0])))
        plastic.append(.roundedBox(size: [0.09, 0.025, 0.34], radius: 0.01, segments: 1), at: [0, 0.0125, 0.02])

        // Cupholder at the front of the armrest: moulded cup, metal rim, dark interior.
        let segments = high ? 18 : 8
        let y: Float = 0.64, z: Float = -0.235
        let outer = MeshBuilder.lathe(profile: [[0, y - 0.045], [0.05, y - 0.045], [0.052, y - 0.035], [0.052, y + 0.03]], segments: segments)
        plastic.append(outer, at: [0, 0, z])
        let rim = MeshBuilder.lathe(profile: [[0.052, y + 0.03], [0.053, y + 0.036], [0.049, y + 0.04], [0.041, y + 0.037], [0.040, y + 0.031]], segments: segments)
        metal.append(rim, at: [0, 0, z])
        let inner = MeshBuilder.lathe(profile: [[0.040, y + 0.031], [0.040, y - 0.03], [0, y - 0.03]], segments: segments)
        cupholder.append(inner, at: [0, 0, z])

        return [pad, plastic, metal, cupholder]
    }

    static func triangleCount(_ parts: [MeshBuilder]) -> Int {
        parts.reduce(0) { $0 + $1.triangleCount }
    }
}

private extension simd_float4x4 {
    static func transform(at t: SIMD3<Float>, rotation r: simd_float4x4 = matrix_identity_float4x4) -> simd_float4x4 {
        MeshBuilder.transform(at: t, rotation: r)
    }

    static func rotation(degrees: Float, axis: SIMD3<Float>) -> simd_float4x4 {
        MeshBuilder.rotation(degrees: degrees, axis: axis)
    }
}
