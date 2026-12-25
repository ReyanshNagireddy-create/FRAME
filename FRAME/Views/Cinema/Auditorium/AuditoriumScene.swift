import RealityKit
import simd
import UIKit

/// Assembles the representative auditorium for one viewport: the shared architecture, the
/// instanced seating, the light rig and image-based lighting.
@MainActor
enum AuditoriumScene {
    /// Full detail for the main viewer; lighter for the small comparison views.
    enum Quality: Sendable {
        case full
        case thumbnail
    }

    struct Built {
        let root: Entity
        let seats: SeatField
    }

    static func build(map: SeatMap, room: AuditoriumGeometry, viewer: Seat.ID, highlighted: Set<Seat.ID>, quality: Quality) async -> Built {
        let assets = await AuditoriumAssets.shared()
        let root = Entity()
        root.name = "Auditorium"

        // Image-based light from a dark equirectangular view of the room with the screen ahead.
        let imageLight = Entity()
        imageLight.name = "ImageBasedLight"
        if let environment = assets.environment {
            imageLight.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 1.8))
        }
        root.addChild(imageLight)

        let architecture = await assets.architecture(map: map, room: room)
        root.addChild(architecture)

        let seats = SeatField(map: map, room: room, assets: assets, quality: quality, imageLight: imageLight)
        await seats.update(viewer: viewer, highlighted: highlighted)
        root.addChild(seats.root)

        addLights(to: root, layout: AuditoriumArchitecture.Layout(map: map, room: room), quality: quality)
        receiveImageLight(in: root, from: imageLight)
        return Built(root: root, seats: seats)
    }

    /// The light of the screen, dimmed house lights and wall washes. Kept to a handful of lights,
    /// with one shadow-casting key light from the screen.
    private static func addLights(to root: Entity, layout: AuditoriumArchitecture.Layout, quality: Quality) {
        let room = layout.room
        let depth = layout.depth
        let screenLight = UIColor(red: 0.92, green: 0.84, blue: 0.8, alpha: 1)
        let warm = UIColor(red: 1.0, green: 0.74, blue: 0.5, alpha: 1)

        // The screen: a key light that throws the seat backs' shadows toward the back, and two
        // fills for its width.
        let key = SpotLight()
        key.name = "ScreenKey"
        key.light.color = screenLight
        key.light.intensity = 110_000
        key.light.innerAngleInDegrees = 35
        key.light.outerAngleInDegrees = 82
        key.light.attenuationRadius = depth + 10
        if quality == .full {
            var shadow = SpotLightComponent.Shadow()
            shadow.depthBias = 2
            key.shadow = shadow
        }
        key.look(at: [0, 0.6, depth * 0.6], from: [0, room.screenCenter.y, 1.0], relativeTo: nil)
        root.addChild(key)

        for side: Float in [-1, 1] {
            let fill = SpotLight()
            fill.name = "ScreenFill"
            fill.light.color = screenLight
            fill.light.intensity = 32_000
            fill.light.innerAngleInDegrees = 30
            fill.light.outerAngleInDegrees = 75
            fill.light.attenuationRadius = depth + 6
            fill.look(at: [side * 4, 0.8, depth * 0.55], from: [side * 4.5, 4.2, 1.0], relativeTo: nil)
            root.addChild(fill)
        }

        // Light from the screen bouncing up onto the ceiling and its acoustic clouds.
        let bounce = SpotLight()
        bounce.name = "ScreenBounce"
        bounce.light.color = screenLight
        bounce.light.intensity = 200_000
        bounce.light.innerAngleInDegrees = 40
        bounce.light.outerAngleInDegrees = 85
        bounce.light.attenuationRadius = depth + 6
        bounce.look(at: [0, layout.ceiling, depth * 0.5], from: [0, room.screenBottom + room.screenHeight, 1.5], relativeTo: nil)
        root.addChild(bounce)

        // Dimmed house lights from the ceiling.
        let house = SpotLight()
        house.name = "House"
        house.light.color = warm
        house.light.intensity = 85_000
        house.light.innerAngleInDegrees = 45
        house.light.outerAngleInDegrees = 88
        house.light.attenuationRadius = layout.ceiling + 6
        house.look(at: [0, 0, depth * 0.55], from: [0, layout.ceiling - 0.4, depth * 0.55], relativeTo: nil)
        root.addChild(house)

        // Warm washes aimed across at each side wall, where the sconces are.
        for side: Float in [-1, 1] {
            let wash = SpotLight()
            wash.name = "WallWash"
            wash.light.color = warm
            wash.light.intensity = 220_000
            wash.light.innerAngleInDegrees = 40
            wash.light.outerAngleInDegrees = 85
            wash.light.attenuationRadius = layout.width + depth
            wash.look(at: [side * layout.halfWidth, layout.ceiling * 0.4, depth * 0.32], from: [-side * 3, layout.ceiling - 0.5, depth * 0.62], relativeTo: nil)
            root.addChild(wash)
        }

        // From the back of the room onto the seat backs, which is most of what a viewer sees.
        let back = SpotLight()
        back.name = "BackFill"
        back.light.color = warm
        back.light.intensity = 120_000
        back.light.innerAngleInDegrees = 35
        back.light.outerAngleInDegrees = 75
        back.light.attenuationRadius = depth + 6
        back.look(at: [0, 0.5, depth * 0.35], from: [0, layout.ceiling - 0.5, depth - 0.4], relativeTo: nil)
        root.addChild(back)
    }

    /// Points every model at the room's own environment light (RealityKit's default is a bright
    /// neutral sky, which flattens a dark room).
    static func receiveImageLight(in root: Entity, from imageLight: Entity) {
        guard imageLight.components.has(ImageBasedLightComponent.self) else { return }
        var stack: [Entity] = [root]
        while let entity = stack.popLast() {
            if entity.components.has(ModelComponent.self) {
                entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: imageLight))
            }
            stack += entity.children
        }
    }
}

/// The instanced seating of one viewport: one model per level of detail, placed hundreds of
/// times. Seats near the viewer get full detail; the rest are simpler.
@MainActor
final class SeatField {
    let root = Entity()
    private let map: SeatMap
    private let room: AuditoriumGeometry
    private let assets: AuditoriumAssets
    private let quality: AuditoriumScene.Quality
    private let imageLight: Entity
    private var entities: [String: ModelEntity] = [:]
    private var viewer: Seat.ID?
    private var highlighted: Set<Seat.ID> = []

    init(map: SeatMap, room: AuditoriumGeometry, assets: AuditoriumAssets, quality: AuditoriumScene.Quality, imageLight: Entity) {
        self.map = map
        self.room = room
        self.assets = assets
        self.quality = quality
        self.imageLight = imageLight
        root.name = "Seats"
    }

    /// How many seats of each level of detail are placed, for tests and tuning.
    private(set) var placedCounts: [SeatDetail: Int] = [:]

    func detail(for seat: Seat, viewer: Seat?) -> SeatDetail {
        guard quality == .full, let viewer else { return .low }
        if seat.id == viewer.id { return .high }
        let a = room.seatPosition(row: seat.rowIndex, column: seat.column, columnCount: map.columnCount)
        let b = room.seatPosition(row: viewer.rowIndex, column: viewer.column, columnCount: map.columnCount)
        return simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z)) < SeatDetail.highDetailRadius ? .high : .low
    }

    func update(viewer: Seat.ID, highlighted: Set<Seat.ID>) async {
        guard viewer != self.viewer || highlighted != self.highlighted else { return }
        self.viewer = viewer
        self.highlighted = highlighted
        let viewerSeat = map.seat(viewer)
        let pitch = room.columnPitch

        var seatModels: [MeshResource.Model] = []
        var armModels: [MeshResource.Model] = []
        for detail in SeatDetail.allCases {
            if let model = await assets.seatModel(detail, pitch: pitch) { seatModels.append(model) }
            if let model = await assets.armModel(detail) { armModels.append(model) }
        }
        // The awaits above may have let a newer update through; keep only the latest.
        guard self.viewer == viewer, self.highlighted == highlighted else { return }

        let seated = map.seats.filter { $0.kind != .wheelchair }
        var columnsByRow: [Int: Set<Int>] = [:]
        for seat in seated { columnsByRow[seat.rowIndex, default: []].insert(seat.column) }

        var seatInstances: [AuditoriumAssets.SeatVariant: [MeshResource.Instance]] = [:]
        var armInstances: [MeshResource.Instance] = []
        var counts: [SeatDetail: Int] = [:]
        for seat in seated {
            let position = room.seatPosition(row: seat.rowIndex, column: seat.column, columnCount: map.columnCount)
            let detail = detail(for: seat, viewer: viewerSeat)
            counts[detail, default: 0] += 1
            let variant: AuditoriumAssets.SeatVariant = highlighted.contains(seat.id) ? .chosen : (seat.kind == .premium ? .premium : .standard)
            seatInstances[variant, default: []].append(
                MeshResource.Instance(id: seat.id, model: "seat-\(detail.rawValue)", at: MeshBuilder.translation(position))
            )
            // Each seat owns the armrest on its left; a row's last seat also gets one on its right.
            armInstances.append(MeshResource.Instance(id: "\(seat.id)-left", model: "arm-\(detail.rawValue)", at: MeshBuilder.translation(position - [pitch / 2, 0, 0])))
            if !(columnsByRow[seat.rowIndex]?.contains(seat.column + 1) ?? false) {
                armInstances.append(MeshResource.Instance(id: "\(seat.id)-right", model: "arm-\(detail.rawValue)", at: MeshBuilder.translation(position + [pitch / 2, 0, 0])))
            }
        }
        placedCounts = counts

        for variant in AuditoriumAssets.SeatVariant.allCases {
            place("seats-\(variant.rawValue)", models: seatModels, instances: seatInstances[variant] ?? [], materials: assets.seatMaterials(variant))
        }
        place("arms", models: armModels, instances: armInstances, materials: assets.armMaterials)
    }

    private func place(_ name: String, models: [MeshResource.Model], instances: [MeshResource.Instance], materials: [any RealityKit.Material]) {
        let used = Set(instances.map(\.model))
        var contents = MeshResource.Contents()
        contents.models = MeshModelCollection(models.filter { used.contains($0.id) })
        contents.instances = MeshInstanceCollection(instances)
        guard !instances.isEmpty, let mesh = try? MeshResource.generate(from: contents) else {
            entities[name]?.isEnabled = false
            return
        }
        if let entity = entities[name] {
            entity.model?.mesh = mesh
            entity.isEnabled = true
        } else {
            let entity = ModelEntity(mesh: mesh, materials: materials)
            entity.name = name
            if imageLight.components.has(ImageBasedLightComponent.self) {
                entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: imageLight))
            }
            root.addChild(entity)
            entities[name] = entity
        }
    }
}
