import Foundation
import SwiftUI

/// A callout pinned to a structure in the current story chapter.
struct StoryLabel: Identifiable, Equatable {
    let id: Int
    let text: String
    let anchor: Vec3
}

/// Screen positions of the story labels, updated by the scene every frame
/// (kept separate so only the label layer redraws).
@MainActor
final class LabelPositions: ObservableObject {
    @Published var points: [Int: LabelPlacement] = [:]
}

/// Where a callout points (the structure) and where its text sits (moved clear of other callouts).
struct LabelPlacement: Equatable {
    var anchor: CGPoint
    var text: CGPoint
}

@MainActor
final class ViewerModel: ObservableObject, Identifiable {
    let id = UUID()
    let patient: Patient
    let scene: BodyScene
    let scan: PatientScan?
    let narrator = Narrator()
    let labelPositions = LabelPositions()
    /// True when the free-text diagnosis was recognised.
    let diagnosisRecognised: Bool

    @Published private(set) var isLoaded = false
    @Published private(set) var loadError: String?

    @Published var language: AppLanguage = .current {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "language")
            narrator.stop()
            showChapter(chapterIndex, animated: false)
        }
    }

    @Published var diseaseID: String {
        didSet {
            guard oldValue != diseaseID else { return }
            disease = DiseaseLibrary.template(id: diseaseID) ?? DiseaseLibrary.healthy
            conditionChosenInViewer = true
            narrator.stop()
            revealLayers()
            chapterIndex = 0
            showChapter(0, animated: false)
        }
    }
    /// Severity / stage shown, 0…1. Story chapters animate it; the slider sets it directly.
    @Published var severity: Float { didSet { refreshDisease() } }
    /// Shows the healthy body for comparison without losing the current stage.
    @Published var compareHealthy = false { didSet { refreshDisease() } }
    /// A story chapter at stage 0 explains normal anatomy, so it shows the healthy body.
    private var chapterShowsHealthy = false { didSet { if oldValue != chapterShowsHealthy { refreshDisease() } } }
    @Published private(set) var chapterIndex = 0
    @Published private(set) var labels: [StoryLabel] = []

    @Published var layers: [AnatomyLayer: LayerSetting] { didSet { scene.applyLayers(layers) } }
    @Published var mriMode = false {
        didSet {
            scene.setMRIMode(mriMode)
            if mriMode && clipMode == .off { clipMode = .coronal }
        }
    }
    @Published var clipMode: ClipMode = .off { didSet { applyClip() } }
    @Published var clipFraction: Double = 0.5 { didSet { applyClip() } }
    /// Open view: the organ in view is cut open on the camera's side (see BodyScene.openViewPlane).
    @Published var openView = false { didSet { applyClip() } }
    private var openViewTask: Task<Void, Never>?

    private func applyClip() {
        scene.setClip(openView ? scene.openViewPlane() : clip)
    }
    @Published var focusMode = true { didSet { scene.focusMode = focusMode } }
    /// Both sides of surfaces drawn, for looking inside organs.
    @Published var insideView = false { didSet { scene.setInsideView(insideView) } }
    /// Set once the user picks a condition in the viewer (hides the "not recognised" notice).
    @Published private(set) var conditionChosenInViewer = false
    @Published var paused = false { didSet { scene.paused = paused } }
    @Published var speed: Float = 1 { didSet { scene.speed = speed } }
    @Published private(set) var selection: StructureSummary?
    @Published var searchText = ""
    @Published private(set) var hiddenCount = 0
    @Published private(set) var heartRate: Float = 72
    @Published private(set) var respRate: Float = 14
    @Published private(set) var hasScan = false
    @Published var scanLift: Double = 0 { didSet { scene.scanOffset = Vec3(0, Float(scanLift), 0) } }

    private var stageAnimation: Task<Void, Never>?

    /// The condition shown (looked up once per change; read many times per frame by the views).
    private(set) var disease: DiseaseTemplate {
        didSet { chapters = Self.chapters(for: disease) }
    }
    var availableDiseases: [DiseaseTemplate] { DiseaseLibrary.all.filter { $0.sex == nil || $0.sex == patient.sex } }
    var clip: ClipPlane { ClipPlane(mode: clipMode, fraction: Float(clipFraction)) }
    var searchResults: [StructureSummary] { scene.search(searchText) }
    var isHealthy: Bool { diseaseID == DiseaseLibrary.healthy.id }

    /// The guided explanation: from the condition file, or built from the clinical steps for older templates.
    private(set) var chapters: [StoryChapter]

    private static func chapters(for d: DiseaseTemplate) -> [StoryChapter] {
        if !d.story.isEmpty { return d.story }
        let cam = StoryChapter.Camera(focus: d.focus)
        var out = [StoryChapter(title: LocalizedText(en: d.name, ar: d.name), text: LocalizedText(d.summary), stage: d.id == DiseaseLibrary.healthy.id ? 0 : 0,
                                camera: cam)]
        for (i, step) in d.mechanism.enumerated() {
            out.append(StoryChapter(title: LocalizedText("\(i + 1)"), text: LocalizedText(step),
                                    stage: Float(i + 1) / Float(max(d.mechanism.count, 1)), camera: cam))
        }
        return out
    }

    var chapter: StoryChapter? { chapters.indices.contains(chapterIndex) ? chapters[chapterIndex] : nil }

    var stageLabel: String {
        if let scale = disease.scale { return scale.label(at: severity, language) }
        switch severity {
        case ..<0.34: return language == .ar ? "خفيف" : "Mild"
        case ..<0.67: return language == .ar ? "متوسط" : "Moderate"
        default: return language == .ar ? "شديد" : "Severe"
        }
    }

    /// Whether the severity came from the patient's own labs/vitals.
    var severityFromData: Bool { disease.severityEstimate(patient) != nil }

    var scores: [ClinicalScores.Result] { ClinicalScores.scores(for: diseaseID, patient: patient) }

    /// The typed diagnosis wasn't recognised and a healthy body is shown instead.
    var showUnrecognisedNotice: Bool {
        !diagnosisRecognised && !conditionChosenInViewer && isHealthy
            && !patient.diagnosis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var relatedConditions: [DiseaseTemplate] {
        DiagnosisMatcher.related(patient.diagnosis).filter { $0.sex == nil || $0.sex == patient.sex }
    }

    init(patient: Patient, overrideID: String?, scan: PatientScan?) {
        self.patient = patient
        self.scan = scan
        let matched = DiagnosisMatcher.match(patient.diagnosis)
        var chosen = overrideID.flatMap { DiseaseLibrary.template(id: $0) } ?? matched ?? DiseaseLibrary.healthy
        if let sex = chosen.sex, sex != patient.sex { chosen = DiseaseLibrary.healthy }
        self.diseaseID = chosen.id
        self.disease = chosen
        self.chapters = Self.chapters(for: chosen)
        self.severity = 0
        var initialLayers = AnatomyLayer.defaults
        for l in LaunchOptions.hiddenLayers { initialLayers[l]?.visible = false }
        self.layers = initialLayers
        self.diagnosisRecognised = matched != nil
        self.scene = BodyScene(patient: patient)
        revealLayers()
        scene.applyLayers(layers)
        refreshDisease()

        scene.onDeferredLayersLoaded = { [weak self] in
            guard let self else { return }
            self.scene.applyLayers(self.layers)
            self.lastApplied = nil
            self.refreshDisease()
        }
        scene.onFrame = { [weak self] in self?.projectLabels() }
        narrator.onStep = { [weak self] step in self?.showChapter(step, animated: true) }

        Task { [weak self] in
            guard let self else { return }
            await self.scene.load()
            self.loadError = self.scene.loadError
            self.isLoaded = self.scene.isLoaded
            self.scene.applyLayers(self.layers)
            if let scan = self.scan {
                if let url = scan.packageURL {
                    await self.scene.setScan(packageURL: url)
                } else if !scan.meshes.isEmpty {
                    self.scene.setScan(meshes: scan.meshes, regionHint: scan.regionHint)
                }
                self.hasScan = self.scene.hasScan
                if self.loadError == nil { self.loadError = self.scene.loadError }
            }
            // A patient case opens on the patient's own stage; the library opens on the story.
            if let estimate = chosen.severityEstimate(self.patient) {
                self.severity = estimate
                self.scene.focus(LaunchOptions.focus ?? chosen.focus)
            } else {
                self.showChapter(0, animated: false)
                if let f = LaunchOptions.focus { self.scene.focus(f) }
            }
            if let c = LaunchOptions.chapter { self.showChapter(c, animated: false) }
            if let name = LaunchOptions.isolate, let hit = self.scene.search(name, limit: 1).first {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.select(hit.id)
                self.isolateSelection()
                self.select(nil)
            }
            if LaunchOptions.openAfterLoad {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                self.openView = true
            }
            if LaunchOptions.openView {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.openView = true
            }
            if LaunchOptions.perf {
                for v in stride(from: Float(0.1), through: 1, by: 0.15) {
                    PerfLog.measure("severity \(v)") { self.severity = v }
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                for _ in 0..<3 {
                    let id = PerfLog.measure("pick center") { self.scene.debugPickCenter() }
                    PerfLog.mark("picked \(id.flatMap { self.scene.summary($0)?.name } ?? "nothing")")
                }
            }
        }
    }

    private var lastApplied: (id: String, severity: Float, anatomyOnly: Bool)?

    func refreshDisease() {
        let anatomyOnly = compareHealthy || chapterShowsHealthy
        // Rebuilding pathology is the costly part; skip changes too small to see.
        if let last = lastApplied, last.id == disease.id, last.anatomyOnly == anatomyOnly,
           abs(last.severity - severity) < 0.015, severity != 0, severity != 1 { return }
        lastApplied = (disease.id, severity, anatomyOnly)
        scene.apply(disease, severity: severity, patient: patient, anatomyOnly: anatomyOnly)
        heartRate = scene.physiology.params.heartRate
        respRate = scene.physiology.params.respRate
    }

    private func revealLayers() {
        for layer in disease.reveal {
            layers[layer, default: layer.defaultSetting].visible = true
        }
    }

    // MARK: Story

    /// Moves to a chapter: camera, emphasis, labels and the disease stage it shows.
    func showChapter(_ index: Int, animated: Bool) {
        let list = chapters
        guard list.indices.contains(index) else { return }
        chapterIndex = index
        let ch = list[index]
        compareHealthy = false
        scene.frame(ch.camera)
        scene.setEmphasis(ch.highlight)
        labels = (ch.labels ?? []).enumerated().compactMap { i, l in
            scene.labelAnchor(l.structure).map { StoryLabel(id: i, text: l.text(language), anchor: $0) }
        }
        let target = disease.id == DiseaseLibrary.healthy.id ? 0 : ch.stage
        let motions = ch.motions ?? []
        scene.setMotions(motions)
        if openView {
            // Re-cut once the camera has settled on the new chapter's organ.
            openViewTask?.cancel()
            openViewTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                guard !Task.isCancelled else { return }
                self?.applyClip()
            }
        }
        let grow = motions.first(where: { $0.type == "grow" })
        chapterShowsHealthy = target <= 0.0001 && grow == nil
        if let grow {
            playGrowth(from: grow.from ?? 0, to: grow.to ?? target, duration: grow.duration ?? 4)
        } else {
            animateSeverity(to: target, animated: animated)
        }
    }

    /// Plays the disease progressing (e.g. a tumour growing) in a loop: ease up, hold, restart.
    private func playGrowth(from: Float, to: Float, duration: Float) {
        stageAnimation?.cancel()
        stageAnimation = Task { [weak self] in
            let frame: UInt64 = 90_000_000
            let steps = max(8, Int(duration / 0.09))
            while !Task.isCancelled {
                for i in 0...steps {
                    // Only hold the model while setting the value, so closing the viewer ends the loop.
                    do {
                        guard !Task.isCancelled, let self else { return }
                        let t = Float(i) / Float(steps)
                        self.severity = from + (to - from) * (t * t * (3 - 2 * t))
                    }
                    try? await Task.sleep(nanoseconds: frame)
                }
                try? await Task.sleep(nanoseconds: 1_600_000_000)
            }
        }
    }

    func nextChapter() {
        narrator.stop()
        showChapter(min(chapterIndex + 1, chapters.count - 1), animated: true)
    }

    func previousChapter() {
        narrator.stop()
        showChapter(max(chapterIndex - 1, 0), animated: true)
    }

    func toggleStoryNarration() {
        if narrator.isPlaying {
            narrator.stop()
            return
        }
        let start = chapterIndex >= chapters.count - 1 ? 0 : chapterIndex
        let passages = chapters.map { "\($0.title(language)). \($0.text(language))" }
        narrator.play(passages, from: start, language: language)
    }

    /// Eases the disease from its current stage to `target` so changes read as progression.
    private func animateSeverity(to target: Float, animated: Bool) {
        stageAnimation?.cancel()
        guard animated, abs(target - severity) > 0.01 else {
            severity = target
            return
        }
        let start = severity
        stageAnimation = Task { [weak self] in
            let steps = 24
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: 40_000_000)
                guard !Task.isCancelled, let self else { return }
                let t = Float(i) / Float(steps)
                self.severity = start + (target - start) * (t * t * (3 - 2 * t))
            }
        }
    }

    /// User drags the stage slider: stop animations and narration.
    func userSetSeverity(_ value: Float) {
        stageAnimation?.cancel()
        narrator.stop()
        chapterShowsHealthy = false
        severity = value
    }

    private func projectLabels() {
        guard !labels.isEmpty else {
            if !labelPositions.points.isEmpty { labelPositions.points = [:] }
            return
        }
        var points: [Int: CGPoint] = [:]
        for l in labels {
            if let p = scene.project(l.anchor) { points[l.id] = p }
        }
        let placed = Self.separated(points, labels: labels)
        if placed != labelPositions.points { labelPositions.points = placed }
    }

    /// Pushes callouts apart vertically so their text never overlaps (structures that sit close
    /// together, e.g. a ventricle and the coronary artery on it, used to stack their labels).
    /// Rounded to whole points so tiny camera moves don't redraw the layer.
    static func separated(_ points: [Int: CGPoint], labels: [StoryLabel]) -> [Int: LabelPlacement] {
        let height: CGFloat = 28
        let widths = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, CGFloat($0.text.count) * 7.2 + 34) })
        var placed: [(id: Int, rect: CGRect)] = []
        var out: [Int: LabelPlacement] = [:]
        for (id, p) in points.sorted(by: { ($0.value.y, $0.key) < ($1.value.y, $1.key) }) {
            let w = widths[id] ?? 120
            var rect = CGRect(x: p.x, y: p.y - height / 2, width: w, height: height)
            var moved = true
            var guardCount = 0
            while moved && guardCount < 12 {
                moved = false
                guardCount += 1
                for other in placed where other.rect.intersects(rect) {
                    rect.origin.y = other.rect.maxY + 2
                    moved = true
                }
            }
            placed.append((id, rect))
            let anchor = CGPoint(x: p.x.rounded(), y: p.y.rounded())
            out[id] = LabelPlacement(anchor: anchor, text: CGPoint(x: anchor.x, y: rect.midY.rounded()))
        }
        return out
    }

    // MARK: Selection

    func select(_ id: String?) {
        scene.select(id)
        selection = id.flatMap { scene.summary($0) }
    }

    func focusSelection() {
        if let id = selection?.id { scene.focus(onStructure: id) }
    }

    func hideSelection() {
        guard let id = selection?.id else { return }
        scene.setHidden(id, hidden: true)
        select(nil)
        hiddenCount = scene.hiddenCount
    }

    /// Name of the organ shown on its own (nil: whole body).
    @Published private(set) var isolatedName: String?

    /// Shows the selected organ alone, in full detail.
    func isolateSelection() {
        guard let s = selection else { return }
        for layer in scene.isolate(s.id) where layers[layer]?.visible == false {
            layers[layer, default: layer.defaultSetting].visible = true
        }
        let organs = ["heart": language.t("Heart", "القلب"), "lung": language.t("Lungs", "الرئتان"),
                      "brain": language.t("Brain", "المخ"), "liver": language.t("Liver", "الكبد"),
                      "kidney": language.t("Kidney", "الكلية"), "stomach": language.t("Stomach", "المعدة"),
                      "intestine": language.t("Intestines", "الأمعاء")]
        isolatedName = scene.isolatedOrgan.flatMap { organs[$0] } ?? s.name
    }

    /// Back to the whole body, to see how the organ affects the rest.
    func showWholeBody() {
        scene.isolate(nil)
        isolatedName = nil
    }

    func showAllHidden() {
        scene.showAllHidden()
        hiddenCount = 0
    }

    func pick(_ result: StructureSummary) {
        if let setting = layers[result.layer], !setting.visible {
            layers[result.layer, default: result.layer.defaultSetting].visible = true
        }
        select(result.id)
        scene.focus(onStructure: result.id)
    }

    // MARK: Layers

    func visible(_ layer: AnatomyLayer) -> Binding<Bool> {
        Binding(get: { self.layers[layer]?.visible ?? false },
                set: { self.layers[layer, default: layer.defaultSetting].visible = $0 })
    }

    func opacity(_ layer: AnatomyLayer) -> Binding<Double> {
        Binding(get: { Double(self.layers[layer]?.opacity ?? 1) },
                set: { self.layers[layer, default: layer.defaultSetting].opacity = Float($0) })
    }

    func apply(_ preset: LayerPreset) {
        layers = preset.settings
    }

    /// Shows only the patient's own scan (plus faint skin for orientation).
    func showScanOnly() {
        var s = AnatomyLayer.defaults
        for l in AnatomyLayer.allCases { s[l]?.visible = l == .scan || l == .skin }
        s[.skin]?.opacity = 0.08
        layers = s
    }
}
