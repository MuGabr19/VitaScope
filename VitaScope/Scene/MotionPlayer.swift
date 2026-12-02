import RealityKit
import UIKit
import simd

/// Plays the mechanism animations of a story chapter: objects travelling along body paths,
/// signals sweeping over structures and expanding pulses. Everything lives under `root` (body space).
@MainActor
final class MotionPlayer {
    private let root: Entity
    private var tracks: [Track] = []
    private var time: Float = 0

    /// Highlights the structures a wave is currently passing over.
    var setSignal: (Set<String>) -> Void = { _ in }

    init(root: Entity) {
        self.root = root
    }

    var isEmpty: Bool { tracks.isEmpty }

    func clear() {
        for t in tracks {
            for e in t.entities { e.removeFromParent() }
        }
        tracks.removeAll()
        time = 0
        setSignal([])
    }

    /// Discrete objects travelling along a polyline (body space, metres): a clot, a stone, cancer cells,
    /// germs. `radii` is the lumen radius along the path; a clot or stone fills (and slightly distends)
    /// the vessel or duct it is in, and lies along it.
    func addFlow(path: [Vec3], radii: [Float], kind: ParticleKind, count: Int, size: Float, duration: Float, loop: Bool) {
        let line = Polyline(path)
        guard line.length > 0.005 else { return }
        let profile = RadiusProfile(points: path, radii: radii)
        var flow = Flow(line: line, profile: profile, kind: kind, size: size, duration: max(duration, 0.4), loop: loop, particles: [])
        for i in 0..<max(1, count) {
            let core = ModelEntity(mesh: Self.particleMesh(kind, seed: i), materials: [kind.coreMaterial])
            var halo: ModelEntity?
            if kind.hasHalo {
                let h = ModelEntity(mesh: MeshFactory.unitSphere, materials: [kind.haloMaterial])
                root.addChild(h)
                halo = h
            }
            // Slight per-object offset so a group fills the vessel instead of beading on its centre line.
            let f = Float(i)
            let jitter = count > 1 && !kind.fillsLumen ? Vec3(sin(f * 2.3), cos(f * 1.9), sin(f * 3.7 + 1)) * size * 0.8 : .zero
            root.addChild(core)
            flow.particles.append(.init(core: core, halo: halo, phase: f / Float(max(1, count)), jitter: jitter,
                                        spin: Vec3(sin(f * 1.3), cos(f * 0.7), 0.5)))
        }
        tracks.append(.flow(flow))
        update(0)
    }

    /// Flow inside a vessel, duct, airway or nerve, drawn as a translucent sheath at the vessel's own
    /// calibre with pulses travelling along it (like contrast in angiography), instead of balls.
    func addStream(path: [Vec3], radii: [Float], kind: ParticleKind, pulses: Int, duration: Float) {
        let line = Polyline(path)
        guard line.length > 0.005, let mesh = Self.tubeMesh(line, profile: RadiusProfile(points: path, radii: radii), kind: kind) else { return }
        let material = MaterialLibrary.flowMaterial(color: kind.color, pulsesPerMetre: Float(max(1, pulses)) / line.length,
                                                    speed: line.length / max(duration, 0.4), length: line.length,
                                                    sharp: kind == .impulse)
        let tube = ModelEntity(mesh: mesh, materials: [material])
        root.addChild(tube)
        tracks.append(.stream(tube))
    }

    private static func tubeMesh(_ line: Polyline, profile: RadiusProfile, kind: ParticleKind) -> MeshResource? {
        let step: Float = 0.0025
        let n = min(700, max(2, Int(line.length / step) + 1))
        let sides = 10
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], indices: [UInt32] = []
        var normal = Vec3(0, 0, 1)
        var prevT = line.tangent(at: 0)
        if abs(simd_dot(normal, prevT)) > 0.9 { normal = Vec3(1, 0, 0) }
        normal = simd_normalize(normal - prevT * simd_dot(normal, prevT))
        for i in 0..<n {
            let u = Float(i) / Float(n - 1)
            let c = line.point(at: u)
            let t = line.tangent(at: u)
            // Parallel transport keeps the ring from twisting along curves.
            let axis = simd_cross(prevT, t)
            if simd_length(axis) > 1e-5 {
                let angle = acos(clampf(simd_dot(prevT, t), -1, 1))
                normal = simd_quatf(angle: angle, axis: simd_normalize(axis)).act(normal)
            }
            prevT = t
            let binormal = simd_cross(t, normal)
            // Nerves and signals: a thin sheath; vessels and ducts: just outside the wall.
            // Inside the lumen (the vessel wall around it turns see-through while blood is shown flowing).
            let r = kind == .impulse ? max(profile.radius(at: u) * 0.8, 0.0012) : max(profile.radius(at: u) * 0.7, 0.0008)
            for j in 0..<sides {
                let a = Float(j) / Float(sides) * 2 * .pi
                let dir = normal * cos(a) + binormal * sin(a)
                positions.append(c + dir * r)
                normals.append(dir)
                uvs.append(SIMD2(u * line.length, Float(j) / Float(sides)))
            }
            if i > 0 {
                let base = UInt32((i - 1) * sides), next = UInt32(i * sides)
                for j in 0..<UInt32(sides) {
                    let j1 = (j + 1) % UInt32(sides)
                    indices += [base + j, next + j, next + j1, base + j, next + j1, base + j1]
                }
            }
        }
        var d = MeshDescriptor(name: "flow")
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        d.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        d.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [d])
    }

    /// Lights structures one after another (`cumulative`: they stay lit until the sequence restarts).
    func addWave(steps: [Set<String>], period: Float, cumulative: Bool) {
        guard !steps.isEmpty else { return }
        tracks.append(.wave(Wave(steps: steps, period: max(period, 0.15), cumulative: cumulative)))
        update(0)
    }

    /// Rings of colour spreading out from a point (seizure focus, pain, an electrical impulse).
    func addPulse(at point: Vec3, radius: Float, period: Float, kind: ParticleKind) {
        var pulse = Pulse(center: point, radius: radius, period: max(period, 0.3), rings: [])
        for _ in 0..<2 {
            let ring = ModelEntity(mesh: MeshFactory.unitSphere, materials: [kind.haloMaterial])
            ring.position = point
            root.addChild(ring)
            pulse.rings.append(ring)
        }
        tracks.append(.pulse(pulse))
        update(0)
    }

    func update(_ dt: Float) {
        guard !tracks.isEmpty else { return }
        time += dt
        var signal: Set<String> = []
        for track in tracks {
            switch track {
            case .flow(let f): f.update(time)
            case .stream: break   // animated in its shader
            case .wave(let w): signal.formUnion(w.lit(at: time))
            case .pulse(let p): p.update(time)
            }
        }
        if signal != lastSignal {
            lastSignal = signal
            setSignal(signal)
        }
    }
    private var lastSignal: Set<String> = []

    // MARK: Tracks

    private enum Track {
        case flow(Flow)
        case stream(ModelEntity)
        case wave(Wave)
        case pulse(Pulse)

        var entities: [Entity] {
            switch self {
            case .flow(let f): return f.particles.flatMap { [$0.core] + ($0.halo.map { [$0] } ?? []) }
            case .stream(let e): return [e]
            case .wave: return []
            case .pulse(let p): return p.rings
            }
        }
    }

    @MainActor
    private struct Flow {
        struct Particle {
            let core: ModelEntity
            let halo: ModelEntity?
            let phase: Float
            let jitter: Vec3
            let spin: Vec3
        }
        let line: Polyline
        let profile: RadiusProfile
        let kind: ParticleKind
        let size: Float
        let duration: Float
        let loop: Bool
        var particles: [Particle]

        func update(_ t: Float) {
            for p in particles {
                var u: Float
                var fade: Float = 1
                if loop {
                    u = (t / duration + p.phase).truncatingRemainder(dividingBy: 1)
                    // Fade in/out at the ends so the loop has no visible jump.
                    fade = min(1, min(u, 1 - u) * 8)
                } else {
                    // Travel once, settle at the end, hold, then replay.
                    let cycle = duration * 1.6 + 1.5
                    let local = (t + p.phase * duration * 0.6).truncatingRemainder(dividingBy: cycle)
                    let x = min(1, local / duration)
                    // Mostly steady travel, slowing as it wedges in at the end.
                    u = x * 0.6 + (1 - (1 - x) * (1 - x)) * 0.4
                    fade = min(1, local * 4)
                }
                let pos = line.point(at: u) + p.jitter
                p.core.position = pos
                p.halo?.position = pos
                if kind.fillsLumen {
                    // Elongated along the vessel and as wide as its lumen (a little more: it distends it).
                    let r = max(profile.radius(at: u) * 1.15, size * 0.5) * fade
                    p.core.scale = Vec3(r, r, r * (kind == .clot ? 2.8 : 1.4))
                    p.core.orientation = simd_quatf(from: Vec3(0, 0, 1), to: line.tangent(at: u))
                    p.halo?.scale = Vec3(repeating: r * 1.6)
                } else {
                    let pulse = kind.throbs ? 1 + 0.25 * sin(t * 9 + p.phase * 6) : 1
                    p.core.scale = Vec3(repeating: size * fade) * kind.shape * pulse
                    p.halo?.scale = Vec3(repeating: size * 1.6 * fade * pulse)
                    if kind.tumbles {
                        p.core.orientation = simd_quatf(angle: t * 2.2 + p.phase * 9, axis: simd_normalize(p.spin))
                    }
                }
            }
        }
    }

    private struct Wave {
        let steps: [Set<String>]
        let period: Float
        let cumulative: Bool

        func lit(at t: Float) -> Set<String> {
            // One extra beat at the end: all lit (cumulative) or none, before the sequence restarts.
            let n = steps.count + 1
            let i = Int(t / period) % n
            guard i < steps.count else { return cumulative ? steps.reduce([], { $0.union($1) }) : [] }
            return cumulative ? steps[0...i].reduce([], { $0.union($1) }) : steps[i]
        }
    }

    @MainActor
    private struct Pulse {
        let center: Vec3
        let radius: Float
        let period: Float
        var rings: [ModelEntity]

        func update(_ t: Float) {
            for (i, ring) in rings.enumerated() {
                let u = (t / period + Float(i) / Float(rings.count)).truncatingRemainder(dividingBy: 1)
                ring.scale = Vec3(repeating: max(0.001, radius * u))
                ring.components.set(OpacityComponent(opacity: 0.55 * (1 - u) * (1 - u)))
            }
        }
    }

    private static func particleMesh(_ kind: ParticleKind, seed: Int) -> MeshResource {
        switch kind {
        case .cells, .clot, .stone, .plaque, .protein, .pus, .food:
            return LesionMesh.mesh(.lobulated, seed: 7 + seed % 4)
        default:
            return MeshFactory.unitSphere
        }
    }
}

/// What a moving object is; decides its colour, shape and behaviour.
enum ParticleKind: String {
    case clot, blood, oxygen, deoxygenated, cells, impulse, stone, acid, food, bacteria, virus, urine, bile,
         plaque, medicine, air, pus, dopamine, protein, immune, fluid, sperm, hormone, smoke

    init(name: String?) {
        self = name.flatMap(ParticleKind.init(rawValue:)) ?? .blood
    }

    var color: UIColor {
        switch self {
        case .clot: return UIColor(red: 0.36, green: 0.03, blue: 0.06, alpha: 1)
        case .blood, .oxygen: return UIColor(red: 0.86, green: 0.1, blue: 0.12, alpha: 1)
        case .deoxygenated: return UIColor(red: 0.25, green: 0.3, blue: 0.85, alpha: 1)
        case .cells: return UIColor(red: 0.62, green: 0.32, blue: 0.62, alpha: 1)
        case .impulse: return UIColor(red: 1.0, green: 0.88, blue: 0.35, alpha: 1)
        case .stone: return UIColor(red: 0.82, green: 0.68, blue: 0.38, alpha: 1)
        case .acid: return UIColor(red: 0.72, green: 0.95, blue: 0.18, alpha: 1)
        case .food: return UIColor(red: 0.62, green: 0.42, blue: 0.24, alpha: 1)
        case .bacteria: return UIColor(red: 0.28, green: 0.82, blue: 0.38, alpha: 1)
        case .virus: return UIColor(red: 0.92, green: 0.3, blue: 0.52, alpha: 1)
        case .urine, .fluid: return UIColor(red: 0.98, green: 0.86, blue: 0.3, alpha: 1)
        case .bile: return UIColor(red: 0.45, green: 0.72, blue: 0.2, alpha: 1)
        case .plaque: return UIColor(red: 0.96, green: 0.86, blue: 0.5, alpha: 1)
        case .medicine: return UIColor(red: 0.2, green: 0.85, blue: 0.8, alpha: 1)
        case .air: return UIColor(red: 0.72, green: 0.86, blue: 1.0, alpha: 1)
        case .pus: return UIColor(red: 0.9, green: 0.86, blue: 0.5, alpha: 1)
        case .dopamine: return UIColor(red: 0.62, green: 0.5, blue: 1.0, alpha: 1)
        case .protein: return UIColor(red: 0.95, green: 0.62, blue: 0.24, alpha: 1)
        case .immune: return UIColor(red: 0.94, green: 0.95, blue: 1.0, alpha: 1)
        case .sperm: return UIColor(red: 0.92, green: 0.92, blue: 0.95, alpha: 1)
        case .hormone: return UIColor(red: 1.0, green: 0.55, blue: 0.75, alpha: 1)
        case .smoke: return UIColor(red: 0.42, green: 0.4, blue: 0.38, alpha: 1)
        }
    }

    /// Legend label shown under the story text.
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .clot: return lang.t("Clot", "جلطة")
        case .blood: return lang.t("Blood", "الدم")
        case .oxygen: return lang.t("Oxygen-rich blood", "دم مُحمّل بالأكسجين")
        case .deoxygenated: return lang.t("Oxygen-poor blood", "دم قليل الأكسجين")
        case .cells: return lang.t("Cancer cells", "خلايا سرطانية")
        case .impulse: return lang.t("Electrical signal", "إشارة كهربائية")
        case .stone: return lang.t("Stone", "حصوة")
        case .acid: return lang.t("Stomach acid", "حمض المعدة")
        case .food: return lang.t("Food", "الطعام")
        case .bacteria: return lang.t("Bacteria", "بكتيريا")
        case .virus: return lang.t("Virus", "فيروس")
        case .urine: return lang.t("Urine", "البول")
        case .bile: return lang.t("Bile", "العصارة الصفراوية")
        case .plaque: return lang.t("Fatty plaque", "ترسبات دهنية")
        case .medicine: return lang.t("Medicine", "الدواء")
        case .air: return lang.t("Air", "الهواء")
        case .pus: return lang.t("Pus", "صديد")
        case .dopamine: return lang.t("Dopamine", "الدوبامين")
        case .protein: return lang.t("Abnormal protein", "بروتين غير طبيعي")
        case .immune: return lang.t("Immune cells", "خلايا مناعية")
        case .fluid: return lang.t("Fluid", "سوائل")
        case .sperm: return lang.t("Sperm", "حيوانات منوية")
        case .hormone: return lang.t("Hormone", "هرمون")
        case .smoke: return lang.t("Smoke", "الدخان")
        }
    }

    /// Non-uniform scale of the core (red cells are discs, signals are slightly stretched).
    var shape: Vec3 {
        switch self {
        case .blood, .oxygen, .deoxygenated: return Vec3(1, 0.45, 1)
        default: return Vec3(repeating: 1)
        }
    }

    /// Glow colour; dark objects (a clot) get a bright edge so they stand out against red vessels.
    var haloColor: UIColor {
        switch self {
        case .clot: return UIColor(red: 1.0, green: 0.62, blue: 0.3, alpha: 1)
        case .cells: return UIColor(red: 0.85, green: 0.45, blue: 1.0, alpha: 1)
        case .stone: return UIColor(red: 1.0, green: 0.9, blue: 0.5, alpha: 1)
        default: return color
        }
    }

    /// Continuous flow inside a vessel, duct, airway or nerve: drawn as a pulsing sheath, not objects.
    var streams: Bool {
        switch self {
        case .blood, .oxygen, .deoxygenated, .impulse, .urine, .bile, .fluid, .acid, .air, .medicine: return true
        default: return false
        }
    }

    /// Objects that plug the lumen they travel in.
    var fillsLumen: Bool { self == .clot || self == .stone }

    /// A soft glow so small objects stay visible through the organs around them.
    var hasHalo: Bool { !fillsLumen && self != .food }

    var throbs: Bool { self == .impulse || self == .medicine || self == .hormone || self == .dopamine }
    var tumbles: Bool { self != .impulse && self != .air }

    /// A solid, lit core that sits in the anatomy (hidden behind tissue like a real object).
    var coreMaterial: RealityKit.Material {
        if throbs || self == .air {
            var m = UnlitMaterial(color: color)
            m.readsDepth = true
            return m
        }
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: color)
        m.roughness = .init(floatLiteral: 0.45)
        m.emissiveColor = .init(color: color)
        m.emissiveIntensity = 0.35
        return m
    }

    /// A soft glow drawn on top of everything, so the object is seen through the organs around it.
    var haloMaterial: RealityKit.Material {
        var m = UnlitMaterial(color: haloColor)
        m.blending = .transparent(opacity: .init(floatLiteral: throbs ? 0.3 : 0.2))
        m.readsDepth = false
        m.writesDepth = false
        return m
    }
}

/// A path through the body, sampled by arc length.
struct Polyline {
    let points: [Vec3]
    private let cumulative: [Float]
    var length: Float { cumulative.last ?? 0 }

    init(_ raw: [Vec3]) {
        points = Polyline.smooth(raw)
        var c: [Float] = [0]
        for i in 1..<max(1, points.count) {
            c.append(c[i - 1] + simd_distance(points[i - 1], points[i]))
        }
        cumulative = c
    }

    func point(at u: Float) -> Vec3 {
        guard points.count > 1 else { return points.first ?? .zero }
        let d = clampf(u, 0, 1) * length
        var lo = 0, hi = cumulative.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] < d { lo = mid } else { hi = mid }
        }
        let span = cumulative[hi] - cumulative[lo]
        let t = span > 0 ? (d - cumulative[lo]) / span : 0
        return simd_mix(points[lo], points[hi], Vec3(repeating: t))
    }

    func tangent(at u: Float) -> Vec3 {
        let e: Float = 0.004
        let a = point(at: max(0, u - e)), b = point(at: min(1, u + e))
        let d = b - a
        return simd_length(d) > 1e-6 ? simd_normalize(d) : Vec3(0, 1, 0)
    }

    /// Catmull–Rom through the control points so travel follows curves instead of corners.
    private static func smooth(_ p: [Vec3]) -> [Vec3] {
        guard p.count > 2 else { return p }
        var out: [Vec3] = []
        for i in 0..<(p.count - 1) {
            let p0 = p[max(i - 1, 0)], p1 = p[i], p2 = p[i + 1], p3 = p[min(i + 2, p.count - 1)]
            for s in 0..<6 {
                let t = Float(s) / 6
                let t2 = t * t, t3 = t2 * t
                let a = 2 * p1
                let b = (p2 - p0) * t
                let c = (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                let d = (3 * p1 - p0 - 3 * p2 + p3) * t3
                out.append(0.5 * (a + b + c + d))
            }
        }
        out.append(p[p.count - 1])
        return out
    }
}

enum Centerline {
    /// Approximate centre line of a tube-like structure from its vertices: voxel centroids,
    /// chained from one end by nearest neighbour, then lightly smoothed.
    static func compute(_ verts: [Vec3]) -> [Vec3] {
        guard verts.count > 8 else { return verts }
        var lo = verts[0], hi = verts[0]
        for v in verts {
            lo = simd_min(lo, v)
            hi = simd_max(hi, v)
        }
        let extent = simd_reduce_max(hi - lo)
        guard extent > 0.002 else { return [(lo + hi) / 2] }
        // About 6 mm cells (never more than ~160 along the tube): coarse cells averaged the two sides of a
        // curve together and put the line, and the flow drawn on it, outside the vessel.
        let cell = max(extent / 160, min(0.006, extent / 16))
        var sums: [SIMD3<Int32>: (Vec3, Float)] = [:]
        for v in verts {
            let key = SIMD3<Int32>(((v - lo) / cell).rounded(.down))
            let s = sums[key] ?? (.zero, 0)
            sums[key] = (s.0 + v, s.1 + 1)
        }
        var pts = sums.values.map { $0.0 / $0.1 }
        let centre = pts.reduce(Vec3.zero, +) / Float(pts.count)
        // Start at the point farthest from the middle: one end of the tube.
        guard let startIndex = pts.indices.max(by: { simd_distance(pts[$0], centre) < simd_distance(pts[$1], centre) }) else { return pts }
        var chain = [pts.remove(at: startIndex)]
        while !pts.isEmpty {
            let last = chain[chain.count - 1]
            let j = pts.indices.min { simd_distance_squared(pts[$0], last) < simd_distance_squared(pts[$1], last) }!
            // Large jumps mean a side branch or the far wall of a wide organ: skip those points.
            if simd_distance(pts[j], last) > cell * 3.5 {
                pts.remove(at: j)
                continue
            }
            chain.append(pts.remove(at: j))
        }
        // Moving average to iron out zig-zags across the tube's width.
        guard chain.count > 4 else { return chain }
        var smooth = chain
        for i in 1..<(chain.count - 1) {
            let a = chain[max(0, i - 2)], b = chain[i - 1], c = chain[i], d = chain[i + 1], e = chain[min(chain.count - 1, i + 2)]
            smooth[i] = (a + b * 2 + c * 3 + d * 2 + e) / 9
        }
        return smooth
    }

    /// The part of a centre line between fractions `start` and `end` of its length.
    static func slice(_ line: [Vec3], start: Float, end: Float) -> [Vec3] {
        guard line.count > 1 else { return line }
        let poly = Polyline(line)
        let a = clampf(start, 0, 1), b = clampf(end, 0, 1)
        let n = max(2, Int(abs(b - a) * 24))
        return (0...n).map { poly.point(at: a + (b - a) * Float($0) / Float(n)) }
    }
}

/// Lumen radius along a path, by fraction of its length.
struct RadiusProfile {
    private let fractions: [Float]
    private let radii: [Float]

    init(points: [Vec3], radii: [Float]) {
        var c: [Float] = [0]
        for i in 1..<max(1, points.count) { c.append(c[i - 1] + simd_distance(points[i - 1], points[i])) }
        let total = max(c.last ?? 1, 1e-6)
        fractions = c.map { $0 / total }
        self.radii = radii.count == points.count ? radii : Array(repeating: 0.003, count: points.count)
    }

    func radius(at u: Float) -> Float {
        guard let i = fractions.firstIndex(where: { $0 >= u }) else { return radii.last ?? 0.003 }
        return radii[i]
    }
}
