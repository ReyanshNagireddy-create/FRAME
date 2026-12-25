import simd

/// Every surface of the auditorium shell that shares a material, merged into one mesh each, so
/// the whole room renders in a few dozen draw calls.
enum ArchitectureMaterial: String, CaseIterable, Sendable {
    case carpet
    case nosing
    case stepLight
    case stage
    case stageLight
    case masking
    case screen
    case wallBase
    case wallFabric
    case wood
    case metal
    case darkMetal
    case ceiling
    case cloud
    case downlightLamp
    case cove
    case exitSign
    case door
    case speaker
    case sconceLamp
    case port
    case wheelchair
    // Translucent overlays: soft shadows and light pools.
    case contactShadow
    case cornerShadow
    case glowWarm
    case glowAmber
    case glowCool
    case glowGreen

    var isOverlay: Bool {
        switch self {
        case .contactShadow, .cornerShadow, .glowWarm, .glowAmber, .glowCool, .glowGreen: true
        default: false
        }
    }
}

/// The shell of the representative auditorium around a seat map: floor and risers, aisle steps,
/// screen wall, side walls, ceiling, doors and fixtures. Pure geometry; built off the main actor.
struct AuditoriumArchitecture: Sendable {
    /// The screen's curve, a circle this many metres across in plan. The cinema's projection
    /// panel follows the same curve.
    static let screenCurveRadius: Float = 40

    var meshes: [ArchitectureMaterial: MeshBuilder] = [:]
    let width: Float
    let depth: Float
    let ceiling: Float
    let lastFloor: Float

    var triangleCount: Int { meshes.values.reduce(0) { $0 + $1.triangleCount } }

    init(map: SeatMap, room: AuditoriumGeometry) {
        let layout = Layout(map: map, room: room)
        width = layout.width
        depth = layout.depth
        ceiling = layout.ceiling
        lastFloor = layout.lastFloor
        buildFloor(layout)
        buildScreenWall(layout)
        buildSideWalls(layout)
        buildCeilingAndBackWall(layout)
    }

    // MARK: Layout

    /// Room dimensions shared by every part of the build.
    struct Layout {
        let map: SeatMap
        let room: AuditoriumGeometry
        let width: Float
        let depth: Float
        let ceiling: Float
        let lastFloor: Float
        let halfWidth: Float
        /// Seat blocks and aisles across the room, left to right.
        let spans: [(x0: Float, x1: Float, isAisle: Bool)]

        init(map: SeatMap, room: AuditoriumGeometry) {
            self.map = map
            self.room = room
            width = room.roomWidth(columnCount: map.columnCount)
            depth = room.roomDepth(rowCount: map.rows.count)
            lastFloor = room.floorHeight(row: max(0, map.rows.count - 1))
            ceiling = max(room.screenBottom + room.screenHeight + 2.2, lastFloor + room.eyeHeight + 3.2)
            halfWidth = width / 2

            let used = Set(map.seats.map(\.column))
            var spans: [(Float, Float, Bool)] = []
            var cursor = -width / 2
            var column = 0
            while column < map.columnCount {
                guard used.contains(column) else { column += 1; continue }
                var last = column
                while last + 1 < map.columnCount, used.contains(last + 1) { last += 1 }
                let x0 = Self.columnX(column, room: room, columns: map.columnCount) - room.columnPitch / 2
                let x1 = Self.columnX(last, room: room, columns: map.columnCount) + room.columnPitch / 2
                if x0 > cursor + 0.01 { spans.append((cursor, x0, true)) }
                spans.append((x0, x1, false))
                cursor = x1
                column = last + 1
            }
            if cursor < width / 2 - 0.01 { spans.append((cursor, width / 2, true)) }
            self.spans = spans
        }

        static func columnX(_ column: Int, room: AuditoriumGeometry, columns: Int) -> Float {
            (Float(column) - Float(columns - 1) / 2) * room.columnPitch
        }

        func rowCenter(_ row: Int) -> Float { room.firstRowDistance + Float(row) * room.rowDepth }

        /// Where the risers begin: the front edge of the first raised row.
        var riseStart: Float { rowCenter(room.flatRows) - room.rowDepth / 2 }

        /// A straight line through the aisle step nosings, for things that follow the slope
        /// (wall panels, rails). Flat at the front and behind the last row.
        func slope(_ z: Float) -> Float {
            guard map.rows.count > room.flatRows else { return 0 }
            let rise: Float = room.risePerRow
            let run: Float = (z - riseStart) / room.rowDepth
            let height: Float = rise / 2 + run * rise
            return min(max(height, 0), lastFloor)
        }
    }

    // MARK: Building helpers

    private mutating func add(_ material: ArchitectureMaterial, _ piece: MeshBuilder, transform: simd_float4x4 = matrix_identity_float4x4, uv: MeshBuilder.UVMapping = .box()) {
        meshes[material, default: MeshBuilder()].append(piece, transform: transform, uv: uv)
    }

    private mutating func add(_ material: ArchitectureMaterial, _ piece: MeshBuilder, at position: SIMD3<Float>, uv: MeshBuilder.UVMapping = .box()) {
        add(material, piece, transform: MeshBuilder.translation(position), uv: uv)
    }

    /// An axis-aligned block between two corners.
    private mutating func block(_ material: ArchitectureMaterial, x: ClosedRange<Float>, y: ClosedRange<Float>, z: ClosedRange<Float>) {
        let size = SIMD3(x.upperBound - x.lowerBound, y.upperBound - y.lowerBound, z.upperBound - z.lowerBound)
        guard size.min() > 0 else { return }
        let center = SIMD3(x.lowerBound + x.upperBound, y.lowerBound + y.upperBound, z.lowerBound + z.upperBound) / 2
        add(material, .box(size: size), at: center)
    }

    /// A flat overlay quad facing `facing`, mapped with `uv` (low corner at the first point).
    private mutating func overlay(_ material: ArchitectureMaterial, _ corners: [SIMD3<Float>], facing: SIMD3<Float>, uv: (SIMD2<Float>, SIMD2<Float>) = ([0, 0], [1, 1])) {
        var quad = MeshBuilder.quad(corners[0], corners[1], corners[2], corners[3], uv: uv)
        quad.normals = Array(repeating: simd_normalize(facing), count: 4)
        quad.orientToNormals()
        add(material, quad, uv: .explicit)
    }

    /// A horizontal overlay on the floor, facing up: `back` edge first so `uv.lo.y` sits there.
    private mutating func floorOverlay(_ material: ArchitectureMaterial, x: ClosedRange<Float>, y: Float, zBack: Float, zFront: Float, uv: (SIMD2<Float>, SIMD2<Float>) = ([0, 0], [1, 1])) {
        overlay(material, [
            [x.lowerBound, y, zBack], [x.upperBound, y, zBack], [x.upperBound, y, zFront], [x.lowerBound, y, zFront],
        ], facing: [0, 1, 0], uv: uv)
    }

    /// A vertical overlay on a side wall plane at `x`, facing into the room; bottom edge first.
    private mutating func wallOverlay(_ material: ArchitectureMaterial, x: Float, side: Float, y: ClosedRange<Float>, z: ClosedRange<Float>, uv: (SIMD2<Float>, SIMD2<Float>) = ([0, 0], [1, 1])) {
        overlay(material, [
            [x, y.lowerBound, z.lowerBound], [x, y.lowerBound, z.upperBound], [x, y.upperBound, z.upperBound], [x, y.upperBound, z.lowerBound],
        ], facing: [-side, 0, 0], uv: uv)
    }

    /// A rounded box stretched between a sloped bottom edge and a top edge along a side wall.
    private mutating func slopedPanel(_ material: ArchitectureMaterial, x: Float, thickness: Float, z: ClosedRange<Float>, bottom: (Float) -> Float, top: (Float) -> Float, radius: Float) {
        let length = z.upperBound - z.lowerBound
        guard length > 0.05 else { return }
        var piece = MeshBuilder.roundedBox(size: [thickness, 1, length], radius: radius, segments: 1, interior: [1, 1, 2])
        let zMid = (z.lowerBound + z.upperBound) / 2
        for i in piece.positions.indices {
            let p = piece.positions[i]
            let worldZ = zMid + p.z
            let y0 = bottom(worldZ), y1 = top(worldZ)
            piece.positions[i] = SIMD3(x + p.x, y0 + (p.y + 0.5) * (y1 - y0), worldZ)
        }
        add(material, piece)
    }

    // MARK: Floor, risers and aisle steps

    private mutating func buildFloor(_ layout: Layout) {
        let room = layout.room
        let rd = room.rowDepth
        let full = -layout.halfWidth...layout.halfWidth

        // In front of the seating, and the stage below the screen.
        let frontEdge = room.firstRowDistance - rd / 2
        block(.carpet, x: full, y: -0.02...0, z: 0...frontEdge)
        block(.stage, x: full, y: 0...0.5, z: 0...0.9)
        add(.stageLight, .box(size: [layout.width - 0.6, 0.008, 0.006]), at: [0, 0.47, 0.903])
        floorOverlay(.glowAmber, x: (-layout.halfWidth + 0.5)...(layout.halfWidth - 0.5), y: 0.003, zBack: 0.9, zFront: 2.4, uv: ([0, 0.5], [1, 1]))

        for row in layout.map.rows.map(\.index) {
            let zc = layout.rowCenter(row)
            let zf = zc - rd / 2, zb = zc + rd / 2
            let top = room.floorHeight(row: row)
            let previous = row == 0 ? 0 : room.floorHeight(row: row - 1)
            let rise = top - previous
            for span in layout.spans {
                let x = span.x0...span.x1
                if span.isAisle, rise > 0.01 {
                    // Two half-height steps per row in the aisles, with lit nosings.
                    let mid = previous + rise / 2
                    block(.carpet, x: x, y: -0.02...mid, z: zf...zc)
                    block(.carpet, x: x, y: -0.02...top, z: zc...zb)
                    stepNosing(x: x, top: mid, front: zf, below: previous)
                    stepNosing(x: x, top: top, front: zc, below: mid)
                } else {
                    block(.carpet, x: x, y: -0.02...max(top, 0), z: zf...zb)
                    if !span.isAisle {
                        // Soft shadow pooled under the seats.
                        floorOverlay(.contactShadow, x: (span.x0 + 0.04)...(span.x1 - 0.04), y: top + 0.002, zBack: zc + 0.36, zFront: zc - 0.34)
                    }
                }
            }
            // Ambient occlusion where this row's floor meets the next riser.
            if row + 1 < layout.map.rows.count, room.floorHeight(row: row + 1) > top + 0.01 {
                floorOverlay(.cornerShadow, x: full, y: top + 0.003, zBack: zb, zFront: zb - 0.32)
            }
        }

        // The cross aisle behind the last row.
        let back = layout.rowCenter(layout.map.rows.count - 1) + rd / 2
        block(.carpet, x: full, y: -0.02...layout.lastFloor, z: back...layout.depth)

        // Small warm lights low on the aisle-end standards, pooling on the aisle floor.
        let pitch = room.columnPitch
        let seated = layout.map.seats.filter { $0.kind != .wheelchair }
        var columnsByRow: [Int: Set<Int>] = [:]
        for seat in seated { columnsByRow[seat.rowIndex, default: []].insert(seat.column) }
        for seat in seated {
            let p = room.seatPosition(row: seat.rowIndex, column: seat.column, columnCount: layout.map.columnCount)
            let columns = columnsByRow[seat.rowIndex] ?? []
            for side: Float in [-1, 1] where !columns.contains(seat.column + Int(side)) {
                let faceX = p.x + side * (pitch / 2 + 0.027)
                add(.stepLight, .box(size: [0.004, 0.025, 0.06]), at: [faceX, p.y + 0.13, p.z - 0.02])
                let x0 = side < 0 ? faceX - 0.6 : faceX, x1 = side < 0 ? faceX : faceX + 0.6
                floorOverlay(.glowAmber, x: x0...x1, y: p.y + 0.004, zBack: p.z + 0.35, zFront: p.z - 0.4, uv: side < 0 ? ([0, 0], [0.5, 1]) : ([0.5, 0], [1, 1]))
            }
        }

        // Wheelchair spaces: open floor marked with the access symbol.
        for seat in layout.map.seats where seat.kind == .wheelchair {
            let p = room.seatPosition(row: seat.rowIndex, column: seat.column, columnCount: layout.map.columnCount)
            overlay(.wheelchair, [
                [p.x - 0.26, p.y + 0.004, p.z + 0.26], [p.x + 0.26, p.y + 0.004, p.z + 0.26],
                [p.x + 0.26, p.y + 0.004, p.z - 0.26], [p.x - 0.26, p.y + 0.004, p.z - 0.26],
            ], facing: [0, 1, 0])
        }
    }

    /// A rubber nosing on a step edge with an amber LED strip in its face, lighting the tread
    /// below.
    private mutating func stepNosing(x: ClosedRange<Float>, top: Float, front: Float, below: Float) {
        let width = x.upperBound - x.lowerBound
        let center = (x.lowerBound + x.upperBound) / 2
        add(.nosing, .roundedBox(size: [width - 0.02, 0.03, 0.045], radius: 0.012, segments: 1), at: [center, top - 0.013, front + 0.012])
        add(.stepLight, .box(size: [width * 0.82, 0.006, 0.004]), at: [center, top - 0.016, front - 0.011])
        floorOverlay(.glowAmber, x: (center - width * 0.48)...(center + width * 0.48), y: below + 0.004, zBack: front, zFront: front - 0.5, uv: ([0, 0.5], [1, 1]))
    }

    // MARK: Screen wall

    private mutating func buildScreenWall(_ layout: Layout) {
        let room = layout.room
        // Black velour behind the screen; dark acoustic wall beyond it.
        let maskingHalf = room.screenWidth / 2 + 1.2
        block(.masking, x: -maskingHalf...maskingHalf, y: 0...layout.ceiling, z: -0.15...(-0.05))
        for side: Float in [-1, 1] {
            let inner = side * maskingHalf, outer = side * layout.halfWidth
            block(.wallBase, x: min(inner, outer)...max(inner, outer), y: 0...layout.ceiling, z: -0.15...(-0.05))
            // Fabric panels between wood fins, with a sconce flanking the screen.
            let span = abs(outer - inner)
            let panelCount = max(1, Int((span / 1.1).rounded()))
            let panelWidth = span / Float(panelCount)
            for k in 0..<panelCount {
                let x = inner + side * (Float(k) + 0.5) * panelWidth
                add(.wallFabric, .roundedBox(size: [panelWidth - 0.12, layout.ceiling - 2.2, 0.06], radius: 0.025, segments: 1), at: [x, 1.1 + (layout.ceiling - 2.2) / 2, -0.02])
            }
            for k in 0...panelCount {
                let x = inner + side * Float(k) * panelWidth
                add(.wood, .roundedBox(size: [0.12, layout.ceiling, 0.12], radius: 0.012, segments: 1), at: [x, layout.ceiling / 2, -0.0])
            }
            let sconceX = inner + side * span * 0.5
            let y: Float = 3.4
            add(.metal, .roundedBox(size: [0.2, 0.3, 0.12], radius: 0.04, segments: 2), at: [sconceX, y, 0.1])
            add(.sconceLamp, .box(size: [0.15, 0.012, 0.08]), at: [sconceX, y + 0.152, 0.1])
            overlay(.glowWarm, [[sconceX - 0.8, y + 0.05, 0.065], [sconceX + 0.8, y + 0.05, 0.065], [sconceX + 0.8, y + 2.4, 0.065], [sconceX - 0.8, y + 2.4, 0.065]], facing: [0, 0, 1], uv: ([0, 0.5], [1, 1]))
            overlay(.glowWarm, [[sconceX - 0.35, y - 0.75, 0.065], [sconceX + 0.35, y - 0.75, 0.065], [sconceX + 0.35, y - 0.1, 0.065], [sconceX - 0.35, y - 0.1, 0.065]], facing: [0, 0, 1], uv: ([0, 0], [1, 0.5]))
        }

        // The screen: a shallow curve, its centre in the plane z = 0 that every estimate uses.
        let halfScreen = room.screenWidth / 2
        let top = room.screenBottom + room.screenHeight
        let radius = Self.screenCurveRadius
        add(.screen, .curvedPanel(x0: -halfScreen, x1: halfScreen, y0: room.screenBottom, y1: top, radius: radius, offset: 0, columns: 32), uv: .explicit)

        // Masking borders that follow the curve.
        let border: Float = 0.7
        add(.masking, .curvedPanel(x0: -halfScreen - border, x1: halfScreen + border, y0: top, y1: top + 0.5, radius: radius, offset: 0, columns: 32), uv: .box())
        add(.masking, .curvedPanel(x0: -halfScreen - border, x1: halfScreen + border, y0: room.screenBottom - 0.35, y1: room.screenBottom, radius: radius, offset: 0, columns: 32), uv: .box())
        for side: Float in [-1, 1] {
            let x0 = side < 0 ? -halfScreen - border : halfScreen
            add(.masking, .curvedPanel(x0: x0, x1: x0 + border, y0: room.screenBottom, y1: top, radius: radius, offset: 0, columns: 3), uv: .box())
        }
    }

    // MARK: Side walls

    private mutating func buildSideWalls(_ layout: Layout) {
        let ceiling = layout.ceiling
        let halfWidth = layout.halfWidth
        let slope = layout.slope

        for side: Float in [-1, 1] {
            // The structural wall.
            block(.wallBase, x: side < 0 ? (-halfWidth - 0.1)...(-halfWidth) : halfWidth...(halfWidth + 0.1), y: 0...(ceiling + 0.1), z: -0.15...(layout.depth + 0.1))

            // Bays of fabric panels between dark wood pilasters.
            let zStart: Float = 3.8, zEnd = layout.depth - 0.4
            let bays = max(1, Int(((zEnd - zStart) / 2.4).rounded()))
            let bayLength = (zEnd - zStart) / Float(bays)
            let pilasterX = side * (halfWidth - 0.06)
            for k in 0...bays {
                let z = zStart + Float(k) * bayLength
                add(.wood, .roundedBox(size: [0.12, ceiling, 0.18], radius: 0.012, segments: 1), at: [pilasterX, ceiling / 2, z])

                // Sconces on the inner pilasters, washing the wall above with warm light.
                if k > 0, k < bays {
                    let y = slope(z) + 2.6
                    let fixtureX = side * (halfWidth - 0.18)
                    add(.metal, .roundedBox(size: [0.12, 0.3, 0.2], radius: 0.04, segments: 2), at: [fixtureX, y, z])
                    add(.sconceLamp, .box(size: [0.08, 0.012, 0.15]), at: [fixtureX, y + 0.152, z])
                    let washX = side * (halfWidth - 0.122)
                    wallOverlay(.glowWarm, x: washX, side: side, y: (y + 0.05)...(y + 2.2), z: (z - 0.75)...(z + 0.75), uv: ([0, 0.5], [1, 1]))
                    wallOverlay(.glowWarm, x: washX, side: side, y: (y - 0.7)...(y - 0.1), z: (z - 0.3)...(z + 0.3), uv: ([0, 0], [1, 0.5]))
                }
            }
            for k in 0..<bays {
                let z0 = zStart + Float(k) * bayLength + 0.11, z1 = zStart + Float(k + 1) * bayLength - 0.11
                // Acoustic fabric panel whose bottom follows the floor slope.
                slopedPanel(.wallFabric, x: side * (halfWidth - 0.03), thickness: 0.06, z: z0...z1, bottom: { slope($0) + 1.0 }, top: { _ in ceiling - 1.0 }, radius: 0.025)
                // Chair rail.
                slopedPanel(.wood, x: side * (halfWidth - 0.045), thickness: 0.05, z: z0...z1, bottom: { slope($0) + 0.92 }, top: { slope($0) + 0.98 }, radius: 0.012)
                // Surround speakers on alternate bays.
                if k % 2 == 1 {
                    let z = (z0 + z1) / 2
                    add(.speaker, .roundedBox(size: [0.24, 0.5, 0.36], radius: 0.03, segments: 1), at: [side * (halfWidth - 0.18), slope(z) + 4.2, z])
                }
            }

            // Cove lighting along the top of the wall.
            add(.cove, .box(size: [0.03, 0.02, layout.depth - 1.0]), at: [side * (halfWidth - 0.25), ceiling - 0.12, layout.depth / 2])
            wallOverlay(.glowWarm, x: side * (halfWidth - 0.065), side: side, y: (ceiling - 1.4)...(ceiling - 0.1), z: 0.5...(layout.depth - 0.5), uv: ([0, 0], [1, 0.5]))

            // Handrail along the side aisle, on brackets at the pilasters.
            let railX = side * (halfWidth - 0.26)
            let railStart = layout.riseStart - 0.4
            let railEnd = layout.rowCenter(layout.map.rows.count - 1) + layout.room.rowDepth / 2
            if railEnd > railStart + 1 {
                add(.metal, .tube(from: [railX, slope(railStart) + 0.92, railStart], to: [railX, slope(railEnd) + 0.92, railEnd], radius: 0.022, segments: 12))
                for k in 0...bays {
                    let z = zStart + Float(k) * bayLength
                    guard z > railStart, z < railEnd else { continue }
                    let y = slope(z) + 0.92
                    add(.metal, .tube(from: [side * (halfWidth - 0.12), y - 0.06, z], to: [railX, y - 0.01, z], radius: 0.012, segments: 8))
                }
            }

            // Exit doors near the screen and at the back, with lit blade signs.
            exitDoor(side: side, halfWidth: halfWidth, floor: 0, z: 2.6)
            exitDoor(side: side, halfWidth: halfWidth, floor: layout.lastFloor, z: layout.depth - 1.3)
        }
    }

    private mutating func exitDoor(side: Float, halfWidth: Float, floor: Float, z: Float) {
        let wallX = side * halfWidth
        add(.door, .box(size: [0.06, 2.25, 1.3]), at: [wallX - side * 0.02, floor + 1.125, z])
        add(.darkMetal, .box(size: [0.1, 0.1, 1.5]), at: [wallX - side * 0.03, floor + 2.3, z])
        for dz: Float in [-0.7, 0.7] {
            add(.darkMetal, .box(size: [0.1, 2.35, 0.1]), at: [wallX - side * 0.03, floor + 1.175, z + dz])
        }
        add(.metal, .tube(from: [wallX - side * 0.09, floor + 1.0, z - 0.55], to: [wallX - side * 0.09, floor + 1.0, z + 0.55], radius: 0.018, segments: 10))

        // Blade sign sticking out from the wall, readable from both directions.
        let signX = wallX - side * 0.22
        let y = floor + 2.62
        add(.darkMetal, .box(size: [0.36, 0.15, 0.03]), at: [signX, y, z])
        for facing: Float in [1, -1] {
            let faceZ = z + facing * 0.0155
            let left = signX - facing * 0.17, right = signX + facing * 0.17
            overlay(.exitSign, [[left, y - 0.065, faceZ], [right, y - 0.065, faceZ], [right, y + 0.065, faceZ], [left, y + 0.065, faceZ]], facing: [0, 0, facing])
        }
        wallOverlay(.glowGreen, x: wallX - side * 0.002, side: side, y: (y - 0.35)...(y + 0.35), z: (z - 0.5)...(z + 0.5))
    }

    // MARK: Ceiling and back wall

    private mutating func buildCeilingAndBackWall(_ layout: Layout) {
        let ceiling = layout.ceiling
        let full = -layout.halfWidth...layout.halfWidth
        block(.ceiling, x: full, y: ceiling...(ceiling + 0.1), z: -0.15...(layout.depth + 0.1))
        block(.wallBase, x: full, y: 0...ceiling, z: layout.depth...(layout.depth + 0.1))

        // Acoustic clouds hung below the ceiling, with dimmed recessed downlights.
        let columns = 4
        let cloudWidth = (layout.width - 1.2) / Float(columns) - 0.35
        let cloudY = ceiling - 0.45
        var z: Float = 2.2
        while z < layout.depth - 1.2 {
            for column in 0..<columns {
                let x = -layout.halfWidth + 0.6 + (Float(column) + 0.5) * (layout.width - 1.2) / Float(columns)
                add(.cloud, .roundedBox(size: [cloudWidth, 0.08, 2.6], radius: 0.03, segments: 1), at: [x, cloudY, z])
                for dz: Float in [-0.65, 0.65] {
                    add(.metal, .cylinder(radius: 0.075, height: 0.03, segments: 12), at: [x, cloudY - 0.055, z + dz])
                    add(.downlightLamp, .cylinder(radius: 0.055, height: 0.006, segments: 12), at: [x, cloudY - 0.071, z + dz])
                    let y = cloudY - 0.076
                    overlay(.glowWarm, [[x - 0.2, y, z + dz - 0.2], [x + 0.2, y, z + dz - 0.2], [x + 0.2, y, z + dz + 0.2], [x - 0.2, y, z + dz + 0.2]], facing: [0, -1, 0])
                }
            }
            z += 3.0
        }

        // Projection ports in the back wall.
        let portY = ceiling - 1.6
        for x: Float in [-0.8, 0.8] {
            let faceZ = layout.depth - 0.002
            overlay(.port, [[x + 0.25, portY - 0.16, faceZ], [x - 0.25, portY - 0.16, faceZ], [x - 0.25, portY + 0.16, faceZ], [x + 0.25, portY + 0.16, faceZ]], facing: [0, 0, -1])
            overlay(.glowCool, [[x + 0.7, portY - 0.5, faceZ - 0.001], [x - 0.7, portY - 0.5, faceZ - 0.001], [x - 0.7, portY + 0.5, faceZ - 0.001], [x + 0.7, portY + 0.5, faceZ - 0.001]], facing: [0, 0, -1])
        }
    }
}
