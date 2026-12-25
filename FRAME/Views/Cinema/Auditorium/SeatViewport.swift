import AVFoundation
import RealityKit
import simd
import SwiftUI

/// A live first-person view from one seat of the representative auditorium.
struct SeatViewport: View {
    let map: SeatMap
    let room: AuditoriumGeometry
    let seat: Seat
    let highlighted: Set<Seat.ID>
    var allowsLookAround = true
    /// Horizontal field of view, in degrees. Every seat uses the same value, so how much of the
    /// view the screen fills can be compared from seat to seat.
    var fieldOfView: Float = 70
    /// The virtual cinema's playback, projected onto the screen when a video is loaded.
    var cinema: CinemaPlaybackService?
    /// Changing this turns the viewer back to face the screen.
    var resetCount = 0
    /// The built-in "Face the screen" button; the cinema has its own Reset Camera control.
    var showsRecenterButton = true
    /// The virtual cinema's show, without a projected video: the house lights go down while it's
    /// true. Nil outside the cinema.
    var show: Bool?
    /// Keeps the camera facing the screen (no looking around), so a player over it stays aligned.
    var facesScreen = false
    /// A still picture shown on the screen when no video is projected (the cinema's messages).
    var screenCard: CGImage?
    /// Where the screen's 16:9 picture area appears, in this view's coordinates, as the camera moves.
    var onScreenRectChange: ((CGRect?) -> Void)?

    @State private var scene = SceneHandles()
    /// Where the viewer wants to look; the camera eases toward it every frame.
    @State private var yaw: Float = 0
    @State private var pitch: Float = 0
    @State private var dragStart: SIMD2<Float>?

    var body: some View {
        // Read here so the view updates when a video loads or is released.
        let projection = cinema.flatMap { cinema in
            cinema.videoAspect.map { SceneHandles.Projection(cinema: cinema, aspect: Float($0), loadID: cinema.loadID) }
        }
        RealityView { content in
            content.camera = .virtual
            let prepared = await scene.prepare(
                map: map, room: room, seat: seat, highlighted: otherChosenSeats,
                fieldOfView: fieldOfView, quality: allowsLookAround ? .full : .thumbnail
            )
            content.add(prepared.root)
            content.add(prepared.camera)
            // Set the screen up before the first frame, so its default picture never flashes in the
            // cinema: a projected video, or a darkened screen with the cinema's card.
            scene.syncProjection(projection)
            scene.syncShow(show)
            scene.syncCard(projection == nil ? screenCard : nil)
            scene.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak scene] event in
                scene?.step(Float(event.deltaTime))
            }
        } update: { _ in
            scene.update(seat: seat, yaw: yaw, pitch: pitch, highlighted: otherChosenSeats, tracking: dragStart != nil)
            scene.syncProjection(projection)
            scene.syncShow(show)
            scene.syncCard(projection == nil ? screenCard : nil)
            scene.setFieldOfView(fieldOfView)
            scene.onScreenRect = onScreenRectChange
        } placeholder: {
            SeatViewLoading(compact: !allowsLookAround)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { scene.viewportSize = $0 }
        .gesture(lookAround, isEnabled: allowsLookAround && !facesScreen)
        .onChange(of: facesScreen) { _, faces in
            if faces {
                yaw = 0
                pitch = 0
            }
        }
        .onChange(of: seat.id) {
            yaw = 0
            pitch = 0
        }
        .onChange(of: resetCount) {
            yaw = 0
            pitch = 0
        }
        .overlay(alignment: .top) {
            if allowsLookAround, !facesScreen, showsRecenterButton, yaw != 0 || pitch != 0 {
                Button {
                    yaw = 0
                    pitch = 0
                } label: {
                    Label("Face the screen", systemImage: "scope")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .glassSurface(in: Capsule(), tintOpacity: 0.4)
                }
                .buttonStyle(.plain)
                .foregroundStyle(FrameColor.textPrimary)
                // Below the top bar and the simulated-view label.
                .padding(.top, 150)
                .transition(.opacity)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Simulated view from \(seat.displayName), facing the screen")
        .accessibilityHint(allowsLookAround && !facesScreen ? "Drag to look around" : "")
    }

    /// The viewer's other chosen seats are highlighted; the seat they sit in looks like any seat
    /// (its armrests and cupholders are in view).
    private var otherChosenSeats: Set<Seat.ID> { highlighted.subtracting([seat.id]) }

    private var lookAround: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let start = dragStart ?? SIMD2(yaw, pitch)
                if dragStart == nil { dragStart = start }
                // The view follows the finger, like turning your head.
                yaw = Self.clampYaw(start.x - Float(value.translation.width) * Self.yawPerPoint)
                pitch = Self.clampPitch(start.y + Float(value.translation.height) * Self.pitchPerPoint)
            }
            .onEnded { value in
                // Carry a flick a little further, then let the camera ease to a stop.
                let extraWidth = Float(value.predictedEndTranslation.width - value.translation.width)
                let extraHeight = Float(value.predictedEndTranslation.height - value.translation.height)
                yaw = Self.clampYaw(yaw - extraWidth * Self.yawPerPoint * 0.35)
                pitch = Self.clampPitch(pitch + extraHeight * Self.pitchPerPoint * 0.35)
                dragStart = nil
            }
    }

    private static let yawPerPoint: Float = 0.22
    private static let pitchPerPoint: Float = 0.18

    private static func clampYaw(_ value: Float) -> Float {
        min(max(value, -SeatCameraPose.yawLimit), SeatCameraPose.yawLimit)
    }

    private static func clampPitch(_ value: Float) -> Float {
        min(max(value, -SeatCameraPose.pitchLimit), SeatCameraPose.pitchLimit)
    }
}

/// Shown while the auditorium is built.
struct SeatViewLoading: View {
    var compact = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.055, blue: 0.065), Color(red: 0.02, green: 0.018, blue: 0.022)],
                startPoint: .top, endPoint: .bottom
            )
            VStack(spacing: compact ? 6 : 12) {
                ProgressView()
                    .tint(FrameColor.textSecondary)
                if !compact {
                    Text("Setting up the auditorium…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(FrameColor.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Loading the simulated view")
    }
}

/// Owns one viewport's RealityKit scene: builds it, follows the viewer's seat and gaze with
/// smoothing, and refreshes the seating when the seat or highlights change.
@MainActor
final class SceneHandles {
    struct Prepared {
        let root: Entity
        let camera: PerspectiveCamera
    }

    /// A video to project onto the screen.
    struct Projection {
        let cinema: CinemaPlaybackService
        let aspect: Float
        let loadID: Int

        var player: AVPlayer { cinema.player }
    }

    var subscription: EventSubscription?
    private var root: Entity?
    private var camera: PerspectiveCamera?
    private var projectionPanel: ModelEntity?
    /// The still picture on the screen, and the panel showing it.
    private var cardImage: CGImage?
    private var cardPanel: ModelEntity?
    private var projectionLoadID: Int?
    private var screen: ModelEntity?
    private var screenMaterials: [any RealityKit.Material] = []
    /// The cinema whose show drives the lights, while a video is projected.
    private weak var cinema: CinemaPlaybackService?
    private var lighting: CinemaLighting?
    /// The show without a projected video (a YouTube trailer over the screen): lights only.
    private var showing: Bool?
    private var screenDarkened = false
    private var fieldOfView: Float = 70
    var viewportSize: CGSize = .zero
    var onScreenRect: ((CGRect?) -> Void)?
    private var lastScreenRect: CGRect?
    private var hasReportedScreenRect = false
    private var seats: SeatField?
    private var map: SeatMap?
    private var room = AuditoriumGeometry.representative

    // What the viewer asked for.
    private var seatID: Seat.ID?
    private var highlighted: Set<Seat.ID> = []
    private var targetYaw: Float = 0
    private var targetPitch: Float = 0
    private var tracking = false

    // What the camera shows, eased toward the targets.
    private var yaw: Float = 0
    private var pitch: Float = 0
    private var eye = SIMD3<Float>.zero
    private var eyeFrom = SIMD3<Float>.zero
    private var eyeTo = SIMD3<Float>.zero
    private var eyeProgress: Float = 1
    private var needsPose = true

    /// Seconds a seat switch takes to glide to the new seat.
    static let seatTransitionDuration: Float = 0.9

    func prepare(map: SeatMap, room: AuditoriumGeometry, seat: Seat, highlighted: Set<Seat.ID>, fieldOfView: Float, quality: AuditoriumScene.Quality) async -> Prepared {
        self.map = map
        self.room = room
        seatID = seat.id
        self.highlighted = highlighted
        eye = room.eyePosition(for: seat, in: map)
        eyeTo = eye

        let built = await AuditoriumScene.build(map: map, room: room, viewer: seat.id, highlighted: highlighted, quality: quality)
        let camera = PerspectiveCamera()
        self.fieldOfView = fieldOfView
        camera.camera.fieldOfViewInDegrees = fieldOfView
        camera.camera.fieldOfViewOrientation = .horizontal
        camera.camera.near = 0.05
        camera.camera.far = 120
        self.camera = camera
        seats = built.seats
        root = built.root
        screen = built.root.findEntity(named: ArchitectureMaterial.screen.rawValue) as? ModelEntity
        screenMaterials = screen?.model?.materials ?? []
        needsPose = true
        applyPose()
        return Prepared(root: built.root, camera: camera)
    }

    /// Shows a video on the screen, or takes it away. Independent of the seat: the same player
    /// keeps playing while the camera moves.
    func syncProjection(_ projection: Projection?) {
        guard let root else { return }
        guard let projection else {
            guard projectionPanel != nil else { return }
            projectionPanel?.removeFromParent()
            projectionPanel = nil
            projectionLoadID = nil
            if !screenMaterials.isEmpty, showing == nil { screen?.model?.materials = screenMaterials }
            return
        }
        cinema = projection.cinema
        if lighting == nil { lighting = CinemaLighting(root: root, dimmed: projection.cinema.isShowing) }
        guard projection.loadID != projectionLoadID else { return }
        projectionPanel?.removeFromParent()
        projectionPanel = CinemaScreen.makePanel(player: projection.player, videoAspect: projection.aspect, room: room)
        projectionLoadID = projection.loadID
        if let projectionPanel {
            root.addChild(projectionPanel)
            screen?.model?.materials = [CinemaScreen.unlitScreenMaterial]
        }
    }

    /// Shows a still picture on the screen, or takes it away. Replaced only when the picture changes.
    func syncCard(_ image: CGImage?) {
        guard let root else { return }
        guard image !== cardImage else { return }
        cardImage = image
        cardPanel?.removeFromParent()
        cardPanel = nil
        guard let image, let panel = CinemaScreen.makeCardPanel(image: image, room: room) else { return }
        root.addChild(panel)
        cardPanel = panel
    }

    /// The cinema's lights for a trailer shown over the screen: dim while `showing`, up otherwise.
    /// The screen itself goes dark behind the player, like a masked screen.
    func syncShow(_ showing: Bool?) {
        guard let root else { return }
        self.showing = showing
        if showing != nil {
            if lighting == nil { lighting = CinemaLighting(root: root, dimmed: showing == true) }
            if !screenDarkened {
                screen?.model?.materials = [CinemaScreen.unlitScreenMaterial]
                screenDarkened = true
            }
        } else if screenDarkened, projectionPanel == nil {
            if !screenMaterials.isEmpty { screen?.model?.materials = screenMaterials }
            screenDarkened = false
        }
    }

    /// A wider or narrower lens (the cinema widens it in landscape so more of the room shows).
    func setFieldOfView(_ degrees: Float) {
        guard degrees != fieldOfView, let camera else { return }
        fieldOfView = degrees
        camera.camera.fieldOfViewInDegrees = degrees
        needsPose = true
    }

    func update(seat: Seat, yaw: Float, pitch: Float, highlighted: Set<Seat.ID>, tracking: Bool) {
        targetYaw = yaw
        targetPitch = pitch
        self.tracking = tracking
        guard let map else { return }
        let seatChanged = seat.id != seatID
        if seatChanged {
            seatID = seat.id
            eyeFrom = eye
            eyeTo = room.eyePosition(for: seat, in: map)
            eyeProgress = 0
        }
        if seatChanged || highlighted != self.highlighted {
            self.highlighted = highlighted
            let id = seat.id
            Task { [weak self] in await self?.seats?.update(viewer: id, highlighted: highlighted) }
        }
    }

    /// Advances the camera, and the cinema's lighting, one frame.
    func step(_ deltaTime: Float) {
        guard camera != nil else { return }
        let dt = min(max(deltaTime, 0), 0.1)
        if let lighting, let cinema {
            lighting.step(
                dt, showing: cinema.isShowing, screenColor: cinema.screenColor,
                screenLevel: cinema.screenLevel, reactive: !UIAccessibility.isReduceMotionEnabled
            )
        } else if let lighting, let showing {
            // YouTube's frames can't be read (and shouldn't be), so the screen's glow is a steady,
            // neutral projector white rather than following the picture.
            lighting.step(dt, showing: showing, screenColor: SIMD3(0.82, 0.86, 0.95), screenLevel: 0.6, reactive: false)
        }
        let response: Float = tracking ? 24 : 7
        let blend = 1 - exp(-dt * response)
        var moved = false
        if abs(targetYaw - yaw) > 0.005 || abs(targetPitch - pitch) > 0.005 {
            yaw += (targetYaw - yaw) * blend
            pitch += (targetPitch - pitch) * blend
            moved = true
        } else if yaw != targetYaw || pitch != targetPitch {
            yaw = targetYaw
            pitch = targetPitch
            moved = true
        }
        if eyeProgress < 1 {
            eyeProgress = min(1, eyeProgress + dt / Self.seatTransitionDuration)
            let t = eyeProgress * eyeProgress * (3 - 2 * eyeProgress)
            eye = eyeFrom + (eyeTo - eyeFrom) * t
            moved = true
        }
        if moved || needsPose { applyPose() }
        reportScreenRect()
    }

    /// Projects the screen's 16:9 area into the view and reports it when it moves.
    private func reportScreenRect() {
        guard let onScreenRect, let camera, viewportSize.width > 0, viewportSize.height > 0 else { return }
        let area = CinemaScreen.projectionArea(videoAspect: 16 / 9, room: room)
        let corners = CinemaScreenProjection.corners(of: area, curveRadius: AuditoriumArchitecture.screenCurveRadius, standoff: CinemaScreen.standoff)
        let transform = camera.transformMatrix(relativeTo: nil)
        let points = corners.compactMap {
            CinemaScreenProjection.project($0, camera: transform, horizontalFieldOfView: fieldOfView, viewport: viewportSize)
        }
        let rect = points.count == 4 ? CinemaScreenProjection.inscribedRect(in: points, aspect: 16 / 9) : nil
        let unchanged: Bool = switch (rect, lastScreenRect) {
        case let (new?, old?):
            abs(new.minX - old.minX) < 0.5 && abs(new.minY - old.minY) < 0.5 && abs(new.width - old.width) < 0.5
        case (nil, nil): true
        default: false
        }
        guard !unchanged || !hasReportedScreenRect else { return }
        lastScreenRect = rect
        hasReportedScreenRect = true
        onScreenRect(rect)
    }

    private func applyPose() {
        guard let camera else { return }
        needsPose = false
        let pose = SeatCameraPose(eye: eye, target: room.screenCenter).looking(yaw: yaw, pitch: pitch)
        camera.look(at: pose.lookTarget, from: pose.eye, relativeTo: nil)
    }
}
