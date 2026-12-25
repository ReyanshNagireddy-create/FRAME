import AVFoundation
import RealityKit
import UIKit

/// The virtual cinema's projection: the part of the screen a video lights up, showing the video
/// itself through RealityKit's `VideoMaterial`.
///
/// The picture is real geometry in the auditorium, a curved panel just in front of the screen.
/// So it's seen in true perspective from every seat (larger from the front row, angled from the
/// sides) and stays on the screen when the viewer looks away. AVFoundation decodes the video in
/// hardware; RealityKit samples it as a texture.
@MainActor
enum CinemaScreen {
    /// The lit part of the screen, in auditorium coordinates.
    struct Area: Equatable, Sendable {
        var halfWidth: Float
        var bottom: Float
        var top: Float

        var aspect: Float { (halfWidth * 2) / (top - bottom) }
    }

    static let panelName = "CinemaProjection"
    /// How far in front of the screen surface the picture sits, so the two never flicker.
    static let standoff: Float = 0.012

    /// Where a video of the given shape appears. Wider-than-screen video fills the width and is
    /// letterboxed; narrower video (flat films, most trailers) fills the height and is
    /// pillarboxed, the way cinemas mask flat films on a scope screen. Never stretched.
    nonisolated static func projectionArea(videoAspect: Float, room: AuditoriumGeometry) -> Area {
        let screenAspect = room.screenWidth / room.screenHeight
        guard videoAspect.isFinite, videoAspect > 0 else {
            return Area(halfWidth: room.screenWidth / 2, bottom: room.screenBottom, top: room.screenBottom + room.screenHeight)
        }
        if videoAspect >= screenAspect {
            let height = room.screenWidth / videoAspect
            let bottom = room.screenBottom + (room.screenHeight - height) / 2
            return Area(halfWidth: room.screenWidth / 2, bottom: bottom, top: bottom + height)
        }
        let width = room.screenHeight * videoAspect
        return Area(halfWidth: width / 2, bottom: room.screenBottom, top: room.screenBottom + room.screenHeight)
    }

    /// The projection panel for a video, following the screen's curve.
    static func makePanel(player: AVPlayer, videoAspect: Float, room: AuditoriumGeometry) -> ModelEntity? {
        let area = projectionArea(videoAspect: videoAspect, room: room)
        let mesh = MeshBuilder.curvedPanel(
            x0: -area.halfWidth, x1: area.halfWidth, y0: area.bottom, y1: area.top,
            radius: AuditoriumArchitecture.screenCurveRadius, offset: standoff, columns: 48
        )
        guard let resource = try? MeshResource.generate(from: [mesh.descriptor(name: panelName)]) else { return nil }
        let entity = ModelEntity(mesh: resource, materials: [VideoMaterial(avPlayer: player)])
        entity.name = panelName
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        // The soundtrack plays as its own stereo (or surround) mix at full level, the way a
        // cinema's screen speakers carry it, rather than as a single point source at the panel's
        // origin that would fade with distance and fold the mix to mono. No added reverb.
        entity.components.set(ChannelAudioComponent())
        return entity
    }

    static let cardName = "CinemaScreenCard"

    /// A still picture on the screen (the cinema's "trailer unavailable" card), in the same place
    /// and perspective a video of its shape would have.
    static func makeCardPanel(image: CGImage, room: AuditoriumGeometry) -> ModelEntity? {
        let aspect = Float(image.width) / Float(max(image.height, 1))
        let area = projectionArea(videoAspect: aspect, room: room)
        let mesh = MeshBuilder.curvedPanel(
            x0: -area.halfWidth, x1: area.halfWidth, y0: area.bottom, y1: area.top,
            radius: AuditoriumArchitecture.screenCurveRadius, offset: standoff, columns: 48
        )
        guard let resource = try? MeshResource.generate(from: [mesh.descriptor(name: cardName)]),
              let texture = try? TextureResource(image: image, options: .init(semantic: .color)) else { return nil }
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        let entity = ModelEntity(mesh: resource, materials: [material])
        entity.name = cardName
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        return entity
    }

    /// The bare screen while a video plays: the parts outside the picture are unlit, like the
    /// masked edges of a real screen.
    static var unlitScreenMaterial: UnlitMaterial {
        UnlitMaterial(color: UIColor(white: 0.022, alpha: 1))
    }
}
