import Metal
import RealityKit
import UIKit

/// Tissue types used by the anatomy manifest (`tissue` field) plus pathology overlays.
enum Tissue: String {
    case skin, muscle, tendon, diaphragm
    case bone, cartilage, tooth
    case heartMuscle, atrium, valve
    case lung, airway, liver, kidney, spleen, pancreas, stomach, intestine, gland, organ, bladder, gallbladder
    case artery, coronary, pulmonaryArtery, vein, pulmonaryVein
    case nerve, brain, csf, eye
    case uterus, ovary
    case clot, plaque, bulla, stone, cyst, tumor, hematoma, fibroid, varix, ascites, abscess, polyp, nodule, lymphNode, scan

    var title: String {
        switch self {
        case .heartMuscle: return "Myocardium"
        case .pulmonaryArtery: return "Pulmonary artery"
        case .pulmonaryVein: return "Pulmonary vein"
        case .csf: return "Cerebrospinal fluid"
        case .varix: return "Varices"
        case .lymphNode: return "Lymph node"
        case .ascites: return "Ascitic fluid"
        default: return rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    enum Flow { case none, arterial, venous }

    var flow: Flow {
        switch self {
        case .artery, .coronary, .pulmonaryArtery: return .arterial
        case .vein, .pulmonaryVein: return .venous
        default: return .none
        }
    }

    fileprivate var color: UIColor {
        switch self {
        case .skin: return rgb(226, 182, 152)
        case .muscle: return rgb(148, 42, 38)
        case .tendon: return rgb(222, 212, 190)
        case .diaphragm: return rgb(150, 52, 46)
        case .bone: return rgb(228, 216, 190)
        case .cartilage: return rgb(206, 210, 200)
        case .tooth: return rgb(250, 248, 236)
        case .heartMuscle: return rgb(150, 38, 40)
        case .atrium: return rgb(160, 52, 58)
        case .valve: return rgb(236, 220, 180)
        case .lung: return rgb(214, 140, 140)
        case .airway: return rgb(224, 214, 190)
        case .liver: return rgb(128, 46, 36)
        case .kidney: return rgb(132, 50, 44)
        case .spleen: return rgb(112, 40, 58)
        case .pancreas: return rgb(222, 178, 128)
        case .stomach: return rgb(210, 140, 124)
        case .intestine: return rgb(220, 160, 138)
        case .gland: return rgb(214, 150, 102)
        case .organ: return rgb(206, 128, 112)
        case .bladder: return rgb(222, 200, 148)
        case .gallbladder: return rgb(58, 128, 62)
        case .artery: return rgb(206, 24, 32)
        case .coronary: return rgb(226, 34, 34)
        case .pulmonaryArtery: return rgb(92, 78, 200)
        case .vein: return rgb(44, 78, 196)
        case .pulmonaryVein: return rgb(216, 52, 76)
        case .nerve: return rgb(248, 210, 84)
        case .brain: return rgb(214, 172, 160)
        case .csf: return rgb(150, 200, 255)
        case .eye: return rgb(240, 240, 236)
        case .clot: return rgb(78, 8, 14)
        case .plaque: return rgb(246, 218, 110)
        case .bulla: return rgb(46, 36, 52)
        case .uterus: return rgb(206, 96, 112)
        case .ovary: return rgb(236, 196, 160)
        case .stone: return rgb(236, 220, 160)
        case .cyst: return rgb(150, 205, 255)
        case .tumor: return rgb(214, 204, 190)
        case .hematoma: return rgb(110, 8, 16)
        case .fibroid: return rgb(240, 214, 214)
        case .varix: return rgb(70, 50, 150)
        case .abscess: return rgb(214, 196, 96)
        case .polyp: return rgb(196, 110, 110)
        case .nodule: return rgb(200, 190, 175)
        case .lymphNode: return rgb(196, 160, 140)
        case .ascites: return rgb(150, 200, 225)
        case .scan: return rgb(120, 220, 210)
        }
    }

    fileprivate var emissive: UIColor {
        switch self {
        case .plaque: return rgb(150, 120, 20)
        case .clot: return rgb(120, 0, 20)
        case .csf: return rgb(30, 60, 110)
        case .tumor: return rgb(26, 18, 22)
        case .abscess: return rgb(60, 50, 10)
        case .lymphNode: return rgb(40, 20, 16)
        case .hematoma: return rgb(130, 0, 10)
        case .cyst: return rgb(30, 80, 160)
        case .varix: return rgb(40, 20, 110)
        case .ascites: return rgb(40, 90, 130)
        default: return .black
        }
    }

    fileprivate var opacity: Float {
        switch self {
        case .csf: return 0.7
        case .cyst: return 0.75
        case .ascites: return 0.3
        case .scan: return 0.35
        default: return 1
        }
    }

    fileprivate var roughness: Float {
        switch self {
        case .bone, .tooth: return 0.7
        case .skin: return 0.55
        case .tendon, .cartilage: return 0.45
        default: return 0.35
        }
    }

    /// Strength (0…0.9) of the fine surface texture and relief drawn by the shader.
    fileprivate var microTexture: Float {
        switch self {
        case .liver, .spleen, .kidney, .pancreas, .gland, .organ: return 0.5
        case .lung: return 0.6
        case .muscle, .diaphragm, .heartMuscle, .atrium: return 0.55
        case .bone, .tooth: return 0.6
        case .brain: return 0.5
        case .intestine, .stomach: return 0.45
        case .tumor, .nodule, .polyp, .lymphNode, .fibroid, .clot, .hematoma, .plaque, .stone: return 0.7
        case .artery, .coronary, .pulmonaryArtery, .vein, .pulmonaryVein, .varix, .nerve: return 0.3
        case .cartilage, .tendon, .valve: return 0.35
        default: return 0.3
        }
    }

    /// Packs the pattern id and its strength into one material constant (decoded in the shader).
    fileprivate var detailCode: Float { Float(pattern) + min(microTexture, 0.9) }

    /// Wet serous surfaces (pleura, peritoneum, pericardium, intima) carry a thin glossy film.
    fileprivate var clearcoat: Float {
        switch self {
        case .bone, .tooth, .skin, .tendon, .stone: return 0
        case .liver, .spleen, .kidney, .stomach, .intestine, .heartMuscle, .atrium, .lung, .gallbladder, .bladder,
             .uterus, .ovary, .cyst, .clot, .brain, .eye: return 0.8
        case .artery, .coronary, .pulmonaryArtery, .vein, .pulmonaryVein: return 0.65
        default: return 0.45
        }
    }

    /// Tissues that make up one organ for the cutaway (the heart is muscle, atria, valves and coronaries).
    var family: String {
        switch self {
        case .heartMuscle, .atrium, .valve, .coronary: return "heart"
        case .lung, .airway: return "lung"
        case .brain, .csf: return "brain"
        case .liver, .gallbladder: return "liver"
        default: return rawValue
        }
    }

    /// Procedural surface detail drawn by vsTissue (see the shader for each pattern).
    fileprivate var pattern: Int {
        switch self {
        case .liver: return 1
        case .spleen, .kidney, .gland, .organ, .bladder, .gallbladder, .uterus, .ovary: return 2
        case .pancreas: return 3
        case .muscle, .diaphragm: return 4
        case .heartMuscle, .atrium: return 5
        case .lung: return 6
        case .bone, .tooth: return 7
        case .brain: return 8
        case .stomach, .intestine: return 9
        case .artery, .coronary, .pulmonaryArtery, .vein, .pulmonaryVein, .varix: return 10
        case .tumor, .nodule, .polyp, .lymphNode, .fibroid: return 11
        case .cartilage, .tendon, .valve: return 12
        case .nerve: return 13
        case .clot, .hematoma: return 14
        case .plaque, .stone: return 15
        default: return 0
        }
    }

    /// Relative signal on a T2-weighted-like scan (fluid bright, air dark).
    fileprivate var mriSignal: Float {
        switch self {
        case .skin: return 0.55
        case .muscle, .diaphragm: return 0.28
        case .tendon: return 0.08
        case .bone, .tooth: return 0.12
        case .cartilage: return 0.45
        case .heartMuscle, .atrium: return 0.34
        case .valve: return 0.2
        case .lung, .airway: return 0.05
        case .liver: return 0.36
        case .stomach: return 0.6
        case .spleen: return 0.55
        case .pancreas: return 0.45
        case .intestine: return 0.66
        case .gland: return 0.5
        case .organ: return 0.5
        case .kidney: return 0.62
        case .brain: return 0.62
        case .csf, .bladder: return 0.96
        case .gallbladder: return 0.92
        case .eye: return 0.85
        case .artery, .coronary: return 0.9
        case .vein, .pulmonaryArtery, .pulmonaryVein: return 0.84
        case .nerve: return 0.58
        case .uterus: return 0.42
        case .ovary: return 0.6
        case .scan: return 0.7
        case .ascites: return 0.95
        case .clot, .plaque, .bulla, .stone, .cyst, .tumor, .hematoma, .fibroid, .varix, .abscess, .polyp, .nodule, .lymphNode: return 1
        }
    }
}

extension LesionKind {
    var color: UIColor {
        switch self {
        case .infarct: return rgb(120, 10, 70)
        case .infection: return rgb(255, 168, 36)
        case .fluid: return rgb(80, 150, 255)
        case .emphysema: return rgb(40, 34, 48)
        case .fibrosis: return rgb(214, 170, 60)
        case .ischemia: return rgb(150, 60, 255)
        case .hemorrhage: return rgb(150, 0, 20)
        case .tumor: return rgb(110, 40, 140)
        case .inflammation: return rgb(255, 70, 40)
        case .effusion: return rgb(90, 160, 255)
        }
    }
}

private func rgb(_ r: Int, _ g: Int, _ b: Int) -> UIColor {
    UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
}

enum ClipMode: Int, CaseIterable, Identifiable, Hashable {
    case off = 0, axial, coronal, sagittal
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .axial: return "Axial"
        case .coronal: return "Coronal"
        case .sagittal: return "Sagittal"
        }
    }
    /// Range of the plane position in body coordinates (metres).
    var range: ClosedRange<Float> {
        switch self {
        case .off: return 0...1
        case .axial: return 0.02...1.78
        case .coronal: return -0.16...0.16
        case .sagittal: return -0.32...0.32
        }
    }
}

struct ClipPlane: Hashable {
    var mode: ClipMode = .off
    /// 0…1 across `mode.range`.
    var fraction: Float = 0.5
    /// Remove the opposite side (open view from behind or from the patient's left).
    var reversed = false
    /// Plane position in metres when set directly (open view), overriding `fraction`.
    var at: Float?
    var position: Float { at ?? mode.range.lowerBound + (mode.range.upperBound - mode.range.lowerBound) * fraction }
    /// Packed into the material's specular scale (decoded in the shaders).
    var code: Float { mode == .off ? 0 : Float(mode.rawValue + (reversed ? 4 : 0)) / 8 }
}

/// Per-structure visual state.
struct Look: Hashable {
    var flowFactor: Float = 1
    var occluded = false
    var glow = false
    var highlighted = false
    /// Lit by a passing signal (seizure spread, nerve impulse, conduction).
    var signal = false
    var lesion: Lesion?
    /// Scleral icterus (eyes only).
    var jaundice: Float = 0
    /// Glass-like host so a tumour inside can be seen.
    var glass = false
    /// Wall dilated in place (metres); `inflateY` > 0 limits it to a bulge around that height.
    var inflate: Float = 0
    var inflateY: Float = 0
    var nodular = false
    /// Unrelated anatomy in focus mode: subdued colour, no flow animation.
    var dim = false
    /// A vessel or duct whose contents are shown flowing: half see-through so the flow inside shows.
    var carrier = false

    struct Lesion: Hashable {
        var center: SIMD3<Float>
        var radius: Float
        var kind: LesionKind
    }
}

/// Scene-wide state that every material depends on.
struct MaterialGlobals: Hashable {
    var mri = false
    /// Draw both sides of every surface (inside view).
    var twoSided = false
    var clip = ClipPlane()
    var wavesPerSecond: Float = 1.2
}

/// Whole-body appearance: habitus and systemic signs drawn on the skin.
struct BodyAppearance: Hashable {
    /// −0.3 (cachectic) … 1.2 (morbid obesity), from BMI.
    var adiposity: Float = 0
    var female = false
    /// 0…1 each.
    var ascites: Float = 0
    var edemaLeft: Float = 0
    var edemaRight: Float = 0
    var jaundice: Float = 0
    var cyanosis: Float = 0
    var pallor: Float = 0
}

/// Everything that determines a structure's material; identical keys share one material.
struct MaterialKey: Hashable {
    var tissue: Tissue
    var look: Look
    var globals: MaterialGlobals
    var appearance: BodyAppearance?
}

@MainActor
enum MaterialLibrary {
    private static let library: MTLLibrary? = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary()
    private static var prototypes: [String: CustomMaterial] = [:]
    private static var cache: [MaterialKey: RealityKit.Material] = [:]
    /// False if the Metal shaders could not be loaded (falls back to PBR).
    private(set) static var shadersAvailable = true
    static var cachedCount: Int { cache.count }

    /// Every shader combination the app uses (surface function, geometry modifier, unlit).
    private static let variants: [(String, String?, Bool)] = [
        ("vsTissue", nil, false), ("vsTissue", nil, true),
        ("vsTissue", "vsInflate", false), ("vsTissue", "vsInflate", true),
        ("vsLesion", "vsLesionShape", false), ("vsLesion", "vsLesionShape", true),
        ("vsSkin", "vsSkinShape", false), ("vsSkin", "vsSkinShape", true),
        ("vsFlow", nil, true)
    ]
    private static var programs: [String: CustomMaterial.Program] = [:]
    private static var preparing: Task<Void, Never>?

    private static func variantKey(_ function: String, _ geometry: String?, _ unlit: Bool) -> String {
        function + (geometry ?? "") + (unlit ? "-unlit" : "-lit")
    }

    /// Compiles every shader program off the main thread. Creating the first material of each kind
    /// synchronously used to block the UI for ~1.5 s when a condition opened; this runs at app launch.
    static func prepare() async {
        if let preparing { return await preparing.value }
        let task = Task { @MainActor in
            guard !LaunchOptions.xNoShaders, let library else { return }
            await withTaskGroup(of: (String, CustomMaterial.Program?).self) { group in
                for (function, geometry, unlit) in variants {
                    let key = variantKey(function, geometry, unlit)
                    let surface = CustomMaterial.SurfaceShader(named: function, in: library)
                    let modifier = geometry.map { CustomMaterial.GeometryModifier(named: $0, in: library) }
                    var descriptor = CustomMaterial.Program.Descriptor()
                    descriptor.lightingModel = unlit ? .unlit : .lit
                    group.addTask {
                        let program = try? await CustomMaterial.Program(surfaceShader: surface, geometryModifier: modifier,
                                                                         descriptor: descriptor)
                        return (key, program)
                    }
                }
                for await (key, program) in group {
                    if let program { programs[key] = program }
                }
            }
            PerfLog.mark("shader programs ready (\(programs.count))")
        }
        preparing = task
        await task.value
    }

    private static func prototype(_ function: String, unlit: Bool, geometry: String? = nil) -> CustomMaterial? {
        if LaunchOptions.xNoShaders { return nil }
        let key = variantKey(function, geometry, unlit)
        if let p = prototypes[key] { return p }
        if let program = programs[key] {
            let material = CustomMaterial(program: program)
            prototypes[key] = material
            return material
        }
        guard shadersAvailable, let library else { shadersAvailable = false; return nil }
        do {
            let shader = CustomMaterial.SurfaceShader(named: function, in: library)
            let material: CustomMaterial
            if let geometry {
                let modifier = CustomMaterial.GeometryModifier(named: geometry, in: library)
                material = try CustomMaterial(surfaceShader: shader, geometryModifier: modifier, lightingModel: unlit ? .unlit : .lit)
            } else {
                material = try CustomMaterial(surfaceShader: shader, lightingModel: unlit ? .unlit : .lit)
            }
            prototypes[key] = material
            return material
        } catch {
            print("VitaScope: custom shader \(function) unavailable – \(error)")
            shadersAvailable = false
            return nil
        }
    }

    /// Material for a flow sheath (see vsFlow).
    static func flowMaterial(color: UIColor, pulsesPerMetre: Float, speed: Float, length: Float, sharp: Bool) -> RealityKit.Material {
        guard var m = prototype("vsFlow", unlit: true) else {
            var u = UnlitMaterial(color: color)
            u.blending = .transparent(opacity: .init(floatLiteral: 0.35))
            u.writesDepth = false
            return u
        }
        m.baseColor = .init(tint: color)
        m.custom.value = SIMD4<Float>(pulsesPerMetre, speed, sharp ? 1 : 0, length)
        m.blending = .transparent(opacity: .init(scale: 1))
        m.writesDepth = false
        m.faceCulling = .back
        return m
    }

    /// Returns a shared material for this key (structures with identical state reuse one instance).
    static func material(for key: MaterialKey) -> RealityKit.Material {
        if let m = cache[key] { return m }
        if cache.count > 600 { cache.removeAll(keepingCapacity: true) }
        let m: RealityKit.Material
        if let appearance = key.appearance {
            m = skin(key.tissue, appearance: appearance, look: key.look, globals: key.globals)
        } else {
            m = make(key.tissue, look: key.look, globals: key.globals)
        }
        cache[key] = m
        return m
    }

    /// Skin, with the habitus/oedema/ascites geometry modifier and systemic colour signs.
    private static func skin(_ tissue: Tissue, appearance a: BodyAppearance, look: Look, globals g: MaterialGlobals) -> RealityKit.Material {
        var color = g.mri ? colormap(tissue.mriSignal) : tissue.color
        if !g.mri {
            color = color.blended(with: rgb(226, 190, 70), amount: CGFloat(a.jaundice) * 0.55)
                .blended(with: rgb(150, 160, 205), amount: CGFloat(a.cyanosis) * 0.45)
                .blended(with: rgb(236, 222, 214), amount: CGFloat(a.pallor) * 0.6)
        }
        guard var m = prototype("vsSkin", unlit: g.mri, geometry: "vsSkinShape") else {
            return fallback(tissue, color: color, emissive: .black, look: look)
        }
        m.baseColor = .init(tint: color)
        m.roughness = .init(scale: tissue.roughness)
        m.clearcoat = .init(scale: 0)
        m.emissiveColor = .init(color: look.highlighted ? rgb(40, 200, 190) : .black)
        m.specular = .init(scale: g.clip.code)
        m.metallic = .init(scale: (g.clip.position + 1) / 3)
        // The cleaned skin is a single outer surface: draw both sides so the silhouette is the same everywhere.
        m.faceCulling = .none
        m.custom.value = SIMD4<Float>(a.adiposity, a.ascites, a.edemaLeft, a.edemaRight + (a.female ? 10 : 0))
        m.blending = .transparent(opacity: .init(scale: 1))
        // A see-through layer must not write depth, or organs drawn after it are hidden behind
        // its dark, almost clear surface (patchy "rectangles" in the draw order of its pieces).
        m.writesDepth = false
        return m
    }

    private static func make(_ tissue: Tissue, look: Look, globals g: MaterialGlobals) -> RealityKit.Material {
        var color = g.mri ? colormap(tissue.mriSignal) : tissue.color
        if look.jaundice > 0 && !g.mri { color = color.blended(with: rgb(232, 200, 60), amount: CGFloat(look.jaundice) * 0.8) }
        if look.dim && !g.mri { color = color.subdued }
        var emissive = tissue.emissive
        if look.highlighted { emissive = rgb(40, 200, 190) }
        if look.signal { emissive = rgb(255, 196, 60) }

        let function = look.lesion == nil ? "vsTissue" : "vsLesion"
        let inflated = look.inflate > 0.0002 && look.lesion == nil
        let geometry = look.lesion != nil ? "vsLesionShape" : (inflated ? "vsInflate" : nil)
        guard var m = prototype(function, unlit: g.mri, geometry: geometry) else {
            return fallback(tissue, color: color, emissive: emissive, look: look)
        }
        m.baseColor = .init(tint: color)
        m.roughness = .init(scale: tissue.roughness)
        m.clearcoat = .init(scale: look.dim ? tissue.clearcoat * 0.5 : tissue.clearcoat)
        m.clearcoatRoughness = .init(scale: g.mri ? 0 : tissue.detailCode)
        m.emissiveColor = .init(color: emissive)
        // Clip plane packed into specular/metallic (decoded in the shader).
        m.specular = .init(scale: g.clip.code)
        m.metallic = .init(scale: (g.clip.position + 1) / 3)
        m.faceCulling = g.clip.mode == .off && !g.twoSided ? .back : .none

        if let lesion = look.lesion {
            m.emissiveColor = .init(color: lesion.kind.color)
            let packed = Float(lesion.kind.rawValue) * 10 + min(lesion.radius, 9.9)
            m.custom.value = SIMD4<Float>(lesion.center.x, lesion.center.y, lesion.center.z, packed)
        } else {
            var kind: Float = 0
            var rate = g.wavesPerSecond * look.flowFactor
            if look.occluded {
                kind = 4
                rate = 0
            } else if look.dim {
                kind = 0
                rate = 0
            } else if look.signal {
                kind = 6
            } else if look.glass {
                kind = 5
            } else if look.carrier {
                kind = 8
            } else if look.highlighted {
                kind = 7
            } else if look.glow {
                kind = 3
            } else {
                switch tissue.flow {
                case .arterial: kind = 1
                case .venous: kind = 2
                case .none: kind = 0
                }
            }
            var packed: Float = 0
            if inflated {
                packed = (look.inflateY * 1000).rounded(.down) + min(look.inflate, 0.0999) * 10
                if look.nodular { packed = -packed }
            }
            m.custom.value = SIMD4<Float>(rate, kind, g.mri ? 1 : 0, packed)
        }

        if tissue.opacity < 1 || look.glass || look.carrier {
            m.blending = .transparent(opacity: .init(scale: look.glass || look.carrier ? 1 : tissue.opacity))
            m.writesDepth = !(look.glass || look.carrier)
        } else {
            m.blending = .opaque
        }
        return m
    }

    private static func fallback(_ tissue: Tissue, color: UIColor, emissive: UIColor, look: Look) -> RealityKit.Material {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: look.occluded ? color.withAlphaComponent(1).darker : color)
        m.roughness = .init(scale: tissue.roughness)
        m.clearcoat = .init(scale: tissue.clearcoat)
        if let lesion = look.lesion {
            m.emissiveColor = .init(color: lesion.kind.color)
            m.emissiveIntensity = 0.5
        } else {
            m.emissiveColor = .init(color: emissive)
            m.emissiveIntensity = 1
        }
        if tissue.opacity < 1 {
            m.blending = .transparent(opacity: .init(scale: tissue.opacity))
        }
        return m
    }

    /// Dark blue → cyan → yellow → white false-colour ramp.
    private static func colormap(_ v: Float) -> UIColor {
        let stops: [(Float, SIMD3<Float>)] = [
            (0.00, SIMD3(0.02, 0.02, 0.10)),
            (0.25, SIMD3(0.12, 0.16, 0.62)),
            (0.50, SIMD3(0.06, 0.66, 0.70)),
            (0.75, SIMD3(0.92, 0.80, 0.16)),
            (1.00, SIMD3(1.00, 0.98, 0.94))
        ]
        let x = clampf(v, 0, 1)
        for i in 0..<(stops.count - 1) where x <= stops[i + 1].0 {
            let (a, ca) = stops[i]
            let (b, cb) = stops[i + 1]
            let t = (x - a) / (b - a)
            let c = ca + (cb - ca) * t
            return UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        }
        return .white
    }
}

private extension UIColor {
    func blended(with other: UIColor, amount: CGFloat) -> UIColor {
        let t = min(max(amount, 0), 1)
        guard t > 0 else { return self }
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: a1)
    }

    /// Desaturated and darker: context anatomy that should recede behind the pathology.
    var subdued: UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s * 0.8, brightness: b * 0.86, alpha: a)
    }

    var darker: UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s, brightness: b * 0.35, alpha: a)
    }
}
