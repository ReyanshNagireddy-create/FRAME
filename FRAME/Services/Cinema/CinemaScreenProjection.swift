import CoreGraphics
import Foundation
import simd

/// Where the cinema's screen appears on the display, so YouTube's player can sit on it.
enum CinemaScreenProjection {
    /// The four corners of a picture area on the curved screen, top-left first, clockwise.
    static func corners(of area: CinemaScreen.Area, curveRadius: Float, standoff: Float) -> [SIMD3<Float>] {
        let halfWidth = area.halfWidth
        // The screen bows toward the audience; its edges sit slightly forward of its centre.
        let z = curveRadius - (curveRadius * curveRadius - halfWidth * halfWidth).squareRoot() + standoff
        return [
            SIMD3(-halfWidth, area.top, z), SIMD3(halfWidth, area.top, z),
            SIMD3(halfWidth, area.bottom, z), SIMD3(-halfWidth, area.bottom, z),
        ]
    }

    /// A world point on the display, for a camera looking down its -Z axis with a horizontal field
    /// of view (as RealityKit's camera is set up here). Nil when the point is behind the camera.
    static func project(_ point: SIMD3<Float>, camera: simd_float4x4, horizontalFieldOfView degrees: Float, viewport: CGSize) -> CGPoint? {
        guard viewport.width > 0, viewport.height > 0 else { return nil }
        let column = { (c: SIMD4<Float>) in SIMD3(c.x, c.y, c.z) }
        let position = column(camera.columns.3)
        let right = simd_normalize(column(camera.columns.0))
        let up = simd_normalize(column(camera.columns.1))
        let forward = -simd_normalize(column(camera.columns.2))
        let offset = point - position
        let depth = simd_dot(offset, forward)
        guard depth > 1e-4 else { return nil }
        let tanHorizontal = tan(degrees * .pi / 360)
        let tanVertical = tanHorizontal * Float(viewport.height / viewport.width)
        let x = simd_dot(offset, right) / (depth * tanHorizontal)
        let y = simd_dot(offset, up) / (depth * tanVertical)
        return CGPoint(x: CGFloat(1 + x) / 2 * viewport.width, y: CGFloat(1 - y) / 2 * viewport.height)
    }

    /// The largest centered rectangle of `aspect` inside a (possibly trapezoidal) projected quad,
    /// given top-left first, clockwise.
    static func inscribedRect(in quad: [CGPoint], aspect: CGFloat) -> CGRect? {
        guard quad.count == 4, aspect > 0 else { return nil }
        let left = max(quad[0].x, quad[3].x), right = min(quad[1].x, quad[2].x)
        let top = max(quad[0].y, quad[1].y), bottom = min(quad[2].y, quad[3].y)
        guard right > left, bottom > top else { return nil }
        let boxWidth = right - left, boxHeight = bottom - top
        let size = boxWidth / boxHeight > aspect
            ? CGSize(width: boxHeight * aspect, height: boxHeight)
            : CGSize(width: boxWidth, height: boxWidth / aspect)
        return CGRect(x: left + (boxWidth - size.width) / 2, y: top + (boxHeight - size.height) / 2, width: size.width, height: size.height)
    }
}

