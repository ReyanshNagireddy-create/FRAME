import RealityKit
import simd
import XCTest
@testable import FRAME

/// The procedural auditorium geometry: valid meshes, sensible sizes, triangle budgets, and the
/// instanced seating.
@MainActor
final class AuditoriumMeshTests: XCTestCase {
    private let room = AuditoriumGeometry.representative

    private let map = AuditoriumLayout.map

    private func assertValid(_ mesh: MeshBuilder, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(mesh.isEmpty, "\(name) is empty", file: file, line: line)
        XCTAssertEqual(mesh.indices.count % 3, 0, "\(name) has whole triangles", file: file, line: line)
        XCTAssertEqual(mesh.normals.count, mesh.positions.count, file: file, line: line)
        XCTAssertEqual(mesh.uvs.count, mesh.positions.count, "\(name) is texture-mapped", file: file, line: line)
        XCTAssertEqual(mesh.tangents.count, mesh.positions.count, "\(name) has tangents for normal maps", file: file, line: line)
        XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.positions.count }, "\(name) indexes only its own vertices", file: file, line: line)
        XCTAssertTrue(mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, "\(name) positions are finite", file: file, line: line)
        XCTAssertTrue(mesh.normals.allSatisfy { abs(simd_length($0) - 1) < 0.001 }, "\(name) normals are unit length", file: file, line: line)
    }

    private func bounds(_ parts: [MeshBuilder]) -> (min: SIMD3<Float>, max: SIMD3<Float>) {
        var low = SIMD3<Float>(repeating: .infinity)
        var high = SIMD3<Float>(repeating: -.infinity)
        for part in parts {
            for position in part.positions {
                low = simd_min(low, position)
                high = simd_max(high, position)
            }
        }
        return (low, high)
    }

    // MARK: Primitives

    func testRoundedBoxIsRoundedAndOutwardFacing() {
        let size = SIMD3<Float>(0.5, 0.2, 0.4), radius: Float = 0.05
        let box = MeshBuilder.roundedBox(size: size, radius: radius, segments: 3)
        let half = size / 2
        let limit: SIMD3<Float> = half + SIMD3<Float>(repeating: 0.0001)
        for (position, normal) in zip(box.positions, box.normals) {
            let extent: SIMD3<Float> = simd_abs(position)
            let inside: Bool = extent.x <= limit.x && extent.y <= limit.y && extent.z <= limit.z
            XCTAssertTrue(inside, "Stays within its size")
            let facing: Float = simd_dot(position, normal)
            XCTAssertGreaterThan(facing, 0, "Normals point away from the centre")
        }
        // A sharp corner would sit at `half`; the rounded one is pulled in by r(√3 − 1)/√3 on each axis.
        let lengths: [Float] = box.positions.map { (p: SIMD3<Float>) -> Float in simd_length(p) }
        let farthest: Float = lengths.max() ?? 0
        XCTAssertLessThan(farthest, simd_length(half) - radius * 0.5)
    }

    func testPrimitivesWindTowardTheirNormals() {
        let pieces: [(String, MeshBuilder)] = [
            ("slab", .slab(width: 0.5, height: 0.7, thickness: 0.05, corners: [0.03, 0.03, 0.15, 0.15], bevel: 0.018)),
            ("cylinder", .cylinder(radius: 0.05, height: 0.1, segments: 12)),
            ("box", .box(size: [1, 2, 3])),
        ]
        for (name, piece) in pieces {
            var index = 0
            while index + 2 < piece.indices.count {
                let a = Int(piece.indices[index]), b = Int(piece.indices[index + 1]), c = Int(piece.indices[index + 2])
                let face = simd_cross(piece.positions[b] - piece.positions[a], piece.positions[c] - piece.positions[a])
                if simd_length(face) > 1e-9 {
                    XCTAssertGreaterThanOrEqual(simd_dot(face, piece.normals[a] + piece.normals[b] + piece.normals[c]), 0, "\(name) triangle \(index / 3) faces outward")
                }
                index += 3
            }
        }
    }

    func testBendingCurvesTheEdgesTowardTheSitter() {
        var panel = MeshBuilder.roundedBox(size: [0.5, 0.5, 0.08], radius: 0.03, segments: 2, interior: [4, 1, 1])
        let centreFront = panel.positions.filter { abs($0.x) < 0.01 }.map(\.z).min() ?? 0
        panel.bendAroundY(radius: 1.4)
        let edgeFront = panel.positions.filter { abs($0.x) > 0.2 }.map(\.z).min() ?? 0
        XCTAssertLessThan(edgeFront, centreFront, "The sides come forward (toward −z)")
    }

    // MARK: Seats

    func testSeatAndArmPartsAreValid() {
        for detail in SeatDetail.allCases {
            for (slot, part) in SeatModels.seat(detail, pitch: room.columnPitch).enumerated() {
                assertValid(part, "seat \(detail) slot \(slot)")
            }
            for (slot, part) in SeatModels.arm(detail).enumerated() {
                assertValid(part, "arm \(detail) slot \(slot)")
            }
        }
    }

    func testSeatTriangleBudgets() {
        let seatHigh = SeatModels.triangleCount(SeatModels.seat(.high, pitch: room.columnPitch))
        let seatLow = SeatModels.triangleCount(SeatModels.seat(.low, pitch: room.columnPitch))
        let armHigh = SeatModels.triangleCount(SeatModels.arm(.high))
        let armLow = SeatModels.triangleCount(SeatModels.arm(.low))
        XCTAssertLessThan(seatHigh, 4000)
        XCTAssertLessThan(seatLow, 1200)
        XCTAssertLessThan(armHigh, 1800)
        XCTAssertLessThan(armLow, 700)
        XCTAssertGreaterThan(seatHigh, seatLow * 2, "Full detail is meaningfully finer")
        // A full ~240-seat house at the worst case (everything high detail) stays well under a
        // million triangles.
        XCTAssertLessThan((seatHigh + armHigh) * 240, 1_000_000)
    }

    func testSeatFitsItsGridCell() {
        let parts = SeatModels.seat(.high, pitch: room.columnPitch)
        let box = bounds(parts)
        XCTAssertLessThanOrEqual(box.max.x - box.min.x, room.columnPitch - 0.02, "Clears its armrests")
        XCTAssertGreaterThanOrEqual(box.min.z, -room.rowDepth / 2, "Stays within its row")
        XCTAssertLessThanOrEqual(box.max.z, room.rowDepth / 2)
        XCTAssertEqual(box.max.y, SeatModels.backTop, accuracy: 0.03, "A high back, below seated eye height")
        XCTAssertLessThan(box.max.y, room.eyeHeight)
        XCTAssertGreaterThanOrEqual(box.min.y, 0.3, "Seat pan above the floor; the standards carry it")
    }

    // MARK: Architecture

    func testArchitectureIsValidAndWithinBudget() {
        let architecture = AuditoriumArchitecture(map: map, room: room)
        for (material, mesh) in architecture.meshes {
            assertValid(mesh, material.rawValue)
        }
        for required: ArchitectureMaterial in [.carpet, .screen, .masking, .wallFabric, .wood, .ceiling, .cloud, .stepLight, .exitSign, .contactShadow] {
            XCTAssertNotNil(architecture.meshes[required], "\(required) is built")
        }
        XCTAssertLessThan(architecture.triangleCount, 150_000)
    }

    func testScreenSitsInThePlaneTheEstimatesUse() throws {
        let screen = try XCTUnwrap(AuditoriumArchitecture(map: map, room: room).meshes[.screen])
        let xs = screen.positions.map(\.x), ys = screen.positions.map(\.y)
        XCTAssertEqual(xs.min() ?? 0, -room.screenWidth / 2, accuracy: 0.001)
        XCTAssertEqual(xs.max() ?? 0, room.screenWidth / 2, accuracy: 0.001)
        XCTAssertEqual(ys.min() ?? 0, room.screenBottom, accuracy: 0.001)
        XCTAssertEqual(ys.max() ?? 0, room.screenBottom + room.screenHeight, accuracy: 0.001)
        let centre = screen.positions.min { abs($0.x) < abs($1.x) }
        XCTAssertEqual(centre?.z ?? 1, 0, accuracy: 0.001, "The screen's centre is at z = 0, where distances are measured")
    }

    func testRisersFollowTheRows() throws {
        let carpet = try XCTUnwrap(AuditoriumArchitecture(map: map, room: room).meshes[.carpet])
        for row in map.rows.map(\.index) {
            // Between a row's front edge and its middle, the highest carpet is that row's floor:
            // the row in front ends lower, and the next row starts further back.
            let centre: Float = room.firstRowDistance + Float(row) * room.rowDepth
            let front: Float = centre - room.rowDepth / 2
            let inRange: [SIMD3<Float>] = carpet.positions.filter { (p: SIMD3<Float>) -> Bool in
                p.z >= front - 0.001 && p.z <= centre + 0.001
            }
            let top: Float? = inRange.map { (p: SIMD3<Float>) -> Float in p.y }.max()
            XCTAssertEqual(top ?? -1, room.floorHeight(row: row), accuracy: 0.001, "Row \(row) floor")
        }
    }

    // MARK: Instanced seating

    func testTexturesAndEnvironmentLoad() async {
        let assets = await AuditoriumAssets.shared()
        XCTAssertEqual(assets.loadedTextureCount, 13)
        XCTAssertNotNil(assets.environment)
    }

    func testSeatFieldPlacesEverySeatOnceWithDetailNearTheViewer() async {
        let assets = await AuditoriumAssets.shared()
        let field = SeatField(map: map, room: room, assets: assets, quality: .full, imageLight: Entity())
        await field.update(viewer: "H11", highlighted: ["A10"])
        let seated = map.seats.filter { $0.kind != .wheelchair }.count
        XCTAssertEqual(field.placedCounts.values.reduce(0, +), seated)
        XCTAssertGreaterThan(field.placedCounts[.high] ?? 0, 0)
        XCTAssertGreaterThan(field.placedCounts[.low] ?? 0, 0)
        XCTAssertEqual(field.root.children.count, AuditoriumAssets.SeatVariant.allCases.count + 1, "One entity per seat variant, plus the armrests")
    }

    func testDetailFollowsDistanceFromTheViewer() async throws {
        let assets = await AuditoriumAssets.shared()
        let field = SeatField(map: map, room: room, assets: assets, quality: .full, imageLight: Entity())
        let viewer = try XCTUnwrap(map.seat("H11"))
        XCTAssertEqual(field.detail(for: viewer, viewer: viewer), .high)
        XCTAssertEqual(field.detail(for: try XCTUnwrap(map.seat("H12")), viewer: viewer), .high)
        XCTAssertEqual(field.detail(for: try XCTUnwrap(map.seat("A1")), viewer: viewer), .low)

        let thumbnail = SeatField(map: map, room: room, assets: assets, quality: .thumbnail, imageLight: Entity())
        XCTAssertEqual(thumbnail.detail(for: viewer, viewer: viewer), .low, "Comparison thumbnails stay light")
    }

    // MARK: Camera

    func testEverySeatGetsItsOwnView() {
        let eyes = Set(map.seats.map { (seat: Seat) -> SIMD3<Int32> in
            let eye: SIMD3<Float> = room.eyePosition(for: seat, in: map)
            let centimetres: SIMD3<Float> = (eye * Float(100)).rounded(.toNearestOrEven)
            return SIMD3<Int32>(centimetres)
        })
        XCTAssertEqual(eyes.count, map.seats.count, "No two seats share a camera position")
        let front = room.viewing(for: map.seat("A10")!, in: map)
        let back = room.viewing(for: map.seat("L10")!, in: map)
        XCTAssertGreaterThan(front.horizontalViewingAngle, back.horizontalViewingAngle + 20, "The front row's screen fills far more of the view")
    }
}
