import RealityKit
import simd
import UIKit

/// The virtual cinema's lighting, driven every frame by the show.
///
/// - Before the show: house lights up, so the seats, aisles and walls are easy to see.
/// - When the show starts: over 2 s the house lights, wall washes and lamps dim, but not to black:
///   the seats, walls and ceiling stay softly visible around the screen. The step and stage lights
///   stay on, as aisle lighting does in a real cinema.
/// - During the show: the light thrown by the screen takes on the video's colour and brightness,
///   heavily smoothed so cuts never flash. Bright scenes light the seats; dark scenes let the room
///   fall dark. With Reduce Motion on, the spill stays a steady neutral.
/// - After the show: everything eases back up over 2.5 s.
@MainActor
final class CinemaLighting {
    /// Light levels as multiples of the auditorium's base rig, before the show and during it.
    struct Level: Equatable, Sendable {
        let before: Float
        let during: Float

        func at(_ dim: Float) -> Float { before + (during - before) * dim }
    }

    static let house = Level(before: 1.7, during: 0.2)
    static let wallWash = Level(before: 1.3, during: 0.3)
    static let backFill = Level(before: 1.2, during: 0.32)
    static let lamps = Level(before: 1.0, during: 0.34)
    static let aisle = Level(before: 1.0, during: 0.75)
    static let environment = Level(before: 1.95, during: 1.15)

    static let dimDuration: Float = 2.0
    static let restoreDuration: Float = 2.5
    /// How quickly the screen's spill follows the picture, in seconds; long enough that cuts
    /// never flash.
    static let spillSmoothing: Float = 0.6

    private struct Light {
        let entity: SpotLight
        let intensity: Float
    }

    private var house: [Light] = []
    private var wallWash: [Light] = []
    private var backFill: [Light] = []
    private var screenSpill: [Light] = []
    private var lamps: [(entity: ModelEntity, materials: [any RealityKit.Material])] = []
    private var aisle: [(entity: ModelEntity, materials: [any RealityKit.Material])] = []
    private var imageLight: Entity?

    /// 0 with the house lights up, 1 with them down; eased.
    private(set) var dim: Float = 0
    private(set) var spill = SIMD3<Float>(repeating: 1)
    private(set) var spillLevel: Float = CinemaLighting.spillLevel(showing: false, screenLevel: 0, reactive: false)
    private var appliedLampDim: Float = -1
    private var appliedExponent: Float = -1

    /// - Parameter dimmed: Start with the house lights already down (the 3D view was rebuilt
    ///   mid-show, after a rotation), so they don't flash up and fade again.
    init(root: Entity, dimmed: Bool = false) {
        dim = dimmed ? 1 : 0
        func lights(named name: String) -> [Light] {
            root.findAll(named: name).compactMap { entity in
                (entity as? SpotLight).map { Light(entity: $0, intensity: $0.light.intensity) }
            }
        }
        house = lights(named: "House")
        wallWash = lights(named: "WallWash")
        backFill = lights(named: "BackFill")
        screenSpill = lights(named: "ScreenKey") + lights(named: "ScreenFill") + lights(named: "ScreenBounce")

        func models(_ materials: [ArchitectureMaterial]) -> [(ModelEntity, [any RealityKit.Material])] {
            materials.flatMap { root.findAll(named: $0.rawValue) }.compactMap { entity in
                (entity as? ModelEntity).flatMap { model in model.model.map { (model, $0.materials) } }
            }
        }
        lamps = models([.downlightLamp, .cove, .sconceLamp, .glowWarm, .glowAmber])
        aisle = models([.stepLight, .stageLight])
        imageLight = root.findEntity(named: "ImageBasedLight")
        apply()
    }

    /// Advances the lighting by `deltaTime` seconds.
    func step(_ deltaTime: Float, showing: Bool, screenColor: SIMD3<Float>, screenLevel: Float, reactive: Bool) {
        let dt = min(max(deltaTime, 0), 0.1)
        let target: Float = showing ? 1 : 0
        let rate = 1 / (showing ? Self.dimDuration : Self.restoreDuration)
        dim = target > dim ? min(target, dim + rate * dt) : max(target, dim - rate * dt)

        let follow = 1 - exp(-dt / Self.spillSmoothing)
        let color = showing && reactive ? Self.spillColor(for: screenColor) : SIMD3<Float>(repeating: 1)
        spill += (color - spill) * follow
        spillLevel += (Self.spillLevel(showing: showing, screenLevel: screenLevel, reactive: reactive) - spillLevel) * follow
        apply()
    }

    // MARK: Pure rules (tested)

    /// The colour the screen throws into the room: the picture's hue, softened toward white so it
    /// tints rather than floods, and never darker than the picture's brightest channel allows.
    nonisolated static func spillColor(for screen: SIMD3<Float>) -> SIMD3<Float> {
        let peak = max(screen.max(), 0.001)
        let normalized = screen / peak
        return SIMD3<Float>(repeating: 1) + (normalized - SIMD3<Float>(repeating: 1)) * 0.55
    }

    /// How strongly the screen lights the room, as a multiple of its base: steady before the show,
    /// following the picture's brightness during it (never fully dark, never glaring).
    nonisolated static func spillLevel(showing: Bool, screenLevel: Float, reactive: Bool) -> Float {
        guard showing else { return 0.55 }
        guard reactive else { return 1.0 }
        return 0.5 + 1.2 * min(max(screenLevel, 0), 1)
    }

    /// Smoothstep, so the fade starts and ends gently.
    nonisolated static func eased(_ value: Float) -> Float {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: Applying

    private func apply() {
        let d = Self.eased(dim)
        for light in house { light.entity.light.intensity = light.intensity * Self.house.at(d) }
        for light in wallWash { light.entity.light.intensity = light.intensity * Self.wallWash.at(d) }
        for light in backFill { light.entity.light.intensity = light.intensity * Self.backFill.at(d) }
        let tint = UIColor(red: CGFloat(spill.x), green: CGFloat(spill.y), blue: CGFloat(spill.z), alpha: 1)
        for light in screenSpill {
            light.entity.light.intensity = light.intensity * spillLevel
            light.entity.light.color = tint
        }

        // Material and environment changes cost more than light intensities: only on visible steps.
        if abs(d - appliedLampDim) > 0.02 || (d == 0 || d == 1) && d != appliedLampDim {
            appliedLampDim = d
            for (entity, materials) in lamps { entity.model?.materials = materials.map { Self.scaled($0, by: Self.lamps.at(d)) } }
            for (entity, materials) in aisle { entity.model?.materials = materials.map { Self.scaled($0, by: Self.aisle.at(d)) } }
        }
        let exponent = Self.environment.at(d)
        if abs(exponent - appliedExponent) > 0.01, let imageLight,
           var component = imageLight.components[ImageBasedLightComponent.self] {
            appliedExponent = exponent
            component.intensityExponent = exponent
            imageLight.components.set(component)
        }
    }

    /// An unlit lamp material, brighter or dimmer; other materials are left as they are.
    private static func scaled(_ material: any RealityKit.Material, by factor: Float) -> any RealityKit.Material {
        guard var unlit = material as? UnlitMaterial else { return material }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        unlit.color.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let f = CGFloat(factor)
        unlit.color.tint = UIColor(red: red * f, green: green * f, blue: blue * f, alpha: alpha)
        return unlit
    }
}

private extension Entity {
    /// Every descendant with this name, depth first.
    func findAll(named name: String) -> [Entity] {
        var found: [Entity] = []
        var stack: [Entity] = [self]
        while let entity = stack.popLast() {
            if entity.name == name { found.append(entity) }
            stack += entity.children
        }
        return found
    }
}
