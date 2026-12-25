import Foundation
import simd

/// The virtual cinema's simulated auditorium.
///
/// It's FRAME's own room, so every distance and angle FRAME shows describes this room, never a
/// real theater. The dimensions are typical
/// of a ~240-seat stadium-seating multiplex house, and each one is stated here.
///
/// Coordinates are in metres. The screen sits in the plane z = 0, centred on x = 0, facing +z.
/// Rows run back along +z; y is up, with 0 at the front floor.
struct AuditoriumGeometry: Equatable, Sendable {
    /// Screen width. Typical for a room this size.
    var screenWidth: Float = 13.0
    /// Screen height, for a 2.39:1 ("scope") image.
    var screenHeight: Float = 13.0 / 2.39
    /// Bottom edge of the screen above the front floor.
    var screenBottom: Float = 1.4
    /// From the screen to the front row's seats.
    var firstRowDistance: Float = 4.6
    /// Row-to-row spacing.
    var rowDepth: Float = 1.1
    /// Each row from row C back sits this much higher than the one in front (stadium seating).
    var risePerRow: Float = 0.36
    /// Rows at the front that share the floor level before the risers start.
    var flatRows: Int = 2
    /// Seat-to-seat spacing across a row; aisle columns are the same width.
    var columnPitch: Float = 0.58
    /// Seated eye height above the row's floor.
    var eyeHeight: Float = 1.15

    static let representative = AuditoriumGeometry()

    var screenCenter: SIMD3<Float> { SIMD3(0, screenBottom + screenHeight / 2, 0) }

    /// Floor height of a row.
    func floorHeight(row: Int) -> Float {
        Float(max(0, row - (flatRows - 1))) * risePerRow
    }

    /// Where a seat sits on the floor, centred in its grid cell.
    func seatPosition(row: Int, column: Int, columnCount: Int) -> SIMD3<Float> {
        let x = (Float(column) - Float(columnCount - 1) / 2) * columnPitch
        let z = firstRowDistance + Float(row) * rowDepth
        return SIMD3(x, floorHeight(row: row), z)
    }

    /// The seated viewer's eye position for a seat.
    func eyePosition(row: Int, column: Int, columnCount: Int) -> SIMD3<Float> {
        seatPosition(row: row, column: column, columnCount: columnCount) + SIMD3(0, eyeHeight, 0)
    }

    func eyePosition(for seat: Seat, in map: SeatMap) -> SIMD3<Float> {
        eyePosition(row: seat.rowIndex, column: seat.column, columnCount: map.columnCount)
    }

    func viewing(from eye: SIMD3<Float>) -> ViewingGeometry {
        ViewingGeometry(eye: eye, room: self)
    }

    func viewing(for seat: Seat, in map: SeatMap) -> ViewingGeometry {
        viewing(from: eyePosition(for: seat, in: map))
    }

    /// Room width, wide enough for the seating and side aisles.
    func roomWidth(columnCount: Int) -> Float {
        max(screenWidth + 2.5, Float(columnCount) * columnPitch + 3.0)
    }

    /// Room depth, behind the last row.
    func roomDepth(rowCount: Int) -> Float {
        firstRowDistance + Float(rowCount) * rowDepth + 1.4
    }
}

/// What a seat sees of the screen, estimated for the representative auditorium.
struct ViewingGeometry: Equatable, Sendable {
    let eye: SIMD3<Float>
    let room: AuditoriumGeometry

    /// THX's published recommendation: the screen should fill at least this horizontal angle
    /// from the farthest seat.
    static let thxMinimumHorizontalDegrees: Double = 36

    /// Straight-line distance from the eye to the centre of the screen, in metres.
    var distanceToScreenCenter: Double {
        Double(simd_distance(eye, room.screenCenter))
    }

    /// How wide the screen appears, in degrees.
    var horizontalViewingAngle: Double {
        let depth = Double(max(eye.z, 0.01))
        let half = Double(room.screenWidth) / 2
        let x = Double(eye.x)
        return (atan((half - x) / depth) + atan((half + x) / depth)) * 180 / .pi
    }

    /// How far to the side of the screen's centre line the seat sits, in degrees.
    var offCenterAngle: Double {
        atan(abs(Double(eye.x)) / Double(max(eye.z, 0.01))) * 180 / .pi
    }

    /// How far up (positive) or down (negative) the eye looks to reach the screen's centre, in degrees.
    var verticalAngleToCenter: Double {
        let rise = Double(room.screenCenter.y - eye.y)
        let run = Double(simd_length(SIMD2(eye.x, eye.z)))
        return atan2(rise, max(run, 0.01)) * 180 / .pi
    }

    /// Whether the view meets THX's guideline. A comparison to a published figure, not a score.
    var meetsTHXRecommendation: Bool { horizontalViewingAngle >= Self.thxMinimumHorizontalDegrees }

    var distanceText: String {
        let metres = distanceToScreenCenter
        let feet = metres * 3.28084
        return "\(metres.formatted(.number.precision(.fractionLength(1)))) m (\(Int(feet.rounded())) ft)"
    }

    var horizontalAngleText: String { "\(Int(horizontalViewingAngle.rounded()))°" }
    var offCenterText: String { offCenterAngle < 1 ? "Centered" : "\(Int(offCenterAngle.rounded()))° off center" }
}

/// Where the viewer's camera sits and looks.
struct SeatCameraPose: Equatable, Sendable {
    /// Turning left/right from looking at the screen's centre, in degrees.
    static let yawLimit: Float = 75
    /// Looking up/down from the screen's centre, in degrees.
    static let pitchLimit: Float = 35

    let eye: SIMD3<Float>
    /// The direction to the screen's centre: the "matched angle".
    let baseDirection: SIMD3<Float>
    var yaw: Float = 0
    var pitch: Float = 0

    init(eye: SIMD3<Float>, target: SIMD3<Float>) {
        self.eye = eye
        baseDirection = simd_normalize(target - eye)
    }

    /// Applies a look-around offset, clamped to natural head movement.
    func looking(yaw: Float, pitch: Float) -> SeatCameraPose {
        var pose = self
        pose.yaw = min(max(yaw, -Self.yawLimit), Self.yawLimit)
        pose.pitch = min(max(pitch, -Self.pitchLimit), Self.pitchLimit)
        return pose
    }

    /// Where the camera looks, after the look-around offset.
    var direction: SIMD3<Float> {
        let baseYaw = atan2(baseDirection.x, -baseDirection.z)
        let basePitch = asin(min(max(baseDirection.y, -1), 1))
        let yawRadians = baseYaw + yaw * .pi / 180
        let pitchRadians = min(max(basePitch + pitch * .pi / 180, -.pi / 2 + 0.01), .pi / 2 - 0.01)
        return SIMD3(
            sin(yawRadians) * cos(pitchRadians),
            sin(pitchRadians),
            -cos(yawRadians) * cos(pitchRadians)
        )
    }

    /// A point to aim the camera at.
    var lookTarget: SIMD3<Float> { eye + direction * 10 }
}
