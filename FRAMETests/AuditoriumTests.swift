import ComposableArchitecture
import simd
import XCTest
@testable import FRAME

/// The virtual auditorium: its layout, viewing geometry and camera pose.
@MainActor
final class AuditoriumTests: XCTestCase {
    private let room = AuditoriumGeometry.representative

    private let map = AuditoriumLayout.map

    // MARK: Auditorium

    func testRowsRunBackAndUpFromTheScreen() {
        let a = room.seatPosition(row: 0, column: 10, columnCount: 22)
        let l = room.seatPosition(row: 11, column: 10, columnCount: 22)
        XCTAssertEqual(a.z, room.firstRowDistance, accuracy: 0.001)
        XCTAssertGreaterThan(l.z, a.z)
        XCTAssertEqual(room.floorHeight(row: 0), 0)
        XCTAssertEqual(room.floorHeight(row: 1), 0, "The front rows share the floor")
        XCTAssertEqual(room.floorHeight(row: 2), room.risePerRow, accuracy: 0.001, "Risers start at row C")
        XCTAssertGreaterThan(room.floorHeight(row: 11), room.floorHeight(row: 10))
    }

    func testSeatingIsCenteredOnTheScreen() {
        let left = room.seatPosition(row: 5, column: 0, columnCount: 22)
        let right = room.seatPosition(row: 5, column: 21, columnCount: 22)
        XCTAssertEqual(left.x, -right.x, accuracy: 0.001)
        XCTAssertEqual(room.seatPosition(row: 5, column: 10, columnCount: 21).x, 0, accuracy: 0.001)
        XCTAssertEqual(room.eyePosition(row: 5, column: 10, columnCount: 22).y - room.floorHeight(row: 5), room.eyeHeight, accuracy: 0.001)
    }

    // MARK: Viewing geometry

    func testViewingGeometryMatchesHandCalculation() {
        // Eye 10 m back on the centre line, 1.15 m up.
        let viewing = room.viewing(from: SIMD3(0, 1.15, 10))
        let centerY = Double(room.screenBottom + room.screenHeight / 2)
        let rise = centerY - 1.15
        XCTAssertEqual(viewing.distanceToScreenCenter, sqrt(rise * rise + 100), accuracy: 0.001)
        XCTAssertEqual(viewing.horizontalViewingAngle, 2 * atan(6.5 / 10) * 180 / .pi, accuracy: 0.01)
        XCTAssertEqual(viewing.offCenterAngle, 0, accuracy: 0.001)
        XCTAssertEqual(viewing.verticalAngleToCenter, atan2(rise, 10) * 180 / .pi, accuracy: 0.01)
        XCTAssertEqual(viewing.offCenterText, "Centered")
    }

    func testOffCenterSeatsAreSymmetric() {
        let left = room.viewing(from: SIMD3(-3, 1.5, 9))
        let right = room.viewing(from: SIMD3(3, 1.5, 9))
        XCTAssertEqual(left.offCenterAngle, right.offCenterAngle, accuracy: 0.001)
        XCTAssertEqual(left.horizontalViewingAngle, right.horizontalViewingAngle, accuracy: 0.001)
        XCTAssertLessThan(left.horizontalViewingAngle, room.viewing(from: SIMD3(0, 1.5, 9)).horizontalViewingAngle,
                          "The screen looks narrower from the side")
    }

    func testTheScreenShrinksWithDistance() {
        let near = room.viewing(from: SIMD3(0, 1.2, 5))
        let far = room.viewing(from: SIMD3(0, 3, 16))
        XCTAssertGreaterThan(near.horizontalViewingAngle, far.horizontalViewingAngle)
        XCTAssertGreaterThan(far.distanceToScreenCenter, near.distanceToScreenCenter)
    }

    func testTHXComparisonIsAThresholdNotAScore() {
        XCTAssertTrue(room.viewing(from: SIMD3(0, 1.2, 10)).meetsTHXRecommendation)
        // 2·atan(6.5 / 30) ≈ 24°: narrower than the 36° guideline.
        let far = room.viewing(from: SIMD3(0, 1.2, 30))
        XCTAssertFalse(far.meetsTHXRecommendation)
    }

    func testEverySeatInTheRoomMeetsTHX() {
        // The representative room is designed like a real stadium house: even the back corners
        // clear THX's 36° guideline.
        for seat in map.seats {
            XCTAssertTrue(room.viewing(for: seat, in: map).meetsTHXRecommendation, seat.id)
        }
    }

    // MARK: Camera

    func testCameraStartsAimedAtTheScreenCenter() {
        let eye = room.eyePosition(row: 7, column: 3, columnCount: 22)
        let pose = SeatCameraPose(eye: eye, target: room.screenCenter)
        let expected = simd_normalize(room.screenCenter - eye)
        XCTAssertEqual(simd_distance(pose.direction, expected), 0, accuracy: 0.0001)
    }

    func testLookingAroundIsLimitedToNaturalHeadMovement() {
        let pose = SeatCameraPose(eye: SIMD3(0, 1.2, 10), target: room.screenCenter).looking(yaw: 200, pitch: -90)
        XCTAssertEqual(pose.yaw, SeatCameraPose.yawLimit)
        XCTAssertEqual(pose.pitch, -SeatCameraPose.pitchLimit)
    }

    func testTurningRightLooksRight() {
        let base = SeatCameraPose(eye: SIMD3(0, 1.2, 10), target: SIMD3(0, 1.2, 0))
        XCTAssertGreaterThan(base.looking(yaw: 30, pitch: 0).direction.x, 0.4)
        XCTAssertLessThan(base.looking(yaw: -30, pitch: 0).direction.x, -0.4)
        XCTAssertGreaterThan(base.looking(yaw: 0, pitch: 20).direction.y, 0.3)
    }

    // MARK: Seat mesh

    func testSeatMeshFacesWindOutward() {
        var builder = MeshBuilder()
        builder.append(.box(size: [0.5, 0.4, 0.3]), at: [1, 2, 3])
        XCTAssertEqual(builder.positions.count, 24)
        XCTAssertEqual(builder.indices.count, 36)
        for face in 0..<6 {
            let i = builder.indices[face * 6 ..< face * 6 + 3].map(Int.init)
            let p0 = builder.positions[i[0]], p1 = builder.positions[i[1]], p2 = builder.positions[i[2]]
            let winding = simd_normalize(simd_cross(p1 - p0, p2 - p0))
            XCTAssertEqual(simd_dot(winding, builder.normals[i[0]]), 1, accuracy: 0.0001, "Face \(face) winds counter-clockwise toward its normal")
        }
    }

    // MARK: Layout

    func testTheLayoutIsWellFormed() {
        XCTAssertEqual(map.rows.map(\.label), AuditoriumLayout.rowLabels)
        XCTAssertEqual(Set(map.seats.map(\.id)).count, map.seats.count, "Seat ids are unique")
        for row in map.rows {
            XCTAssertEqual(row.seats.map(\.number), Array(1...row.seats.count), "Seats numbered left to right")
            XCTAssertFalse(row.seats.contains { $0.column == 4 || $0.column == 17 }, "Aisles stay clear")
            XCTAssertTrue(row.seats.allSatisfy { (0..<map.columnCount).contains($0.column) })
        }
        let wheelchair = map.seats.filter { $0.kind == .wheelchair }
        XCTAssertEqual(wheelchair.count, 2)
        for space in wheelchair {
            XCTAssertTrue(map.seats.contains { $0.kind == .companion && $0.row == space.row && abs($0.column - space.column) == 1 },
                          "Every wheelchair space has a companion seat beside it")
        }
        XCTAssertTrue(map.seats.contains { $0.kind == .premium })
    }
}
