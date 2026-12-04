import Combine
import Foundation
import RealityKit
import UIKit

struct StructureSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let layer: AnatomyLayer
    let tissue: Tissue
    let members: [String]
}

/// The real, layered anatomical body (Z-Anatomy derived assets) plus everything
/// that animates it: heartbeat, breathing, pulse waves and disease overlays.
///
/// All meshes share one body coordinate space: metres, Y up, facing +Z,
/// +X = patient's LEFT side, feet at y = 0, height ≈ 1.74 m.
@MainActor
final class BodyScene {
    enum Motion: String {
        case still = "", heart, atria, lungR, lungL, diaphragm, chest, chestSkin
    }

    @MainActor
    final class Node {
        let id: String
        let info: AnatomyManifest.Structure
        let entity: Entity
        let models: [Entity]
        let tissue: Tissue
        let layer: AnatomyLayer
        let motion: Motion
        let restPosition: Vec3
        var deformScale = Vec3(repeating: 1)
        var deformCenter = Vec3.zero
        var look = Look()
        /// Material state currently on the entity (materials are only reassigned when it changes).
        var materialKey: MaterialKey?
        /// Part of the current condition (stays solid in focus mode).
        var involved = false
        var opacity: Float = 1
        /// Unrelated anatomy in focus mode: drawn subdued, cut away when it covers the pathology.
        var background = false
        /// The rest of an affected organ in focus mode (e.g. the other lung lobes).
        var context = false
        /// Not drawn: far from the view, or cut away in front of the pathology.
        var culled = false
        /// Affected tissue made see-through where it covers the structure being explained.
        var thinned = false
        /// Cut by the dissection plane (unrelated anatomy and skin in focus mode).
        var dissected = false
        /// An unrelated vessel or nerve in front of the region, removed whole by the dissection.
        var removedWhole = false
        /// Level of detail: full-resolution "hi" meshes and lighter "lo" ones (empty for single-level parts).
        /// Full-resolution and light meshes of a two-level structure; the one entity swaps between them.
        var hiMesh: MeshResource?
        var loMesh: MeshResource?
        var detailed: Bool?

        /// The full-resolution mesh of a model (for picking and geometry, whatever level is shown).
        func shapeMesh(_ model: Entity) -> MeshResource? {
            hiMesh ?? model.components[ModelComponent.self]?.mesh
        }
        /// An unrelated organ or vessel in front of the region, sectioned by the organ plane.
        var sectioned = false
        /// Aorta, venae cavae, pulmonary vessels and the like (kept whole by the dissection).
        lazy var greatVessel: Bool = {
            let name = info.name
            return BodyScene.greatVessel?.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
        }()

        init(id: String, info: AnatomyManifest.Structure, entity: Entity, models: [Entity], layer: AnatomyLayer) {
            self.id = id
            self.info = info
            self.entity = entity
            self.models = models
            self.layer = layer
            tissue = Self.tissue(info)
            // The bronchial tree stays in one piece: only some segmental bronchi carry the lung's
            // breathing motion in the asset, which tore them away from the lobar bronchi and trachea.
            // The trachea and main bronchi stay put; lobar and segmental airways breathe with their lung.
            let name = info.name.lowercased()
            let central = name == "trachea" || name.contains("main bronchus") || name.hasPrefix("bronchi")
            motion = central ? .still : (Motion(rawValue: info.motion) ?? .still)
            restPosition = entity.position
        }

        /// The asset labels most muscle bellies "tendon"; only real tendons, fasciae and tracts keep that look.
        private static func tissue(_ info: AnatomyManifest.Structure) -> Tissue {
            let t = Tissue(rawValue: info.tissue) ?? .organ
            guard t == .tendon, info.layer == AnatomyLayer.muscles.rawValue else { return t }
            let fibrous = ["tendon", "aponeuros", "retinacul", "fascia", "tract", "ligament", "sheath"]
            let name = info.name.lowercased()
            return fibrous.contains(where: { name.contains($0) }) ? .tendon : .muscle
        }
    }

    // MARK: Public state
    let anchor = AnchorEntity(world: .zero)
    let camera = CameraRig()
    let physiology = PhysiologyClock()
    let heightScale: Float
    private(set) var isLoaded = false
    private(set) var loadError: String?
    var paused = false { didSet { if oldValue != paused { refreshMaterials() } } }
    var speed: Float = 1 { didSet { if oldValue != speed { refreshMaterials() } } }

    // MARK: Structure
    private let manifest = AnatomyStore.shared.manifest
    private let body = Entity()
    private var layerRoots: [AnatomyLayer: Entity] = [:]
    private var nodes: [String: Node] = [:]
    private var orderedNodes: [Node] = []
    private var pickCache: [Entity.ID: PickMesh] = [:]
    private var animated: [Node] = []
    private var hiddenBySex: Set<String> = []
    private var userHidden: Set<String> = []
    private let sex: Sex
    /// Organs drawn whole while their schematic subdivisions stay invisible: the subdivisions are still
    /// found by condition files (a lesion in segment VIII, a metastasis in segment V), and whatever is
    /// applied to them is shown on the whole organ. The eight Couinaud segments of the liver are flat-sided
    /// blocks, the liver itself is the real smooth organ.
    private static let wholeOrgans: [String: String] = ["Liver": "segment of liver"]
    /// Subdivision node id → whole organ node.
    private var proxyOf: [String: Node] = [:]
    private var matchCache: [String: [Node]] = [:]
    private var vertexCache: [String: [Vec3]] = [:]

    // Motion anchors (body coordinates).
    private var heartCenter = Vec3(0.035, 1.285, 0.03)
    private var atriaCenter = Vec3(0.0, 1.30, 0.02)
    private var lungAnchorR = Vec3(-0.03, 1.42, -0.02)
    private var lungAnchorL = Vec3(0.03, 1.42, -0.02)
    private var chestAnchor = Vec3(0, 1.28, -0.08)

    // Visual state.
    private var globals = MaterialGlobals()
    private let baseAppearance: BodyAppearance
    private var appearance: BodyAppearance
    private var layerSettings = AnatomyLayer.defaults
    /// Fades structures that are not part of the condition so the pathology stands out.
    var focusMode = true { didSet { if oldValue != focusMode { applyOpacities() } } }
    private(set) var involvedCount = 0
    private var overlays: [(entity: ModelEntity, tissue: Tissue)] = []
    /// Parent for pathology that belongs to no single structure (lymph nodes).
    private let pathologyRoot = Entity()
    private let motionRoot = Entity()
    private lazy var motionPlayer: MotionPlayer = {
        let player = MotionPlayer(root: motionRoot)
        player.setSignal = { [weak self] ids in self?.setSignal(ids) }
        return player
    }()
    private var currentMotions: [StoryMotion] = []
    private var signalled: Set<String> = []
    /// Structures a chapter animation runs over; kept solid in focus mode.
    private var motionInvolved: Set<String> = []
    private var deformed: [Node] = []
    private(set) var selectedID: String?
    private var elapsed: Float = 0
    private weak var arView: ARView?
    private var updateSubscription: Cancellable?
    private let frames = PerfLog.Frames()

    // MARK: Init

    init(patient: Patient) {
        heightScale = Float(patient.effectiveHeightCm / 174)
        sex = patient.sex

        body.name = "Body"
        body.isEnabled = false
        body.scale = Vec3(repeating: heightScale)
        anchor.addChild(body)
        anchor.addChild(camera.entity)

        body.addChild(pathologyRoot)
        body.addChild(motionRoot)
        for layer in AnatomyLayer.allCases {
            let root = Entity()
            root.name = layer.title
            body.addChild(root)
            layerRoots[layer] = root
        }

        // Habitus and systemic signs measured in the patient (the skin shader draws them).
        var a = BodyAppearance()
        a.female = patient.sex == .female
        if let bmi = patient.bmi { a.adiposity = clampf((Float(bmi) - 23) / 15, -0.3, 1.2) }
        if let o = patient.spo2 { a.cyanosis = clampf(Float(88 - o) / 12, 0, 1) }
        if let hb = patient.labs.hemoglobin { a.pallor = clampf(Float(11 - hb) / 5, 0, 1) }
        if let bili = patient.labs.bilirubin { a.jaundice = clampf(Float(bili - 2.5) / 10, 0, 1) }
        baseAppearance = a
        appearance = a

        addLights()
        let f = focusPoint(.body)
        camera.jump(target: f.target, distance: f.distance)
    }

    func attach(to view: ARView) {
        arView = view
        view.environment.background = .color(globals.mri ? .black : Theme.sceneBackground)
        view.scene.addAnchor(anchor)
        Task { @MainActor [weak view] in
            guard let env = await StudioEnvironment.resource(), let view else { return }
            view.environment.lighting.resource = env
            view.environment.lighting.intensityExponent = 0.4
        }
        updateSubscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated {
                self?.tick(Float(event.deltaTime))
            }
        }
    }

    // MARK: Loading

    /// Called every other frame (label projection).
    var onFrame: (() -> Void)?
    private var frameCount = 0

    /// Screen position (view points) of a world-space point, or nil when behind the camera.
    func project(_ world: Vec3) -> CGPoint? {
        guard let arView else { return nil }
        let m = camera.entity.transformMatrix(relativeTo: nil)
        let forward = -Vec3(m.columns.2.x, m.columns.2.y, m.columns.2.z)
        let eye = Vec3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        guard simd_dot(world - eye, forward) > 0.01 else { return nil }
        return arView.project(world)
    }

    /// Called after the layers that are hidden by default finish loading in the background.
    var onDeferredLayersLoaded: (() -> Void)?

    /// Loads the layers visible right now first (so the body appears quickly),
    /// then the hidden ones (muscles, nervous system…) in the background.
    func load() async {
        guard let manifest else {
            loadError = "Anatomy assets are missing from the app bundle."
            return
        }
        var files: [(AnatomyLayer, String)] = []
        for layer in AnatomyLayer.allCases {
            if let entry = manifest.layers[layer.rawValue] { files.append((layer, entry.file)) }
            if sex == .female, let entry = manifest.femaleLayers?[layer.rawValue] { files.append((layer, entry.file)) }
        }
        let shownNow = { (layer: AnatomyLayer) in (self.layerSettings[layer] ?? layer.defaultSetting).visible }
        let firstFiles = files.filter { shownNow($0.0) }
        async let programs: Void = MaterialLibrary.prepare()
        await load(firstFiles, manifest: manifest)
        await programs
        isLoaded = !nodes.isEmpty || firstFiles.isEmpty
        PerfLog.measure("initial materials") { refreshMaterials() }
        applyOpacities()
        // Reveal once the shaders have had a few frames to compile (avoids placeholder flashes).
        try? await Task.sleep(nanoseconds: 350_000_000)
        body.isEnabled = true
        PerfLog.mark("scene ready")
        if !currentMotions.isEmpty { setMotions(currentMotions) }

        let deferred = files.filter { !shownNow($0.0) }
        guard !deferred.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.load(deferred, manifest: manifest)
            PerfLog.mark("deferred layers ready")
            // Paths through layers that were still loading can be resolved now.
            if !self.currentMotions.isEmpty { self.setMotions(self.currentMotions) }
            self.onDeferredLayersLoaded?()
        }
    }

    private func load(_ files: [(AnatomyLayer, String)], manifest: AnatomyManifest) async {
        // The store parses every file once per app run (it starts at launch); each viewer gets clones.
        let store = AnatomyStore.shared
        store.prefetch()
        for (layer, file) in files {
            guard let root = await store.instance(of: file) else {
                loadError = "Could not load \(file)."
                continue
            }
            layerRoots[layer]?.addChild(root)
            index(root, layer: layer, manifest: manifest)
        }

        orderedNodes = nodes.values.sorted { $0.id < $1.id }
        pickWarmIndex = 0
        computeAnchors()
        applySexVisibility()
        proxyOf.removeAll()
        for whole in orderedNodes where Self.wholeOrgans[whole.info.name] != nil {
            let pattern = Self.wholeOrgans[whole.info.name]!
            for part in orderedNodes where part !== whole && part.info.name.range(of: pattern, options: .caseInsensitive) != nil {
                proxyOf[part.id] = whole
                part.entity.isEnabled = false
            }
        }
        matchCache.removeAll()
        animated = orderedNodes.filter { $0.motion != .still }
    }

    private func index(_ root: Entity, layer: AnatomyLayer, manifest: AnatomyManifest) {
        for e in descendants(of: root) {
            guard e.name.count == 5, e.name.hasPrefix("s") || e.name.hasPrefix("f"), nodes[e.name] == nil,
                  let info = manifest.structures[e.name] else { continue }
            var models = descendants(of: e).filter { $0.components[ModelComponent.self] != nil }
            guard !models.isEmpty else { continue }
            // Two detail levels become one entity whose mesh is swapped: half the entities for RealityKit to
            // update every frame.
            var hiMesh: MeshResource?, loMesh: MeshResource?
            if let hi = models.first(where: { $0.name == "hi" }), let lo = models.first(where: { $0.name == "lo" }) {
                hiMesh = hi.components[ModelComponent.self]?.mesh
                loMesh = lo.components[ModelComponent.self]?.mesh
                lo.removeFromParent()
                models = [hi]
            }
            // Nothing here casts shadows; without this RealityKit still prepares shadow data for every part
            // on every frame.
            for m in models { m.components.set(DynamicLightShadowComponent(castsShadow: false)) }
            let node = Node(id: e.name, info: info, entity: e, models: models, layer: layer)
            node.hiMesh = hiMesh
            node.loMesh = loMesh
            nodes[e.name] = node
        }
    }

    private func descendants(of e: Entity) -> [Entity] {
        var out: [Entity] = []
        var stack: [Entity] = [e]
        while let x = stack.popLast() {
            out.append(x)
            stack.append(contentsOf: Array(x.children))
        }
        return out
    }

    private func union(_ motion: Motion) -> Bounds? {
        let list = orderedNodes.filter { $0.motion == motion }
        guard let first = list.first else { return nil }
        return list.dropFirst().reduce(first.info.bounds) { $0.union($1.info.bounds) }
    }

    private func computeAnchors() {
        if let h = union(.heart) {
            heartCenter = h.center
            if let a = union(.atria) { heartCenter = h.union(a).center }
        }
        if let a = union(.atria) { atriaCenter = a.center }
        if let h = union(.heart) {
            // Left, anterior and inferior: where the apex beat is felt.
            heartApex = Vec3(h.center.x + h.size.x * 0.25, h.lo.y + h.size.y * 0.05, h.center.z + h.size.z * 0.25)
        }
        // Lungs expand down, out and forward from the hilum/apex region.
        if let r = union(.lungR) { lungAnchorR = Vec3(r.hi.x, r.hi.y, r.lo.z + r.size.z * 0.3) }
        if let l = union(.lungL) { lungAnchorL = Vec3(l.lo.x, l.hi.y, l.lo.z + l.size.z * 0.3) }
        if let c = union(.chest) { chestAnchor = Vec3(0, c.center.y, c.lo.z + 0.02) }
        if let r = union(.lungR), let l = union(.lungL) {
            lungBase = min(r.lo.y, l.lo.y)
            lungHeight = max(r.hi.y, l.hi.y) - lungBase
        }
        // The organs under the diaphragm ride on it: the liver, stomach and spleen move fully with it,
        // the kidneys and pancreas about half, the bowel a little, the pelvis not at all. Short vessels
        // among them (hepatic, splenic, renal…) move with their organ; long trunks (aorta, IVC) stay.
        abdominal = orderedNodes.compactMap { n in
            guard n.motion == .still, n.layer != .skin, n.layer != .skeleton, n.layer != .muscles else { return nil }
            let b = n.info.bounds
            if n.layer != .organs && b.size.y > 0.12 { return nil }
            let w = clampf((b.center.y - (lungBase - 0.30)) / 0.25, 0, 1)
            return w > 0.02 && b.center.y < lungBase + 0.03 ? (n, w) : nil
        }
    }
    /// Apex of the heart: it stays nearly still while the base (valve plane) moves toward it in systole.
    private var heartApex = Vec3(0.06, 1.23, 0.06)
    private var lungBase: Float = 1.15
    private var lungHeight: Float = 0.25
    private var abdominal: [(node: Node, weight: Float)] = []

    /// Hides structures of the other sex (male skin, pelvis and genitalia are replaced for female patients).
    private func applySexVisibility() {
        let other = sex == .female ? "male" : "female"
        for node in orderedNodes where node.info.sex == other {
            node.entity.isEnabled = false
            hiddenBySex.insert(node.id)
        }
    }

    // MARK: Layers, cross-section, MRI

    func applyLayers(_ settings: [AnatomyLayer: LayerSetting]) {
        layerSettings = settings
        for (layer, root) in layerRoots {
            let s = settings[layer] ?? layer.defaultSetting
            root.isEnabled = s.visible && s.opacity > 0.02
        }
        applyOpacities()
    }

    // MARK: Culling and dissection

    /// In focus mode the body stays solid, as in a dissection or an atlas such as Snell's: the unrelated
    /// body wall and organs in front of the affected region are cut away along one clean plane facing the
    /// camera (ribs, sternum and muscles are sectioned there, never left as stray pieces), everything behind
    /// it stays complete, and context far from the view is not drawn at all.
    private var cullCenter = Vec3(repeating: 1e6)
    private var cullRadius: Float = 0
    private var cullDirection = Vec3.zero
    /// Union of the affected structures (body space), the region the dissection exposes.
    private var focusBox: Bounds?
    private var focusSignature = "-"
    private var focusNodeCount = 0
    /// The dissection planes for the body wall and for unrelated organs that cover the region (nil when
    /// nothing is in focus).
    private(set) var dissection: ClipPlane?
    private var organDissection: ClipPlane?

    /// The body wall, opened through the middle of the region.
    private static let wallLayers: Set<AnatomyLayer> = [.skin, .muscles, .skeleton]
    /// Unrelated vessels and nerves go with the body wall (intercostal vessels must not hang in the air
    /// once their ribs are removed); the great vessels are only cut in front of the region, so the aorta
    /// and venae cavae stay whole next to the heart.
    private static let conduitLayers: Set<AnatomyLayer> = [.arteries, .veins, .nerves]
    private static let greatVessel = try? NSRegularExpression(
        pattern: "aorta|aortic arch|pulmonary trunk|vena cava|brachiocephalic|subclavian|common carotid|internal jugular|"
            + "pulmonary (artery|vein)|azygos|common iliac|external iliac|femoral|portal vein|vagus nerve|phrenic nerve",
        options: .caseInsensitive)

    /// The plane that cuts a structure, if any.
    private func plane(for n: Node) -> ClipPlane? {
        guard n.dissected, !LaunchOptions.xNoDissect else { return nil }
        if Self.wallLayers.contains(n.layer) { return dissection }
        // Vessels and nerves are never cut (a cut vessel looks like it ends in mid-air or runs into an organ):
        // unrelated ones in front of the region are removed whole instead (see updateCulling).
        if Self.conduitLayers.contains(n.layer) { return nil }
        return n.sectioned ? organDissection : nil
    }

    /// The plane facing the camera through the affected region (`depth` 0 = its front, 0.5 = its middle).
    private func dissectionPlane(eye: Vec3, box: Bounds, depth: Float) -> ClipPlane {
        let d = box.center - eye
        func front(_ lo: Float, _ hi: Float, towardsHigh: Bool) -> Float {
            // From the side the camera is on, `depth` of the way into the region.
            towardsHigh ? hi + 0.006 - (hi - lo) * depth : lo - 0.006 + (hi - lo) * depth
        }
        var plane = ClipPlane()
        let a = simd_abs(d)
        if a.y > a.x && a.y > a.z {
            plane.mode = .axial
            plane.reversed = d.y > 0              // looking up from below: remove what is below
            plane.at = front(box.lo.y, box.hi.y, towardsHigh: d.y < 0)
        } else if a.z >= a.x {
            plane.mode = .coronal
            plane.reversed = d.z > 0              // looking from behind: remove what is behind
            plane.at = front(box.lo.z, box.hi.z, towardsHigh: d.z < 0)
        } else {
            plane.mode = .sagittal
            plane.reversed = d.x < 0              // looking from the patient's left: remove the left side
            plane.at = front(box.lo.x, box.hi.x, towardsHigh: d.x < 0)
        }
        return plane
    }

    private func updateCulling(force: Bool = false) {
        let c = camera.target / heightScale
        // Well beyond the screen edges (even for parts behind the target), so nothing on screen is cut.
        let r = max(camera.distance / heightScale * 1.35 + 0.08, 0.4)
        let m = camera.entity.transformMatrix(relativeTo: nil)
        let eye = Vec3(m.columns.3.x, m.columns.3.y, m.columns.3.z) / heightScale
        let direction = simd_normalize(c - eye)
        guard force || simd_distance(c, cullCenter) > r * 0.02 || abs(r - cullRadius) > r * 0.02
                || simd_dot(direction, cullDirection) < 0.9995 else { return }
        cullCenter = c
        cullRadius = r
        cullDirection = direction

        // The body wall is opened through the middle of the affected region (the front of the ribcage comes
        // off in one clean section, as in an atlas plate); unrelated organs are only sectioned, just in front
        // of the region, where they actually cover it.
        // Nothing is cut while one organ is shown on its own.
        let wallPlane = isolated == nil ? focusBox.map { dissectionPlane(eye: eye, box: $0, depth: 0.5) } : nil
        let organPlane = isolated == nil ? focusBox.map { dissectionPlane(eye: eye, box: $0, depth: 0) } : nil
        if wallPlane != dissection || organPlane != organDissection {
            if LaunchOptions.perf, let wallPlane, let box = focusBox {
                PerfLog.mark("dissection \(wallPlane.mode) reversed=\(wallPlane.reversed) at=\(wallPlane.at ?? -1) box=\(box.lo)…\(box.hi)")
            }
            dissection = wallPlane
            organDissection = organPlane
            for n in orderedNodes where n.dissected { refresh(n) }
        }
        var coverRays: [(origin: Vec3, direction: Vec3, length: Float)] = []

        // Rays toward the affected region decide which unrelated organs in front of it get sectioned.
        var rays: [(origin: Vec3, direction: Vec3, length: Float)] = []
        func aim(at target: Vec3, radius: Float) {
            let toTarget = target - eye
            let depth = simd_length(toTarget)
            guard depth > 1e-3 else { return }
            let axis = toTarget / depth
            let right = simd_normalize(simd_cross(axis, Vec3(0, 1, 0)) + Vec3(1e-5, 0, 0))
            let up = simd_cross(right, axis)
            var offsets: [Vec3] = [.zero]
            for k in 0..<6 {
                let a = Float(k) / 6 * 2 * .pi
                offsets.append((right * cos(a) + up * sin(a)) * 0.6)
            }
            for o in offsets {
                let d = target + o * radius - eye
                let length = simd_length(d)
                rays.append((eye, d / max(length, 1e-4), length))
            }
        }
        if let box = focusBox {
            // Dense enough that a thin vessel in front of the region can't slip between the rays.
            let radius = min(simd_length(box.size) * 0.35, 0.12)
            for ring: Float in [0.33, 0.66, 1.0] {
                aim(at: box.center + Vec3(0, 0, 0), radius: radius * ring)
            }
            coverRays = rays
        }
        let started = CACurrentMediaTime()
        defer {
            if LaunchOptions.perf, CACurrentMediaTime() - started > 0.004 {
                PerfLog.mark(String(format: "dissection update: %.1f ms, %d rays", (CACurrentMediaTime() - started) * 1000, rays.count))
            }
        }
        for n in orderedNodes {
            updateDetail(n, eye: eye)
            let hide = isolated == nil && n.background && n.info.bounds.distance(to: c) > r
            let removedWhole = n.dissected && Self.conduitLayers.contains(n.layer) && !n.greatVessel
                && !coverRays.isEmpty && covers(n, rays: coverRays)
            if removedWhole != n.removedWhole { n.removedWhole = removedWhole }
            if n.dissected && n.layer == .organs {
                let sectioned = !coverRays.isEmpty && covers(n, rays: coverRays)
                if sectioned != n.sectioned {
                    n.sectioned = sectioned
                    refresh(n)
                }
            }
            // Affected organs always stay solid: making one see-through to show another (lungs over the
            // heart) showed everything behind it as well and read as organs inside each other.
            n.culled = hide
            let visible = shown(n)
            if n.entity.isEnabled != visible { n.entity.isEnabled = visible }
        }
    }

    /// Shows the full-resolution mesh of a structure when it matters or is large on screen, the lighter
    /// one otherwise (with some hysteresis so parts don't flicker between the two while the camera moves).
    private func updateDetail(_ n: Node, eye: Vec3) {
        guard let hi = n.hiMesh, let lo = n.loMesh else { return }
        let b = n.info.bounds
        let onScreen = simd_length(b.size) / max(simd_distance(eye, b.center), 0.02)
        let important = n.involved || emphasised.contains(n.id) || n.id == selectedID || motionInvolved.contains(n.id)
        let threshold: Float = n.detailed == true ? 0.11 : 0.14
        let want = important || onScreen > threshold
        guard want != n.detailed else { return }
        n.detailed = want
        for m in n.models {
            guard var mc = m.components[ModelComponent.self] else { continue }
            mc.mesh = want ? hi : lo
            m.components.set(mc)
        }
    }

    /// Whether a structure lies between the eye and the target along any of the rays (body space).
    /// The box test is confirmed against the structure's coarse shape once that is built.
    private func covers(_ n: Node, rays: [(origin: Vec3, direction: Vec3, length: Float)]) -> Bool {
        let b = n.info.bounds
        var boxHits: [Int] = []
        for (i, ray) in rays.enumerated() {
            let inv = 1 / ray.direction
            let t0 = (b.lo - ray.origin) * inv, t1 = (b.hi - ray.origin) * inv
            let tNear = max(simd_reduce_max(simd_min(t0, t1)), 0), tFar = simd_reduce_min(simd_max(t0, t1))
            if tFar >= tNear && tNear < ray.length { boxHits.append(i) }
        }
        guard !boxHits.isEmpty else { return false }
        let grids = n.models.compactMap { m in occupancy[m.id].map { (m, $0) } }
        guard grids.count == n.models.count else { return true }
        for i in boxHits {
            let ray = rays[i]
            let originW = ray.origin * heightScale
            for (model, grid) in grids {
                let o = model.convert(position: originW, from: nil)
                let d = model.convert(position: originW + ray.direction, from: nil) - o
                // t is in units of the (world) direction, so the limit scales with the body.
                if grid.hit(origin: o, direction: d, maxT: ray.length * heightScale) { return true }
            }
        }
        return false
    }

    /// Layer opacity and focus-mode state, set per structure and only where it changed.
    private func applyOpacities() {
        // The cutaway only needs recomputing when what is in focus changes (not on every severity step).
        defer {
            let signature = focusMode && involvedCount > 0
                ? orderedNodes.lazy.filter { $0.involved || self.motionInvolved.contains($0.id) }.map(\.id).joined(separator: ",")
                : ""
            if signature != focusSignature || orderedNodes.count != focusNodeCount {
                focusSignature = signature
                focusNodeCount = orderedNodes.count
                PerfLog.measure("dissection") { updateCulling(force: true) }
            }
        }
        let fading = focusMode && involvedCount > 0
        // The rest of the affected organ (e.g. the other lung lobes) stays as clear context.
        let contextTissues = Set(orderedNodes.filter(\.involved).map(\.tissue)).subtracting([.artery, .vein, .bone, .muscle])
        var box: Bounds?
        for n in orderedNodes {
            let focused = n.involved || motionInvolved.contains(n.id)
            if fading && focused && n.layer != .skin {
                box = box.map { $0.union(n.info.bounds) } ?? n.info.bounds
            }
            let quiet = fading && !focused && n.layer != .scan && n.layer != .skin
            n.background = quiet && !contextTissues.contains(n.tissue)
            n.context = quiet && contextTissues.contains(n.tissue)
            let dissected = n.background || (fading && n.layer == .skin)
            if dissected != n.dissected {
                n.dissected = dissected
                refresh(n)
            }
            // Unrelated anatomy is drawn solid but subdued so the pathology stands out.
            if n.look.dim != n.background {
                n.look.dim = n.background
                refresh(n)
            }
            applyOpacity(n)
        }
        focusBox = box
    }

    private func applyOpacity(_ n: Node) {
        var o = (layerSettings[n.layer] ?? n.layer.defaultSetting).opacity
        if focusMode && involvedCount > 0 && n.layer == .skin { o *= 0.45 }
        if n.thinned { o *= 0.3 }
        guard abs(o - n.opacity) > 0.001 else { return }
        n.opacity = o
        if LaunchOptions.xNoTransparency, n.layer != .skin { o = 1 }
        if o < 0.995 {
            n.entity.components.set(OpacityComponent(opacity: o))
        } else {
            n.entity.components.remove(OpacityComponent.self)
        }
    }

    /// Inside view: walls are drawn from both sides, so with the camera inside an organ (a heart chamber,
    /// the skull, a bronchus) its inner surface is seen instead of nothing.
    func setInsideView(_ on: Bool) {
        guard globals.twoSided != on else { return }
        globals.twoSided = on
        refreshMaterials()
    }

    func view(from side: ViewSide) {
        camera.view(from: side)
    }

    func setMRIMode(_ on: Bool) {
        guard globals.mri != on else { return }
        globals.mri = on
        arView?.environment.background = .color(on ? .black : Theme.sceneBackground)
        refreshMaterials()
    }

    /// Open view: cuts the body through what the camera is looking at, removing the half facing the
    /// camera, so the organ is seen from inside with its chambers, walls and the flow within.
    func openViewPlane() -> ClipPlane {
        let t = camera.target / heightScale
        var clip = ClipPlane()
        if camera.pitch > 0.9 {
            clip.mode = .axial
            clip.at = t.y
        } else if abs(cos(camera.yaw)) >= abs(sin(camera.yaw)) {
            clip.mode = .coronal
            clip.reversed = cos(camera.yaw) < 0
            clip.at = t.z
        } else {
            clip.mode = .sagittal
            clip.reversed = sin(camera.yaw) > 0
            clip.at = t.x
        }
        return clip
    }

    func setClip(_ clip: ClipPlane) {
        guard globals.clip != clip else { return }
        globals.clip = clip
        refreshMaterials()
    }

    // MARK: Patient scan

    private var scanNodes: [Node] = []
    private var scanAlignment = Vec3.zero
    /// Manual correction added to the automatic scan alignment (metres, body space).
    var scanOffset = Vec3.zero { didSet { layerRoots[.scan]?.position = scanAlignment + scanOffset } }
    var hasScan: Bool { !scanNodes.isEmpty }

    /// Adds on-device reconstructed surfaces (already in body coordinates) and aligns them.
    func setScan(meshes: [ScanMesh], regionHint: String) {
        clearScan()
        guard let root = layerRoots[.scan] else { return }
        for (i, m) in meshes.enumerated() where !m.indices.isEmpty {
            var d = MeshDescriptor(name: m.name)
            d.positions = MeshBuffers.Positions(m.positions)
            d.normals = MeshBuffers.Normals(m.normals)
            d.primitives = .triangles(m.indices)
            guard let mesh = try? MeshResource.generate(from: [d]) else { continue }
            let e = ModelEntity(mesh: mesh, materials: [])
            e.name = "scan\(i)"
            root.addChild(e)
            var lo = m.positions[0], hi = m.positions[0]
            for p in m.positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            addScanNode(e, name: "Patient scan – \(m.name)", tissue: m.tissue, bounds: Bounds(lo: lo, hi: hi))
        }
        alignScan(regionHint: regionHint)
        finishScan()
    }

    /// Adds a segmented anatomy package produced by Tools/segment_scan.py (already aligned).
    func setScan(packageURL: URL) async {
        clearScan()
        guard let root = layerRoots[.scan] else { return }
        do {
            let pkg = try await Entity(contentsOf: packageURL)
            root.addChild(pkg)
            for e in descendants(of: pkg) where e.components[ModelComponent.self] != nil {
                let label = e.name.isEmpty ? (e.parent?.name ?? "structure") : e.name
                let b = e.visualBounds(relativeTo: root)
                addScanNode(e, name: "Patient – " + Self.prettyLabel(label), tissue: Self.tissue(forLabel: label),
                            bounds: Bounds(lo: b.min, hi: b.max))
            }
        } catch {
            loadError = "Could not open the segmented scan: \(error.localizedDescription)"
        }
        scanAlignment = .zero
        finishScan()
    }

    func clearScan() {
        for n in scanNodes {
            for m in n.models { pickCache[m.id] = nil; occupancy[m.id] = nil }
            nodes[n.id] = nil
        }
        orderedNodes.removeAll { $0.id.hasPrefix("scan") }
        scanNodes.removeAll()
        matchCache.removeAll()
        vertexCache = vertexCache.filter { !$0.key.hasPrefix("scan") }
        layerRoots[.scan]?.children.removeAll()
    }

    private func addScanNode(_ e: Entity, name: String, tissue: Tissue, bounds: Bounds) {
        let id = "scan\(scanNodes.count)"
        let info = AnatomyManifest.Structure(name: name, layer: AnatomyLayer.scan.rawValue, tissue: tissue.rawValue, motion: "",
                                             min: [bounds.lo.x, bounds.lo.y, bounds.lo.z], max: [bounds.hi.x, bounds.hi.y, bounds.hi.z],
                                             triangles: 0, members: [], sex: nil)
        let models = descendants(of: e).filter { $0.components[ModelComponent.self] != nil }
        let node = Node(id: id, info: info, entity: e, models: models, layer: .scan)
        nodes[id] = node
        scanNodes.append(node)
    }

    private func finishScan() {
        orderedNodes = nodes.values.sorted { $0.id < $1.id }
        pickWarmIndex = 0
        matchCache.removeAll()
        layerRoots[.scan]?.position = scanAlignment + scanOffset
        refreshMaterials()
        applyOpacities()
    }

    /// Lungs are the most reliable landmark; otherwise centre the scan on the region it covers.
    private func alignScan(regionHint: String) {
        let lungs = scanNodes.filter { $0.tissue == .lung }
        let all = scanNodes
        guard let first = all.first else { return }
        let scanBox = all.dropFirst().reduce(first.info.bounds) { $0.union($1.info.bounds) }
        if let l0 = lungs.first,
           case let scanLungs = lungs.dropFirst().reduce(l0.info.bounds, { $0.union($1.info.bounds) }),
           scanLungs.size.y > 0.15 {   // only when (nearly) the whole lungs were scanned
            let atlas = [union(.lungR), union(.lungL)].compactMap { $0 }
            if let a0 = atlas.first {
                let atlasLungs = atlas.dropFirst().reduce(a0) { $0.union($1) }
                scanAlignment = atlasLungs.center - scanLungs.center
                return
            }
        }
        let hint = regionHint.lowercased()
        let y: Float
        if hint.contains("head") || hint.contains("brain") || hint.contains("skull") || hint.contains("neck") { y = 1.58 }
        else if hint.contains("chest") || hint.contains("thorax") || hint.contains("lung") || hint.contains("cardiac") { y = 1.28 }
        else if hint.contains("pelvis") { y = 0.92 }
        else if hint.contains("abd") { y = 1.05 }
        else if hint.contains("knee") || hint.contains("leg") { y = 0.5 }
        else { y = 1.1 }
        scanAlignment = Vec3(0, y, 0) - scanBox.center
    }

    static func prettyLabel(_ label: String) -> String {
        let s = label.replacingOccurrences(of: "_", with: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Maps TotalSegmentator class names to tissues.
    static func tissue(forLabel label: String) -> Tissue {
        let l = label.lowercased()
        let table: [(String, Tissue)] = [
            ("lung", .lung), ("trachea", .airway), ("bronch", .airway), ("liver", .liver), ("kidney", .kidney),
            ("spleen", .spleen), ("pancreas", .pancreas), ("stomach", .stomach), ("gallbladder", .gallbladder),
            ("urinary_bladder", .bladder), ("heart", .heartMuscle), ("atrial_append", .atrium), ("aorta", .artery),
            ("artery", .artery), ("trunk", .pulmonaryArtery), ("vena_cava", .vein), ("vein", .vein), ("portal", .vein),
            ("brain", .brain), ("spinal_cord", .nerve), ("esophagus", .intestine), ("duodenum", .intestine),
            ("small_bowel", .intestine), ("colon", .intestine), ("adrenal", .gland), ("thyroid", .gland), ("prostate", .gland),
            ("vertebra", .bone), ("rib", .bone), ("sternum", .bone), ("costal_cartilage", .cartilage), ("skull", .bone),
            ("femur", .bone), ("hip", .bone), ("sacrum", .bone), ("humerus", .bone), ("scapula", .bone), ("clavicula", .bone),
            ("gluteus", .muscle), ("iliopsoas", .muscle), ("autochthon", .muscle), ("muscle", .muscle)
        ]
        return table.first { l.contains($0.0) }?.1 ?? .organ
    }

    // MARK: Structures

    var structureCount: Int { nodes.count }

    func summary(_ id: String) -> StructureSummary? {
        guard let n = nodes[id] else { return nil }
        return StructureSummary(id: n.id, name: n.info.name, layer: n.layer, tissue: n.tissue, members: n.info.members)
    }

    func search(_ query: String, limit: Int = 40) -> [StructureSummary] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        return orderedNodes
            .filter { !hiddenBySex.contains($0.id) }
            .filter { $0.info.name.localizedCaseInsensitiveContains(q) || $0.info.members.contains { $0.localizedCaseInsensitiveContains(q) } }
            .prefix(limit)
            .compactMap { summary($0.id) }
    }

    /// The structure under a screen ray (world space), found by intersecting the actual triangles
    /// of visible structures. Faded context structures are only picked when nothing solid is hit,
    /// and parts removed by the cross-section are ignored.
    func pick(origin: Vec3, direction: Vec3) -> String? {
        var best: (t: Float, id: String)?
        var bestFaded: (t: Float, id: String)?
        for n in orderedNodes where n.layer != .skin && n.opacity > 0.05 && n.entity.isEnabledInHierarchy {
            for model in n.models where model.isEnabledInHierarchy {
                guard let mesh = pickMesh(model) else { continue }
                // Ray in the model's own space; t stays comparable across structures.
                let o = model.convert(position: origin, from: nil)
                let d = model.convert(position: origin + direction, from: nil) - o
                let plane = globals.clip.mode == .off ? self.plane(for: n) : nil
                guard let t = mesh.intersect(origin: o, direction: d, accept: { !self.isClipped($0, by: plane) }) else { continue }
                if n.opacity >= 0.5 {
                    if t < (best?.t ?? .infinity) { best = (t, n.id) }
                } else if t < (bestFaded?.t ?? .infinity) {
                    bestFaded = (t, n.id)
                }
            }
        }
        return (best ?? bestFaded)?.id
    }

    /// Picks along the camera's line of sight (perf diagnostics).
    func debugPickCenter() -> String? {
        let m = camera.entity.transformMatrix(relativeTo: nil)
        let forward = -Vec3(m.columns.2.x, m.columns.2.y, m.columns.2.z)
        return pick(origin: Vec3(m.columns.3.x, m.columns.3.y, m.columns.3.z), direction: forward)
    }

    /// Whether a point (model space = body space) is removed by the cross-section or a dissection plane.
    private func isClipped(_ p: Vec3, by plane: ClipPlane? = nil) -> Bool {
        let c = plane ?? globals.clip
        let removed: Bool
        switch c.mode {
        case .off: return false
        case .axial: removed = p.y > c.position
        case .coronal: removed = p.z > c.position
        case .sagittal: removed = p.x < c.position
        }
        return c.reversed ? !removed : removed
    }

    /// Builds the tap-picking copies of the meshes a little each frame after loading (≈2 ms/frame),
    /// so the first tap doesn't stall for half a second building all of them at once.
    private var pickWarmIndex = 0
    /// Coarse shapes for the cutaway, built alongside the pick meshes.
    private var occupancy: [Entity.ID: OccupancyGrid] = [:]
    private func warmPickCache() {
        guard pickWarmIndex < orderedNodes.count else { return }
        // Copying a mesh out of RealityKit has to happen here; the coarse shapes for the dissection are
        // computed on other threads, so a frame never waits for them.
        let deadline = CACurrentMediaTime() + 0.0015
        var batch: [(Entity.ID, PickMesh)] = []
        while pickWarmIndex < orderedNodes.count, CACurrentMediaTime() < deadline {
            let n = orderedNodes[pickWarmIndex]
            pickWarmIndex += 1
            guard n.layer != .skin, !hiddenBySex.contains(n.id) else { continue }
            for model in n.models where occupancy[model.id] == nil {
                if let mesh = pickMesh(model) { batch.append((model.id, mesh)) }
            }
        }
        if !batch.isEmpty {
            pendingShapes += 1
            Task { [weak self] in
                let grids = await Task.detached(priority: .utility) {
                    batch.compactMap { id, mesh in OccupancyGrid(mesh).map { (id, $0) } }
                }.value
                do {
                    guard let self else { return }
                    for (id, grid) in grids { self.occupancy[id] = grid }
                    self.pendingShapes -= 1
                    if self.pendingShapes == 0 && self.pickWarmIndex >= self.orderedNodes.count {
                        PerfLog.mark("pick and shape cache ready")
                        // The dissection can now use exact shapes instead of boxes.
                        self.updateCulling(force: true)
                    }
                }
            }
        }
    }
    private var pendingShapes = 0

    private func pickMesh(_ model: Entity) -> PickMesh? {
        if let hit = pickCache[model.id] { return hit }
        // Always the full-resolution shape, whichever level is on screen.
        let owner = model.parent.flatMap { nodes[$0.name] } ?? nodes[model.name]
        guard let resource = owner?.shapeMesh(model) ?? model.components[ModelComponent.self]?.mesh,
              let mesh = PickMesh(resource) else { return nil }
        pickCache[model.id] = mesh
        return mesh
    }

    func select(_ id: String?) {
        if let old = selectedID, let n = nodes[old] {
            n.look.highlighted = emphasised.contains(old)
            refresh(n)
        }
        selectedID = id
        if let id, let n = nodes[id] {
            n.look.highlighted = true
            refresh(n)
            updateDetail(n, eye: camera.entity.position(relativeTo: nil) / heightScale)
        }
    }

    /// Whether a structure is drawn: not hidden by the user, the patient's sex, the view culling, an organ
    /// drawn whole in its place, or by showing a single organ.
    private func shown(_ n: Node) -> Bool {
        !n.culled && !n.removedWhole && !hiddenBySex.contains(n.id) && !userHidden.contains(n.id) && proxyOf[n.id] == nil
            && (isolated?.contains(n.id) ?? true)
    }

    // MARK: Single organ

    /// The structures shown on their own (nil: the whole body).
    private(set) var isolated: Set<String>?
    /// The organ (tissue family, e.g. "heart") when several parts are shown together.
    private(set) var isolatedOrgan: String?

    /// Shows one organ alone (all its parts: the heart with its chambers, valves and coronary vessels; a
    /// lung with its lobes), with full detail, and flies the camera to it. nil shows the whole body again.
    /// Returns the layers the organ lives in (so they can be switched on).
    @discardableResult
    func isolate(_ id: String?) -> Set<AnatomyLayer> {
        defer {
            for n in orderedNodes { n.entity.isEnabled = shown(n) }
            updateCulling(force: true)
        }
        guard let id, let picked = nodes[id] else {
            isolated = nil
            return []
        }
        let organ = proxyOf[id] ?? picked
        let family = organ.tissue.family
        let organFamilies: Set<String> = ["heart", "lung", "brain", "liver", "kidney", "stomach", "intestine"]
        var members: [Node] = [organ]
        if organFamilies.contains(family) {
            let b = organ.info.bounds
            let box = Bounds(lo: b.lo - 0.03, hi: b.hi + 0.03)
            members = orderedNodes.filter {
                proxyOf[$0.id] == nil && !hiddenBySex.contains($0.id) && $0.tissue.family == family
                    && box.distance(to: $0.info.bounds.center) == 0
            }
            if family == "heart" {
                // The heart's own vessels go with it.
                let ids = Set(members.map(\.id))
                members += orderedNodes.filter { $0.motion == .heart && !ids.contains($0.id) }
            }
        }
        isolated = Set(members.map(\.id))
        isolatedOrgan = members.count > 1 ? organ.tissue.family : nil
        if let first = members.first {
            let box = members.dropFirst().reduce(first.info.bounds) { $0.union($1.info.bounds) }
            let size = max(simd_reduce_max(box.size), 0.04)
            camera.focus(target: box.center * heightScale, distance: clampf(size * 2.4, 0.1, 2.6) * heightScale)
        }
        return Set(members.map(\.layer))
    }

    func setHidden(_ id: String, hidden: Bool) {
        guard let n = nodes[id] else { return }
        if hidden { userHidden.insert(id) } else { userHidden.remove(id) }
        n.entity.isEnabled = shown(n)
    }

    var hiddenCount: Int { userHidden.count }

    func showAllHidden() {
        let ids = userHidden
        userHidden.removeAll()
        for id in ids { if let n = nodes[id] { n.entity.isEnabled = shown(n) } }
    }

    func focus(onStructure id: String) {
        guard let n = nodes[id] else { return }
        let b = n.info.bounds
        let size = max(simd_reduce_max(b.size), 0.04)
        camera.focus(target: b.center * heightScale, distance: clampf(size * 2.6, 0.08, 2.6) * heightScale)
    }

    // MARK: Camera

    func focusPoint(_ region: FocusRegion) -> (target: Vec3, distance: Float) {
        let h = heightScale
        switch region {
        case .body: return (pt(0, 0.9, 0) * h, 2.6 * h)
        case .head: return (pt(0, 1.6, 0) * h, 0.55 * h)
        case .chest: return (pt(0, 1.27, 0) * h, 0.9 * h)
        case .heart: return (heartCenter * h, 0.36 * h)
        case .lungs: return (pt(0, 1.3, 0) * h, 0.72 * h)
        case .upperAbdomen: return (pt(-0.005, 1.15, 0.02) * h, 0.62 * h)
        case .abdomen: return (pt(0, 1.05, 0) * h, 0.8 * h)
        case .pelvis: return (pt(0, 0.92, 0.02) * h, 0.6 * h)
        case .legs: return (pt(0, 0.42, 0.02) * h, 1.3 * h)
        }
    }

    func focus(_ region: FocusRegion) {
        let f = focusPoint(region)
        camera.focus(target: f.target, distance: f.distance, frontal: true)
    }

    /// Union of the bounds of every visible structure matching `pattern` (body space).
    func bounds(matching pattern: String) -> Bounds? {
        let list = matching(pattern)
        guard let first = list.first else { return nil }
        return list.dropFirst().reduce(first.info.bounds) { $0.union($1.info.bounds) }
    }

    /// Frames a story chapter: a region or a structure, seen from a named side.
    func frame(_ cam: StoryChapter.Camera) {
        let h = heightScale
        var target: Vec3, distance: Float
        if let pattern = cam.structure, let b = bounds(matching: pattern) {
            target = b.center * h
            distance = clampf(simd_reduce_max(b.size) * 2.6, 0.3, 2.6) * h
        } else {
            let f = focusPoint(cam.focus ?? .body)
            target = f.target
            distance = f.distance
        }
        distance /= clampf(cam.zoom ?? 1, 0.3, 3)
        let (yaw, pitch): (Float, Float)
        switch cam.angle ?? "front" {
        case "left": (yaw, pitch) = (.pi / 2, 0.08)
        case "right": (yaw, pitch) = (-.pi / 2, 0.08)
        case "back": (yaw, pitch) = (.pi, 0.1)
        case "top": (yaw, pitch) = (0, 1.15)
        default: (yaw, pitch) = (0, 0.06)
        }
        camera.focus(target: target, distance: distance, yaw: yaw, pitch: pitch)
    }

    /// Emphasises the structures of the current story chapter (soft teal pulse).
    func setEmphasis(_ pattern: String?) {
        let wanted = Set((pattern.map { matching($0) } ?? []).map { proxyOf[$0.id]?.id ?? $0.id })
        for n in orderedNodes where n.look.highlighted != (wanted.contains(n.id) || n.id == selectedID) {
            n.look.highlighted = wanted.contains(n.id) || n.id == selectedID
            refresh(n)
        }
        let changed = wanted != emphasised
        emphasised = wanted
        if changed { updateCulling(force: true) }
    }
    private var emphasised: Set<String> = []

    // MARK: Story motions

    /// Starts the mechanism animations of a story chapter (replacing the previous ones).
    func setMotions(_ list: [StoryMotion]) {
        currentMotions = LaunchOptions.xNoMotion ? [] : list
        motionPlayer.clear()
        let list = currentMotions
        guard isLoaded else { return }
        var carriers: Set<String> = []
        defer { setCarriers(carriers) }
        let waveIDs = Set(list.flatMap { ($0.sequence ?? []).flatMap { matching($0).map(\.id) } })
        if waveIDs != motionInvolved {
            motionInvolved = waveIDs
            applyOpacities()
        }
        for m in list {
            switch m.type {
            case "flow":
                let (points, radii) = pathSamples(m.path ?? [])
                guard points.count > 1 else { continue }
                let kind = ParticleKind(name: m.kind)
                if kind.streams {
                    for step in m.path ?? [] {
                        if let along = step.along { carriers.formUnion(matching(along).map(\.id)) }
                    }
                    motionPlayer.addStream(path: points, radii: radii, kind: kind, pulses: m.count ?? 6, duration: m.duration ?? 3)
                } else {
                    motionPlayer.addFlow(path: points, radii: radii, kind: kind, count: m.count ?? 6,
                                         size: m.size ?? 0.004, duration: m.duration ?? 3, loop: m.loop ?? true)
                }
            case "wave":
                let steps = (m.sequence ?? []).map { Set(matching($0).map(\.id)) }.filter { !$0.isEmpty }
                motionPlayer.addWave(steps: steps, period: m.period ?? 0.6, cumulative: m.cumulative ?? false)
            case "pulse":
                guard let at = m.at, let p = point(at) else { continue }
                motionPlayer.addPulse(at: p, radius: m.radius ?? 0.04, period: m.period ?? 1.6, kind: ParticleKind(name: m.kind ?? "impulse"))
            default:
                break // "grow" is driven by the viewer model (it animates the stage).
            }
        }
    }

    /// Body-space points of a motion path; `along` steps follow the structure's centre line.
    func path(_ steps: [PathStep]) -> [Vec3] { pathSamples(steps).points }

    /// Path points plus the lumen radius at each (from the vessel/duct a run follows), so flows
    /// can be drawn at the real calibre of the vessel they travel in.
    func pathSamples(_ steps: [PathStep]) -> (points: [Vec3], radii: [Float]) {
        var out: [Vec3] = []
        var radii: [Float] = []
        for (i, step) in steps.enumerated() {
            if let along = step.along {
                var line = centerline(along)
                guard let first = line.first, let end = line.last else { continue }
                // Orientation: continue from where the path already is; otherwise head toward the next
                // step; a run on its own goes head-to-feet (`reverse`: feet-to-head).
                if let last = out.last {
                    if simd_distance(first, last) > simd_distance(end, last) { line.reverse() }
                } else if i + 1 < steps.count, let next = anchor(steps[i + 1]) {
                    if simd_distance(first, next) < simd_distance(end, next) { line.reverse() }
                } else if (first.y < end.y) != (step.reverse == true) {
                    line.reverse()
                }
                let piece = Centerline.slice(line, start: step.start ?? 0, end: step.end ?? 1)
                let r = matching(along).compactMap { tubeRadius($0) }.max() ?? 0.003
                out += piece
                radii += Array(repeating: r, count: piece.count)
            } else if let p = point(step) {
                out.append(p)
                radii.append(radii.last ?? 0.003)
            }
        }
        // Drop duplicates that would stall the travel.
        var points: [Vec3] = [], rs: [Float] = []
        for (p, r) in zip(out, radii) {
            if let last = points.last, simd_distance(last, p) < 0.001 { continue }
            points.append(p)
            rs.append(r)
        }
        return (points, rs)
    }
    private var centerlineCache: [String: [Vec3]] = [:]

    private func centerline(_ pattern: String) -> [Vec3] {
        if let hit = centerlineCache[pattern] { return hit }
        let line = Centerline.compute(matching(pattern).flatMap { vertices(of: $0) })
        if !line.isEmpty { centerlineCache[pattern] = line }
        return line
    }

    /// A representative point of a step, used to orient the run before it.
    private func anchor(_ step: PathStep) -> Vec3? {
        if step.along != nil { return step.along.flatMap { bounds(matching: $0)?.center } }
        return point(step)
    }

    private func point(_ step: PathStep) -> Vec3? {
        if let name = step.station, let station = LymphStation(rawValue: name) {
            return Self.stationPoints[station]?.first
        }
        guard let pattern = step.structure, let b = bounds(matching: pattern) else { return nil }
        let r = step.rel ?? [0.5, 0.5, 0.5]
        return b.point(rel: Vec3(r.count > 0 ? r[0] : 0.5, r.count > 1 ? r[1] : 0.5, r.count > 2 ? r[2] : 0.5))
    }

    /// Vessels and ducts whose contents are shown flowing: their wall turns see-through like glass so the
    /// flow is seen inside the lumen, where it really is.
    private var flowCarriers: Set<String> = []
    private func setCarriers(_ ids: Set<String>) {
        guard ids != flowCarriers else { return }
        let changed = ids.symmetricDifference(flowCarriers)
        flowCarriers = ids
        for id in changed {
            guard let n = nodes[id] else { continue }
            n.look.carrier = ids.contains(id)
            refresh(n)
        }
    }

    /// Structures a wave is passing over glow in signal colour.
    private func setSignal(_ ids: Set<String>) {
        guard ids != signalled else { return }
        let changed = ids.symmetricDifference(signalled)
        signalled = ids
        for id in changed {
            guard let n = nodes[id] else { continue }
            n.look.signal = ids.contains(id)
            refresh(n)
        }
    }

    /// World-space anchor for a label: the centre of the matching structures, nudged toward the camera.
    func labelAnchor(_ pattern: String) -> Vec3? {
        guard let b = bounds(matching: pattern) else { return nil }
        return b.center * heightScale
    }

    // MARK: Disease

    /// Applies a condition at a given severity, respecting any measured vitals.
    /// `anatomyOnly` shows the healthy body but keeps the condition's organs in focus (healthy comparison).
    func apply(_ disease: DiseaseTemplate, severity raw: Float, patient: Patient, anatomyOnly: Bool = false) {
        let s = clampf(raw, 0, 1)
        clearPathology()

        var hr: Float = 1, rr: Float = 1, depth: Float = 1, contract: Float = 1
        var heart: Float = 1, lung: Float = 1, circ: Float = 1
        var irregular = false
        var look = baseAppearance
        var involved: [Node] = []
        func involve(_ pattern: String) { involved.append(contentsOf: matching(pattern)) }
        if let pattern = disease.involves { involve(pattern) }

        /// Applies one effect at local severity `s` (0…1).
        func run(_ effect: DiseaseEffect, _ s: Float) {
            func scaled(_ f: Float) -> Float { 1 + (f - 1) * s }
            switch effect {
            case .staged(let from, let inner):
                guard s >= from - 0.0001 else { return }
                run(inner, clampf((s - from) / max(1 - from, 0.01), 0, 1))
            case .heartRate(let f): hr *= scaled(f)
            case .respRate(let f): rr *= scaled(f)
            case .breathingDepth(let f): depth *= scaled(f)
            case .contractility(let f): contract *= scaled(f)
            case .cardiomegaly(let f): heart *= scaled(f)
            case .hyperinflation(let f): lung *= scaled(f)
            case .circulation(let f): circ *= scaled(f)
            case .irregularRhythm: irregular = true
            case .lesion(let targets, let anchor, let kind, let radius):
                involve(targets)
                addLesion(targets: targets, anchor: anchor, kind: kind, radius: radius * (0.45 + 0.55 * s))
            case .occlusion(let vessels, let clotIn, let clotAt):
                involve(vessels)
                involve(clotIn)
                addOcclusion(vessels: vessels, clotIn: clotIn, rel: clotAt, severity: s)
            case .stenosis(let vessels, let plaques):
                involve(vessels)
                addStenosis(vessels: vessels, plaques: max(1, Int((Float(plaques) * (0.35 + 0.65 * s)).rounded())), severity: s)
            case .enlarge(let pattern, let f):
                involve(pattern)
                for n in matching(pattern) {
                    if let r = tubeRadius(n) {
                        // Vessels, ducts and nerves widen in place; varicose veins become lumpy and tortuous.
                        // Superficial and deep limb veins are 2.5–4 mm in radius; the mesh estimate can be off.
                        let radius = n.tissue == .vein ? clampf(r, 0.0025, 0.004) : r
                        n.look.inflate = (scaled(f) - 1) * radius * (n.tissue == .vein ? 1.9 : 1)
                        n.look.nodular = n.tissue == .vein && f > 1.5
                        if LaunchOptions.perf { PerfLog.mark("inflate \(n.info.name) r=\(r) amount=\(n.look.inflate)") }
                    } else {
                        if LaunchOptions.perf { PerfLog.mark("scale \(n.info.name)") }
                        deform(n, scale: Vec3(repeating: scaled(f)))
                    }
                }
            case .aneurysm(let pattern, let f):
                involve(pattern)
                for n in matching(pattern) {
                    let r = tubeRadius(n) ?? simd_reduce_min(n.info.bounds.size) * 0.5
                    let b = n.info.bounds
                    n.look.inflate = (scaled(f) - 1) * r
                    // A fusiform bulge in the lower part of a long vertical vessel (e.g. infrarenal aorta),
                    // the whole of a short one.
                    n.look.inflateY = b.size.y > 0.12 ? b.lo.y + b.size.y * 0.35 : 0
                    n.look.glow = true
                }
            case .bullae(let count):
                involve("lobe of (right|left) lung$")
                addBullae(count: max(3, Int(Float(count) * (0.4 + 0.6 * s))), severity: s)
            case .mass(let pattern, let rel, let radius, let tissue, let count, let onSurface, let spread):
                involve(pattern)
                let n = count > 1 ? max(1, Int((Float(count) * (0.4 + 0.6 * s)).rounded())) : 1
                addMasses(in: pattern, rel: rel, radius: radius * (0.45 + 0.55 * s), tissue: tissue, count: n,
                          onSurface: onSurface, spread: spread)
            case .shrink(let pattern, let factor, let toward):
                involve(pattern)
                let list = matching(pattern)
                guard let first = list.first else { return }
                let box = list.dropFirst().reduce(first.info.bounds) { $0.union($1.info.bounds) }
                let center = box.point(rel: toward)
                for n in list {
                    deform(n, scale: Vec3(repeating: scaled(factor)))
                    n.deformCenter = center
                }
            case .glow(let pattern):
                involve(pattern)
                for n in matching(pattern) { n.look.glow = true }
            case .jaundice(let f):
                look.jaundice = max(look.jaundice, f * s)
            case .cyanosis(let f):
                look.cyanosis = max(look.cyanosis, f * s)
            case .pallor(let f):
                look.pallor = max(look.pallor, f * s)
            case .ascites(let f):
                look.ascites = max(look.ascites, f * s)
                addAscites(amount: f * s)
            case .legEdema(let left, let right):
                look.edemaLeft = max(look.edemaLeft, left * s)
                look.edemaRight = max(look.edemaRight, right * s)
            case .tumor(let pattern, let rel, let radius, let style):
                involve(pattern)
                addTumor(in: pattern, rel: rel, radius: radius * (0.35 + 0.65 * s), style: style, seed: 1)
            case .lymphNodes(let stations, let size):
                addLymphNodes(stations, size: size * (0.6 + 0.4 * s))
            case .metastases(let sites, let count, let size):
                for site in sites {
                    involved.append(contentsOf: addMetastases(site, count: max(1, Int((Float(count) * (0.4 + 0.6 * s)).rounded())),
                                                              size: size * (0.6 + 0.4 * s)))
                }
            }
        }
        if !anatomyOnly {
            for effect in disease.effects { run(effect, s) }
        }
        appearance = look
        for n in orderedNodes { n.involved = false }
        for n in involved { n.involved = true }
        // Whatever happened to a subdivision shows on the whole organ.
        for (partID, whole) in proxyOf {
            guard let part = nodes[partID] else { continue }
            if part.involved && !whole.involved { whole.involved = true; involved.append(whole) }
            if whole.look.lesion == nil, let lesion = part.look.lesion { whole.look.lesion = lesion }
            whole.look.glass = whole.look.glass || part.look.glass
            whole.look.glow = whole.look.glow || part.look.glow
            whole.look.occluded = whole.look.occluded || part.look.occluded
            if part.deformScale != Vec3(repeating: 1), whole.deformScale == Vec3(repeating: 1) {
                deform(whole, scale: part.deformScale)
                whole.deformCenter = part.deformCenter
            }
        }
        involvedCount = involved.count
        for n in orderedNodes where n.tissue == .eye { n.look.jaundice = look.jaundice }

        var p = PhysiologyParams()
        // Measured vitals always win over the template's estimate.
        p.heartRate = Float(patient.heartRate ?? patient.baselineHeartRate * Double(hr))
        p.respRate = Float(patient.respiratoryRate ?? patient.baselineRespRate * Double(rr))
        p.contractility = contract
        p.heartScale = heart
        p.irregular = irregular
        p.breathingDepth = depth
        p.lungScale = lung
        p.circulation = circ
        physiology.params = p

        for n in deformed where n.motion == .still { place(n, sm: Vec3(repeating: 1), cm: .zero, extra: .zero) }
        refreshMaterials()
        applyOpacities()
    }

    private func matching(_ pattern: String) -> [Node] {
        if let hit = matchCache[pattern] { return hit }
        func hit(_ s: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        var found = orderedNodes.filter { !hiddenBySex.contains($0.id) && hit($0.info.name) }
        if found.isEmpty {
            // A group ("Brainstem", "Carpal bones") or a part merged into a larger structure names those
            // structures, so condition files stay valid when the anatomy is rebuilt at another resolution.
            found = orderedNodes.filter {
                !hiddenBySex.contains($0.id) && (($0.info.groups ?? []).contains(where: hit) || $0.info.members.contains(where: hit))
            }
        }
        matchCache[pattern] = found
        return found
    }

    private func clearPathology() {
        for (e, _) in overlays { e.removeFromParent() }
        overlays.removeAll()
        for n in deformed {
            n.deformScale = Vec3(repeating: 1)
            n.entity.position = n.restPosition
            n.entity.scale = Vec3(repeating: 1)
        }
        deformed.removeAll()
        for n in orderedNodes {
            let kept = n.look
            n.look = Look()
            n.look.highlighted = kept.highlighted
            n.look.signal = kept.signal
            n.look.dim = kept.dim
            n.look.carrier = flowCarriers.contains(n.id)
        }
    }

    /// Mean wall distance from the centre line for elongated structures (vessels, ducts, nerves);
    /// nil for compact organs, which are scaled instead.
    private func tubeRadius(_ n: Node) -> Float? {
        if let hit = tubeRadiusCache[n.id] { return hit }
        if compactNodes.contains(n.id) { return nil }
        let size = n.info.bounds.size
        let dims = [size.x, size.y, size.z].sorted()
        var result: Float?
        if dims[2] > dims[1] * 2.2 || [Tissue.artery, .vein, .coronary, .pulmonaryArtery, .pulmonaryVein, .nerve].contains(n.tissue) {
            let verts = vertices(of: n)
            let line = Centerline.compute(verts)
            if line.count > 1 {
                // Median distance from the wall to the centre line (segments, not just its points), so a few
                // stray vertices at branch points don't inflate the calibre.
                let stride = max(1, verts.count / 400)
                var distances: [Float] = []
                for i in Swift.stride(from: 0, to: verts.count, by: stride) {
                    let v = verts[i]
                    var best = Float.infinity
                    for j in 0..<(line.count - 1) {
                        let a = line[j], ab = line[j + 1] - a
                        let t = clampf(simd_dot(v - a, ab) / max(simd_length_squared(ab), 1e-12), 0, 1)
                        best = min(best, simd_distance(v, a + ab * t))
                    }
                    distances.append(best)
                }
                distances.sort()
                let median = distances[distances.count / 2]
                // Upper bounds from real calibres: coronary ≈ 2 mm, the aorta ≈ 15 mm.
                let cap: Float = n.tissue == .coronary ? 0.0025 : (n.tissue == .nerve ? 0.006 : 0.016)
                result = clampf(median, 0.0008, cap)
            }
        }
        if let result { tubeRadiusCache[n.id] = result } else { compactNodes.insert(n.id) }
        return result
    }
    private var tubeRadiusCache: [String: Float] = [:]
    private var compactNodes: Set<String> = []

    private func deform(_ n: Node, scale: Vec3) {
        n.deformScale = scale
        n.deformCenter = n.info.bounds.center
        if !deformed.contains(where: { $0 === n }) { deformed.append(n) }
    }

    private func vertices(of n: Node) -> [Vec3] {
        if let hit = vertexCache[n.id] { return hit }
        var out: [Vec3] = []
        for model in n.models {
            guard let mesh = n.shapeMesh(model) else { continue }
            for m in mesh.contents.models {
                for part in m.parts {
                    out.append(contentsOf: part.positions.elements)
                }
            }
        }
        vertexCache[n.id] = out
        return out
    }

    private func resolve(_ anchor: LesionAnchor) -> Vec3? {
        switch anchor {
        case .point(let pattern, let rel):
            return matching(pattern).first?.info.bounds.point(rel: rel)
        case .vesselTerritory(let pattern, let fraction):
            let verts = matching(pattern).flatMap { vertices(of: $0) }
            guard let minY = verts.map(\.y).min(), let maxY = verts.map(\.y).max() else { return nil }
            let cut = minY + (maxY - minY) * fraction
            let distal = verts.filter { $0.y <= cut }
            guard !distal.isEmpty else { return nil }
            return distal.reduce(Vec3.zero, +) / Float(distal.count)
        }
    }

    private func addLesion(targets: String, anchor: LesionAnchor, kind: LesionKind, radius: Float) {
        guard let center = resolve(anchor) else { return }
        for n in matching(targets) where n.info.bounds.distance(to: center) < radius {
            n.look.lesion = Look.Lesion(center: center, radius: radius, kind: kind)
        }
    }

    private func addOcclusion(vessels: String, clotIn: String, rel: Vec3, severity s: Float) {
        for n in matching(vessels) { n.look.occluded = true }
        guard let vessel = matching(clotIn).first else { return }
        let target = vessel.info.bounds.point(rel: rel)
        let verts = vertices(of: vessel)
        guard let nearest = verts.min(by: { simd_distance_squared($0, target) < simd_distance_squared($1, target) }) else { return }
        let r: Float = 0.0035 + 0.002 * s
        addOverlay(.clot, at: nearest, radii: Vec3(r, r * 1.5, r), parent: vessel.entity)
    }

    private func addStenosis(vessels: String, plaques: Int, severity s: Float) {
        let list = matching(vessels)
        for n in list { n.look.flowFactor = 1 - 0.6 * s }
        let candidates = list.flatMap { n in vertices(of: n).map { (n, $0) } }
        guard !candidates.isEmpty else { return }
        for i in 0..<plaques {
            let f = (Float(i) * 0.618_034 + 0.13).truncatingRemainder(dividingBy: 1)
            let (node, v) = candidates[min(candidates.count - 1, Int(f * Float(candidates.count)))]
            let r: Float = 0.0018 + 0.0016 * s
            addOverlay(.plaque, at: v, radii: Vec3(r * 1.3, r * 1.8, r * 1.3), parent: node.entity)
        }
    }

    private func addBullae(count: Int, severity s: Float) {
        let lobes = matching("^Superior lobe of (right|left) lung$")
        guard !lobes.isEmpty else { return }
        for i in 0..<count {
            let lobe = lobes[i % lobes.count]
            let fi = Float(i)
            let rel = Vec3(0.3 + 0.4 * (fi * 0.618_034).truncatingRemainder(dividingBy: 1),
                           0.55 + 0.4 * (fi * 0.414_214).truncatingRemainder(dividingBy: 1),
                           0.3 + 0.4 * (fi * 0.732_051).truncatingRemainder(dividingBy: 1))
            let r: Float = 0.006 + 0.007 * s
            addOverlay(.bulla, at: lobe.info.bounds.point(rel: rel), radii: Vec3(repeating: r), parent: lobe.entity)
        }
    }

    /// A 3D tumour inside the first structure matching `pattern`; the host becomes glass-like.
    @discardableResult
    private func addTumor(in pattern: String, rel: Vec3, radius: Float, style: TumorStyle, seed: Int,
                          glassHost: Bool = true) -> Node? {
        guard let host = matching(pattern).first else { return nil }
        let p = host.info.bounds.point(rel: rel)
        addOverlay(.tumor, at: p, radii: Vec3(repeating: radius), parent: host.entity, mesh: LesionMesh.mesh(style, seed: seed))
        if glassHost && host.layer != .skeleton { host.look.glass = true }
        return host
    }

    /// Body-space positions of the lymph-node stations (2–3 nodes each).
    private static let stationPoints: [LymphStation: [Vec3]] = [
        .neckRight: [Vec3(-0.036, 1.505, 0.018), Vec3(-0.04, 1.485, 0.012)],
        .neckLeft: [Vec3(0.036, 1.505, 0.018), Vec3(0.04, 1.485, 0.012)],
        .supraclavicularRight: [Vec3(-0.052, 1.44, 0.012), Vec3(-0.064, 1.437, 0.004)],
        .supraclavicularLeft: [Vec3(0.052, 1.44, 0.012), Vec3(0.064, 1.437, 0.004)],
        .axillaryRight: [Vec3(-0.15, 1.315, 0.012), Vec3(-0.142, 1.298, -0.004), Vec3(-0.158, 1.33, 0.0)],
        .axillaryLeft: [Vec3(0.15, 1.315, 0.012), Vec3(0.142, 1.298, -0.004), Vec3(0.158, 1.33, 0.0)],
        .paratracheal: [Vec3(-0.018, 1.405, 0.0), Vec3(-0.02, 1.385, -0.004)],
        .subcarinal: [Vec3(0.008, 1.335, -0.018), Vec3(0.0, 1.327, -0.012)],
        .hilarRight: [Vec3(-0.045, 1.338, -0.008), Vec3(-0.05, 1.325, -0.016)],
        .hilarLeft: [Vec3(0.058, 1.332, -0.012), Vec3(0.063, 1.32, -0.02)],
        .paraAortic: [Vec3(-0.018, 1.07, 0.004), Vec3(0.03, 1.06, 0.002), Vec3(-0.016, 1.03, 0.006)],
        .mesenteric: [Vec3(0.0, 1.03, 0.06), Vec3(0.018, 1.01, 0.055), Vec3(-0.015, 1.045, 0.058)],
        .portaHepatis: [Vec3(-0.022, 1.152, 0.03), Vec3(-0.012, 1.145, 0.036)],
        .iliacRight: [Vec3(-0.048, 0.955, 0.012), Vec3(-0.055, 0.935, 0.016)],
        .iliacLeft: [Vec3(0.048, 0.955, 0.012), Vec3(0.055, 0.935, 0.016)],
        .inguinalRight: [Vec3(-0.075, 0.862, 0.072), Vec3(-0.085, 0.85, 0.066)],
        .inguinalLeft: [Vec3(0.075, 0.862, 0.072), Vec3(0.085, 0.85, 0.066)]
    ]

    private func addLymphNodes(_ stations: [LymphStation], size: Float) {
        for (i, station) in stations.enumerated() {
            for (j, p) in (Self.stationPoints[station] ?? []).enumerated() {
                let k = 0.8 + 0.3 * abs(sin(Float(i * 7 + j) * 1.7))
                addOverlay(.lymphNode, at: p, radii: Vec3(size * k, size * k * 0.75, size * k * 0.85), parent: pathologyRoot,
                           mesh: LesionMesh.mesh(.smooth, seed: i * 5 + j))
            }
        }
    }

    /// Secondary deposits; returns the host structures.
    private func addMetastases(_ site: MetastasisSite, count: Int, size: Float) -> [Node] {
        let pattern: String
        switch site {
        case .liver: pattern = "segment of liver"
        case .lung: pattern = "lobe of (right|left) lung$"
        case .bone: pattern = "^Vertebra (T|L)\\d+$|^Hip bone|^Femur"
        case .brain: pattern = "^(Frontal|Parietal|Occipital|Temporal) lobe$"
        case .adrenal: pattern = "^Suprarenal gland"
        case .peritoneum: pattern = "^Mesocolon$|^Transverse colon$|^Jejunum$"
        }
        let hosts = matching(pattern)
        guard !hosts.isEmpty else { return [] }
        var used: [Node] = []
        for i in 0..<count {
            let fi = Float(i + 1)
            let host = hosts[(i * 7 + 3) % hosts.count]
            let rel = Vec3(0.25 + 0.5 * (fi * 0.618_034).truncatingRemainder(dividingBy: 1),
                           0.25 + 0.5 * (fi * 0.414_214).truncatingRemainder(dividingBy: 1),
                           site == .bone ? 0.8 : 0.3 + 0.4 * (fi * 0.732_051).truncatingRemainder(dividingBy: 1))
            let r = size * (0.7 + 0.5 * abs(sin(fi * 2.1)))
            addOverlay(.tumor, at: host.info.bounds.point(rel: rel), radii: Vec3(repeating: r), parent: host.entity,
                       mesh: LesionMesh.mesh(site == .peritoneum ? .smooth : .lobulated, seed: 20 + i))
            if site != .bone { host.look.glass = true }
            used.append(host)
        }
        return used
    }

    /// Free fluid in the peritoneal cavity, pooling in the dependent abdomen around the bowel.
    private func addAscites(amount: Float) {
        guard amount > 0.05, let root = layerRoots[.organs] else { return }
        // Upright patient: fluid pools in the lower abdomen and pelvis, behind and around the bowel.
        let r = Vec3(0.12, 0.065, 0.07) * (0.7 + 0.4 * amount)
        addOverlay(.ascites, at: Vec3(0, 0.92 + r.y * 0.4, 0.0), radii: r, parent: root)
    }

    private func addMasses(in pattern: String, rel: Vec3, radius: Float, tissue: Tissue, count: Int, onSurface: Bool, spread: Float) {
        guard let node = matching(pattern).first(where: { !hiddenBySex.contains($0.id) }) else { return }
        let b = node.info.bounds
        let verts = onSurface ? vertices(of: node) : []
        for i in 0..<max(1, count) {
            let fi = Float(i)
            // Spread multiple masses around the requested point.
            let jitter = count > 1
                ? Vec3(sin(fi * 2.4), cos(fi * 1.7), sin(fi * 3.1 + 1)) * spread : .zero
            var p = b.point(rel: simd_clamp(rel + jitter, Vec3(repeating: 0.05), Vec3(repeating: 0.95)))
            if onSurface, let nearest = verts.min(by: { simd_distance_squared($0, p) < simd_distance_squared($1, p) }) {
                p = nearest
            }
            let r = radius * (count > 1 ? (0.6 + 0.4 * abs(sin(fi * 1.3 + 0.5))) : 1)
            addOverlay(tissue, at: p, radii: Vec3(r, r * 0.9, r), parent: node.entity)
        }
    }

    private func addOverlay(_ tissue: Tissue, at position: Vec3, radii: Vec3, parent requested: Entity, mesh: MeshResource = MeshFactory.unitSphere) {
        // A lesion placed in an invisible subdivision (a liver segment) belongs to the whole organ.
        let parent = proxyOf[requested.name]?.entity ?? requested
        let e = ModelEntity(mesh: mesh, materials: [])
        e.name = tissue.title
        e.position = position
        e.scale = radii
        parent.addChild(e)
        overlays.append((e, tissue))
    }

    // MARK: Materials

    private func currentGlobals() -> MaterialGlobals {
        var g = globals
        let p = physiology.params
        // Quantised so small heart-rate changes don't rebuild every vessel material.
        g.wavesPerSecond = paused ? 0 : (p.heartRate / 60 * speed * p.circulation * 20).rounded() / 20
        return g
    }

    /// Reassigns materials only on structures whose visual state changed.
    func refreshMaterials() {
        guard isLoaded else { return }
        let g = currentGlobals()
        materialStats = (0, 0, 0)
        for n in orderedNodes { refresh(n, globals: g) }
        if LaunchOptions.perf, materialStats.changed > 0 {
            PerfLog.mark(String(format: "materials: %d changed, lookup %.1f ms, assign %.1f ms, library %d",
                                materialStats.changed, materialStats.lookup * 1000, materialStats.assign * 1000,
                                MaterialLibrary.cachedCount))
        }
        for (e, tissue) in overlays {
            // Lesions look like the real thing (no glowing blobs); the story's teal emphasis points them out.
            let look = Look()
            let key = MaterialKey(tissue: tissue, look: look, globals: g, appearance: nil)
            setMaterial(MaterialLibrary.material(for: key), on: [e])
        }
    }

    private func refresh(_ n: Node, globals g: MaterialGlobals? = nil) {
        let g = g ?? currentGlobals()
        var look = n.look
        // Pulse waves only matter on vessels; keep other keys independent of the heart rate.
        var globals = g
        if globals.clip.mode == .off, let cut = plane(for: n) { globals.clip = cut }
        if n.tissue.flow == .none && n.tissue.family != "heart" { globals.wavesPerSecond = 0 }
        if look.lesion != nil { globals.wavesPerSecond = 0 }
        if n.tissue != .eye { look.jaundice = 0 }
        let key = MaterialKey(tissue: n.tissue, look: look, globals: globals,
                              appearance: n.layer == .skin ? appearance : nil)
        guard key != n.materialKey else { return }
        n.materialKey = key
        guard LaunchOptions.perf else {
            setMaterial(MaterialLibrary.material(for: key), on: n.models)
            return
        }
        let t0 = CACurrentMediaTime()
        let material = MaterialLibrary.material(for: key)
        let t1 = CACurrentMediaTime()
        setMaterial(material, on: n.models)
        materialStats.changed += 1
        materialStats.lookup += t1 - t0
        materialStats.assign += CACurrentMediaTime() - t1
    }
    private var materialStats: (changed: Int, lookup: Double, assign: Double) = (0, 0, 0)

    private func setMaterial(_ material: RealityKit.Material, on entities: [Entity]) {
        for e in entities {
            guard var mc = e.components[ModelComponent.self] else { continue }
            mc.materials = Array(repeating: material, count: max(1, mc.materials.count))
            e.components.set(mc)
        }
    }

    // MARK: Frame loop

    private func tick(_ rawDT: Float) {
        frames.add(rawDT)
        frameCount += 1
        if frameCount % 2 == 0 { onFrame?() }
        let realDT = clampf(rawDT, 0, 0.1)
        if LaunchOptions.orbit && isLoaded { camera.orbit(dx: -realDT * 40, dy: 0) }
        camera.update(realDT)
        let dt = paused ? 0 : realDT * speed
        elapsed += dt
        physiology.advance(dt)
        guard isLoaded else { return }
        motionPlayer.update(dt)
        if frameCount % 12 == 0 { updateCulling() }
        warmPickCache()

        let p = physiology.params
        let c = physiology.contraction
        let insp = p.breathingDepth * physiology.breath

        // Systole: the ventricles shorten from base to apex (~10 %) and squeeze inward (~6 %), with the apex
        // almost still, as seen on echocardiography; the atria ride down with the valve plane, then contract
        // themselves at the end of diastole.
        let squeeze = p.contractility * c
        let heartS = Vec3(1 - 0.06 * squeeze, 1 - 0.10 * squeeze, 1 - 0.06 * squeeze) * p.heartScale
        let valvePlaneDrop = Vec3(0, -0.10 * squeeze * max(atriaCenter.y - heartApex.y, 0.05) * 0.8, 0)
        let atrialK: Float = p.irregular
            ? 1 + 0.035 * sin(elapsed * 47) * sin(elapsed * 13 + 0.7)
            : 1 - 0.1 * physiology.atrialContraction
        // One coupled movement, as in a real chest: the diaphragm descends (≈1.5 cm in quiet breathing, more
        // when the lungs are hyperinflated), the lung bases follow it exactly, the ribs swing out and
        // forward by as much as the lung surface under them, and everything below the diaphragm is pushed
        // down with it, so no organ passes into another.
        let hyper = max(p.lungScale - 1, 0)
        let drop = 0.015 * insp + lungHeight * hyper * 0.6
        let lateral = 1 + 0.02 * insp + hyper * 0.5
        let lungS = Vec3(lateral, 1 + drop / max(lungHeight, 0.05), 1 + 0.03 * insp + hyper * 0.5)
        let chestS = Vec3(1 + 0.02 * insp + hyper * 0.5, 1, 1 + 0.03 * insp + hyper * 0.5)
        let chestSkinS = Vec3(1 + 0.012 * insp + hyper * 0.4, 1, 1 + 0.02 * insp + hyper * 0.4)
        let one = Vec3(repeating: 1)
        let down = Vec3(0, -drop, 0)
        // The heart rests on the central tendon, which moves about half as far.
        let heartDrop = down * 0.45

        for n in animated {
            switch n.motion {
            case .heart:
                place(n, sm: heartS, cm: heartApex, extra: heartDrop)
            case .atria:
                n.deformCenter = atriaCenter
                n.deformScale = Vec3(repeating: atrialK)
                place(n, sm: Vec3(repeating: p.heartScale), cm: heartCenter, extra: heartDrop + valvePlaneDrop)
            case .lungR:
                place(n, sm: lungS, cm: lungAnchorR, extra: .zero)
            case .lungL:
                place(n, sm: lungS, cm: lungAnchorL, extra: .zero)
            case .chest:
                place(n, sm: chestS, cm: chestAnchor, extra: .zero)
            case .chestSkin:
                place(n, sm: chestSkinS, cm: chestAnchor, extra: .zero)
            case .diaphragm:
                place(n, sm: one, cm: .zero, extra: down)
            case .still:
                break
            }
        }
        for (n, w) in abdominal where !LaunchOptions.xNoAbdomen {
            // Keeps any disease deformation (enlarged spleen…) and adds the push of the diaphragm.
            place(n, sm: one, cm: .zero, extra: down * w)
        }
    }

    /// Positions a node: first its own deformation (scale `deformScale` about
    /// `deformCenter`), then the motion scale `sm` about `cm`, then a translation.
    private func place(_ n: Node, sm: Vec3, cm: Vec3, extra: Vec3) {
        let sd = n.deformScale
        let cd = n.deformCenter
        let s = sm * sd
        n.entity.position = n.restPosition + cm + sm * (cd - cm) - s * cd + extra
        n.entity.scale = s
    }

    private func addLights() {
        let key = DirectionalLight()
        key.light.intensity = 1900
        key.look(at: .zero, from: pt(1.2, 2.4, 2.2), relativeTo: nil)
        anchor.addChild(key)

        if LaunchOptions.xTwoLights {
            key.light.intensity = 3600
            let rim = DirectionalLight()
            rim.light.intensity = 1600
            rim.look(at: .zero, from: pt(-1.2, 1.2, -2.0), relativeTo: nil)
            anchor.addChild(rim)
            return
        }
        let fill = DirectionalLight()
        fill.light.intensity = 500
        fill.look(at: .zero, from: pt(-2, 0.8, 1.4), relativeTo: nil)
        anchor.addChild(fill)

        let rim = DirectionalLight()
        rim.light.intensity = 1100
        rim.look(at: .zero, from: pt(0, 1.5, -2.5), relativeTo: nil)
        anchor.addChild(rim)

        let under = DirectionalLight()
        under.light.intensity = 250
        under.look(at: .zero, from: pt(0.3, -2, 1), relativeTo: nil)
        anchor.addChild(under)
    }
}
