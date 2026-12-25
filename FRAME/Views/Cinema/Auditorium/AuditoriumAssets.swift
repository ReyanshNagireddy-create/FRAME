import ImageIO
import RealityKit
import UIKit

/// Textures, materials and prebuilt geometry for SeatView, loaded once and shared by every
/// viewport (the compare view shows up to three at a time).
@MainActor
final class AuditoriumAssets {
    private static var loading: Task<AuditoriumAssets, Never>?

    /// The shared assets, loading them on first use.
    static func shared() async -> AuditoriumAssets {
        if let loading { return await loading.value }
        let task = Task { await AuditoriumAssets.load() }
        loading = task
        return await task.value
    }

    let environment: EnvironmentResource?
    private let textures: [String: TextureResource]
    private var architectureCache: [String: Entity] = [:]
    private var seatModels: [SeatDetail: MeshResource.Model] = [:]
    private var armModels: [SeatDetail: MeshResource.Model] = [:]

    private init(textures: [String: TextureResource], environment: EnvironmentResource?) {
        self.textures = textures
        self.environment = environment
    }

    private static func load() async -> AuditoriumAssets {
        let specs: [(String, TextureResource.Semantic)] = [
            ("screen", .color), ("fabric_normal", .normal), ("fabric_color", .color), ("leather_normal", .normal),
            ("acoustic_normal", .normal), ("carpet_color", .color), ("carpet_normal", .normal), ("wood_color", .color),
            ("exit", .color), ("wheelchair", .color), ("glow", .color), ("contact_shadow", .color), ("corner_fade", .color),
        ]
        var textures: [String: TextureResource] = [:]
        for (name, semantic) in specs {
            guard let image = Self.image(named: name) else { continue }
            textures[name] = try? await TextureResource(image: image, withName: name, options: .init(semantic: semantic))
        }
        var environment: EnvironmentResource?
        if let image = Self.image(named: "environment") {
            environment = try? await EnvironmentResource(equirectangular: image, withName: "auditorium")
        }
        return AuditoriumAssets(textures: textures, environment: environment)
    }

    private static func image(named name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: "seatview_\(name)", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    var loadedTextureCount: Int { textures.count }

    // MARK: Geometry

    /// The auditorium shell for a seat map, built once and cloned for each viewport.
    func architecture(map: SeatMap, room: AuditoriumGeometry) async -> Entity {
        let key = "\(map.columnCount)x\(map.rows.count)-\(map.seats.count)-\(String(describing: room))"
        if let cached = architectureCache[key] { return cached.clone(recursive: true) }
        let geometry = await Task.detached(priority: .userInitiated) {
            AuditoriumArchitecture(map: map, room: room)
        }.value
        let root = Entity()
        root.name = "Architecture"
        for material in ArchitectureMaterial.allCases {
            guard let mesh = geometry.meshes[material], !mesh.isEmpty,
                  let resource = try? MeshResource.generate(from: [mesh.descriptor(name: material.rawValue)]) else { continue }
            let entity = ModelEntity(mesh: resource, materials: [self.material(for: material)])
            entity.name = material.rawValue
            if material.isOverlay || material == .screen {
                entity.components.set(DynamicLightShadowComponent(castsShadow: false))
            }
            root.addChild(entity)
        }
        architectureCache[key] = root
        return root.clone(recursive: true)
    }

    /// The seat model at a level of detail, shared by every instance.
    func seatModel(_ detail: SeatDetail, pitch: Float) async -> MeshResource.Model? {
        if let model = seatModels[detail] { return model }
        let parts = await Task.detached(priority: .userInitiated) { SeatModels.seat(detail, pitch: pitch) }.value
        let model = try? MeshResource.Model(id: "seat-\(detail.rawValue)", descriptors: Self.descriptors(parts, name: "seat"))
        seatModels[detail] = model
        return model
    }

    /// The armrest unit at a level of detail.
    func armModel(_ detail: SeatDetail) async -> MeshResource.Model? {
        if let model = armModels[detail] { return model }
        let parts = await Task.detached(priority: .userInitiated) { SeatModels.arm(detail) }.value
        let model = try? MeshResource.Model(id: "arm-\(detail.rawValue)", descriptors: Self.descriptors(parts, name: "arm"))
        armModels[detail] = model
        return model
    }

    private static func descriptors(_ parts: [MeshBuilder], name: String) -> [MeshDescriptor] {
        parts.enumerated().compactMap { slot, part in
            part.isEmpty ? nil : part.descriptor(name: "\(name)-\(slot)", material: UInt32(slot))
        }
    }

    // MARK: Materials

    enum SeatVariant: String, CaseIterable, Sendable {
        /// Burgundy velvet.
        case standard
        /// Charcoal leather.
        case premium
        /// One of the viewer's other chosen seats, softly lit.
        case chosen
    }

    /// Materials for the seat model's slots (upholstery, shell, plastic).
    func seatMaterials(_ variant: SeatVariant) -> [any RealityKit.Material] {
        switch variant {
        case .standard:
            [velvet(emissive: nil), shell(color: UIColor(red: 0.2, green: 0.03, blue: 0.05, alpha: 1)), plastic]
        case .premium:
            [
                pbr(UIColor(red: 0.06, green: 0.05, blue: 0.05, alpha: 1), roughness: 0.42, normal: "leather_normal", tile: 0.09, clearcoat: 0.6, clearcoatRoughness: 0.22),
                shell(color: UIColor(red: 0.045, green: 0.04, blue: 0.042, alpha: 1)),
                plastic,
            ]
        case .chosen:
            [velvet(emissive: UIColor(red: 0.95, green: 0.42, blue: 0.5, alpha: 1)), shell(color: UIColor(red: 0.3, green: 0.06, blue: 0.09, alpha: 1)), plastic]
        }
    }

    /// Materials for the armrest unit's slots (pad, plastic, metal, cupholder).
    var armMaterials: [any RealityKit.Material] {
        [
            pbr(UIColor(white: 0.035, alpha: 1), roughness: 0.45, normal: "leather_normal", tile: 0.09, clearcoat: 0.35, clearcoatRoughness: 0.3),
            plastic,
            pbr(UIColor(white: 0.62, alpha: 1), roughness: 0.3, metallic: 1),
            pbr(UIColor(white: 0.01, alpha: 1), roughness: 0.9),
        ]
    }

    private func velvet(emissive: UIColor?) -> PhysicallyBasedMaterial {
        var material = pbr(
            UIColor(red: 0.42, green: 0.045, blue: 0.075, alpha: 1), roughness: 0.8,
            texture: "fabric_color", normal: "fabric_normal", tile: 0.1
        )
        material.sheen = .init(tint: UIColor(red: 1.0, green: 0.5, blue: 0.55, alpha: 1))
        if let emissive {
            material.emissiveColor = .init(color: emissive)
            material.emissiveIntensity = 0.55
        }
        return material
    }

    private func shell(color: UIColor) -> PhysicallyBasedMaterial {
        pbr(color, roughness: 0.5, normal: "leather_normal", tile: 0.12, clearcoat: 0.3, clearcoatRoughness: 0.35)
    }

    private var plastic: PhysicallyBasedMaterial {
        pbr(UIColor(red: 0.04, green: 0.037, blue: 0.04, alpha: 1), roughness: 0.6)
    }

    func material(for surface: ArchitectureMaterial) -> any RealityKit.Material {
        switch surface {
        case .carpet:
            return pbr(.white, roughness: 0.95, texture: "carpet_color", normal: "carpet_normal", tile: 1.2)
        case .nosing:
            return pbr(UIColor(white: 0.03, alpha: 1), roughness: 0.7)
        case .stepLight:
            return unlit(UIColor(red: 1.0, green: 0.66, blue: 0.32, alpha: 1))
        case .stage:
            return pbr(UIColor(white: 0.018, alpha: 1), roughness: 0.92, normal: "carpet_normal", tile: 0.6)
        case .stageLight:
            return unlit(UIColor(red: 0.9, green: 0.62, blue: 0.38, alpha: 1))
        case .masking:
            var material = pbr(UIColor(white: 0.006, alpha: 1), roughness: 1, normal: "acoustic_normal", tile: 0.2)
            material.sheen = .init(tint: UIColor(white: 0.08, alpha: 1))
            return material
        case .screen:
            return unlit(UIColor(white: 0.93, alpha: 1), texture: "screen")
        case .wallBase:
            return pbr(UIColor(red: 0.07, green: 0.055, blue: 0.058, alpha: 1), roughness: 0.85, normal: "acoustic_normal", tile: 0.5)
        case .wallFabric:
            var material = pbr(UIColor(red: 0.15, green: 0.11, blue: 0.115, alpha: 1), roughness: 0.95, normal: "acoustic_normal", tile: 0.25)
            material.sheen = .init(tint: UIColor(red: 0.3, green: 0.22, blue: 0.22, alpha: 1))
            return material
        case .wood:
            return pbr(.white, roughness: 0.42, texture: "wood_color", tile: 1.2, clearcoat: 0.5, clearcoatRoughness: 0.2)
        case .metal:
            return pbr(UIColor(red: 0.55, green: 0.43, blue: 0.32, alpha: 1), roughness: 0.32, metallic: 1)
        case .darkMetal:
            return pbr(UIColor(white: 0.08, alpha: 1), roughness: 0.4, metallic: 1)
        case .ceiling:
            return pbr(UIColor(red: 0.03, green: 0.028, blue: 0.034, alpha: 1), roughness: 0.95, normal: "acoustic_normal", tile: 0.5)
        case .cloud:
            return pbr(UIColor(red: 0.09, green: 0.08, blue: 0.09, alpha: 1), roughness: 0.95, normal: "acoustic_normal", tile: 0.3)
        case .downlightLamp:
            return unlit(UIColor(red: 0.55, green: 0.5, blue: 0.44, alpha: 1))
        case .cove:
            return unlit(UIColor(red: 0.55, green: 0.38, blue: 0.24, alpha: 1))
        case .exitSign:
            return unlit(.white, texture: "exit")
        case .door:
            return pbr(.white, roughness: 0.5, texture: "wood_color", tile: 2.4, clearcoat: 0.3)
        case .speaker:
            return pbr(UIColor(white: 0.02, alpha: 1), roughness: 0.95, normal: "acoustic_normal", tile: 0.15)
        case .sconceLamp:
            return unlit(UIColor(red: 1.0, green: 0.78, blue: 0.5, alpha: 1))
        case .port:
            return unlit(UIColor(red: 0.5, green: 0.56, blue: 0.68, alpha: 1))
        case .wheelchair:
            return pbr(.white, roughness: 0.8, texture: "wheelchair")
        case .contactShadow:
            return overlay(.black, texture: "contact_shadow", opacity: 0.7)
        case .cornerShadow:
            return overlay(.black, texture: "corner_fade", opacity: 0.6)
        case .glowWarm:
            return overlay(UIColor(red: 1.0, green: 0.7, blue: 0.46, alpha: 1), texture: "glow", opacity: 0.42)
        case .glowAmber:
            return overlay(UIColor(red: 1.0, green: 0.58, blue: 0.26, alpha: 1), texture: "glow", opacity: 0.42)
        case .glowCool:
            return overlay(UIColor(red: 0.6, green: 0.68, blue: 0.85, alpha: 1), texture: "glow", opacity: 0.35)
        case .glowGreen:
            return overlay(UIColor(red: 0.3, green: 1.0, blue: 0.5, alpha: 1), texture: "glow", opacity: 0.35)
        }
    }

    // MARK: Material builders

    private func pbr(
        _ color: UIColor, roughness: Float, metallic: Float = 0, texture: String? = nil, normal: String? = nil,
        tile: Float = 1, clearcoat: Float = 0, clearcoatRoughness: Float = 0.3
    ) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let texture, let resource = textures[texture] {
            material.baseColor = .init(tint: color, texture: .init(resource))
        } else {
            material.baseColor = .init(tint: color)
        }
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        if let normal, let resource = textures[normal] {
            material.normal = .init(texture: .init(resource))
        }
        if clearcoat > 0 {
            material.clearcoat = .init(floatLiteral: clearcoat)
            material.clearcoatRoughness = .init(floatLiteral: clearcoatRoughness)
        }
        // Geometry is mapped in metres; `tile` is the texture's real-world size.
        material.textureCoordinateTransform = .init(offset: .zero, scale: SIMD2(repeating: 1 / tile), rotation: 0)
        return material
    }

    private func unlit(_ color: UIColor, texture: String? = nil) -> UnlitMaterial {
        var material = UnlitMaterial(color: color)
        if let texture, let resource = textures[texture] {
            material.color = .init(tint: color, texture: .init(resource))
        }
        return material
    }

    /// A translucent, unlit overlay: the texture's falloff drives both colour and opacity.
    private func overlay(_ color: UIColor, texture: String, opacity: Float) -> UnlitMaterial {
        var material = UnlitMaterial(color: color)
        if let resource = textures[texture] {
            material.color = .init(tint: color, texture: .init(resource))
            material.blending = .transparent(opacity: .init(scale: opacity, texture: .init(resource)))
        } else {
            material.blending = .transparent(opacity: .init(floatLiteral: opacity * 0.3))
        }
        return material
    }
}
