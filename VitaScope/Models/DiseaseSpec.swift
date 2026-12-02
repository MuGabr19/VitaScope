import Foundation
import simd

/// Interface / narration language.
enum AppLanguage: String, CaseIterable, Identifiable {
    case ar, en
    var id: String { rawValue }
    var title: String { self == .ar ? "العربية" : "English" }
    var speechCode: String { self == .ar ? "ar-SA" : "en-US" }
    var isRTL: Bool { self == .ar }

    static var current: AppLanguage {
        LaunchOptions.language ?? AppLanguage(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .ar
    }

    /// Picks the string for this language.
    func t(_ en: String, _ ar: String) -> String { self == .ar ? ar : en }
}

/// Text in both languages.
struct LocalizedText: Codable, Hashable {
    var en: String
    var ar: String
    func callAsFunction(_ lang: AppLanguage) -> String { lang == .ar ? ar : en }
    init(en: String, ar: String) { self.en = en; self.ar = ar }
    init(_ both: String) { en = both; ar = both }
}

struct LocalizedList: Codable, Hashable {
    var en: [String]
    var ar: [String]
    func callAsFunction(_ lang: AppLanguage) -> [String] { lang == .ar ? ar : en }
    static let empty = LocalizedList(en: [], ar: [])
}

enum TumorStyle: String, Codable { case spiculated, lobulated, smooth, infiltrative }

enum LymphStation: String, Codable, CaseIterable {
    case neckRight = "neck-right", neckLeft = "neck-left"
    case supraclavicularRight = "supraclavicular-right", supraclavicularLeft = "supraclavicular-left"
    case axillaryRight = "axillary-right", axillaryLeft = "axillary-left"
    case paratracheal, subcarinal
    case hilarRight = "hilar-right", hilarLeft = "hilar-left"
    case paraAortic = "para-aortic", mesenteric
    case portaHepatis = "porta-hepatis"
    case iliacRight = "iliac-right", iliacLeft = "iliac-left"
    case inguinalRight = "inguinal-right", inguinalLeft = "inguinal-left"
}

enum MetastasisSite: String, Codable { case liver, lung, bone, brain, adrenal, peritoneum }

struct SeverityScale: Codable, Hashable {
    struct Level: Codable, Hashable {
        var at: Float
        var en: String
        var ar: String
    }
    var kind: String
    var levels: [Level]

    func label(at value: Float, _ lang: AppLanguage) -> String {
        let level = levels.last { value + 0.0001 >= $0.at } ?? levels.first
        guard let level else { return "" }
        return lang == .ar ? level.ar : level.en
    }
}

struct StoryChapter: Codable, Hashable {
    struct Camera: Codable, Hashable {
        var focus: FocusRegion?
        var structure: String?
        var angle: String?
        var zoom: Float?
    }
    struct Label: Codable, Hashable {
        var structure: String
        var text: LocalizedText
    }
    var title: LocalizedText
    var text: LocalizedText
    var stage: Float
    var camera: Camera
    var highlight: String?
    var labels: [Label]?
    /// Animations that show the mechanism while the chapter is on screen.
    var motions: [StoryMotion]?
}

/// One step of a motion path: a point in a structure, or a run along a vessel/nerve/duct's centre line.
struct PathStep: Codable, Hashable {
    /// Point: the centre (or `rel`) of the first structure matching `structure`.
    var structure: String?
    var rel: [Float]?
    /// Point: a lymph-node station (`hilar-right`, `para-aortic` …).
    var station: String?
    /// Run: the centre line of the structures matching `along`, from `start` to `end` (0…1 of its length).
    var along: String?
    var reverse: Bool?
    var start: Float?
    var end: Float?
}

/// A mechanism animation inside a story chapter (see docs/DISEASE_SCHEMA.md, "Motions").
struct StoryMotion: Codable, Hashable {
    /// `flow` (objects travelling along a path), `grow` (the stage animates), `wave` (a signal moving
    /// over structures in turn), `pulse` (expanding rings at a point).
    var type: String
    // flow
    var path: [PathStep]?
    var kind: String?
    var count: Int?
    var size: Float?
    var duration: Float?
    /// false: each object travels once and stays at the end (a clot that lodges, a stone that sticks).
    var loop: Bool?
    // grow
    var from: Float?
    var to: Float?
    // wave
    var sequence: [String]?
    var cumulative: Bool?
    // wave / pulse
    var period: Float?
    // pulse
    var at: PathStep?
    var radius: Float?
}

struct DiseaseFacts: Codable, Hashable {
    var symptoms: LocalizedList
    var causes: LocalizedList
    var tests: LocalizedList
    var treatment: LocalizedList
    var prevention: LocalizedList
    var redFlags: LocalizedList
}

/// One condition file in Resources/Diseases (see docs/DISEASE_SCHEMA.md).
struct DiseaseSpec: Decodable {
    struct Clinical: Decodable {
        var summary: String
        var mechanism: [String]
    }
    var id: String
    var system: String
    var name: LocalizedText
    var synonyms: [String]
    var complaints: [String]
    var focus: FocusRegion
    var sex: String?
    var involves: String?
    var reveal: [String]?
    var scale: SeverityScale
    var `default`: Float?
    var effects: [EffectSpec]
    var story: [StoryChapter]
    var facts: DiseaseFacts
    var clinical: Clinical

    /// One `effects` entry; fields depend on `type`.
    struct EffectSpec: Decodable {
        struct At: Decodable { var structure: String; var rel: [Float] }
        struct Territory: Decodable { var vessel: String; var fraction: Float }
        var type: String
        var from: Float?
        var targets: String?
        var at: AtOrRel?
        var territory: Territory?
        var kind: String?
        var radius: Float?
        var `in`: String?
        var rel: [Float]?
        var style: TumorStyle?
        var count: Int?
        var onSurface: Bool?
        var spread: Float?
        var stations: [LymphStation]?
        var size: Float?
        var to: [MetastasisSite]?
        var vessels: String?
        var clotIn: String?
        var plaques: Int?
        var vessel: String?
        var factor: Float?
        var structures: String?
        var toward: [Float]?
        var value: Float?
        var left: Float?
        var right: Float?

        /// `at` is an object for lesions and a rel array for occlusions.
        enum AtOrRel: Decodable {
            case anchor(At)
            case rel([Float])
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let a = try? c.decode(At.self) { self = .anchor(a) } else { self = .rel(try c.decode([Float].self)) }
            }
        }
    }
}

private func v3(_ a: [Float]?, _ fallback: SIMD3<Float> = SIMD3(0.5, 0.5, 0.5)) -> SIMD3<Float> {
    guard let a, a.count == 3 else { return fallback }
    return SIMD3(a[0], a[1], a[2])
}

extension DiseaseSpec.EffectSpec {
    /// The engine effect, or nil for an unknown/malformed entry.
    var effect: DiseaseEffect? {
        let base: DiseaseEffect?
        switch type {
        case "lesion":
            guard let targets, let kind = kind.flatMap(LesionKind.init(name:)) else { return nil }
            let anchor: LesionAnchor
            if case .anchor(let a)? = at {
                anchor = .point(structure: a.structure, rel: v3(a.rel))
            } else if let territory {
                anchor = .vesselTerritory(vessel: territory.vessel, fraction: territory.fraction)
            } else { return nil }
            base = .lesion(targets: targets, anchor: anchor, kind: kind, radius: radius ?? 0.05)
        case "tumor":
            guard let host = self.in else { return nil }
            base = .tumor(in: host, rel: v3(rel), radius: radius ?? 0.015, style: style ?? .lobulated)
        case "mass":
            guard let host = self.in, let tissue = kind.flatMap(Tissue.massKind) else { return nil }
            base = .mass(in: host, rel: v3(rel), radius: radius ?? 0.005, tissue: tissue, count: count ?? 1,
                         onSurface: onSurface ?? false, spread: spread ?? 0.35)
        case "lymphNodes":
            base = .lymphNodes(stations: stations ?? [], size: size ?? 0.008)
        case "metastases":
            base = .metastases(to: to ?? [], count: count ?? 3, size: size ?? 0.008)
        case "occlusion":
            guard let vessels, let clotIn else { return nil }
            var r = SIMD3<Float>(0.5, 0.5, 0.5)
            if case .rel(let a)? = at { r = v3(a) }
            base = .occlusion(vessels: vessels, clotIn: clotIn, clotAt: r)
        case "stenosis":
            guard let vessels else { return nil }
            base = .stenosis(vessels: vessels, plaques: plaques ?? 6)
        case "aneurysm":
            guard let vessel else { return nil }
            base = .aneurysm(vessel: vessel, factor: factor ?? 2)
        case "enlarge":
            guard let structures else { return nil }
            base = .enlarge(structures: structures, factor: factor ?? 1.3)
        case "shrink":
            guard let structures else { return nil }
            base = .shrink(structures: structures, factor: factor ?? 0.8, toward: v3(toward))
        case "highlight":
            guard let structures else { return nil }
            base = .glow(structures: structures)
        case "bullae": base = .bullae(count: count ?? 10)
        case "heartRate": base = .heartRate(value ?? 1)
        case "respRate": base = .respRate(value ?? 1)
        case "breathingDepth": base = .breathingDepth(value ?? 1)
        case "contractility": base = .contractility(value ?? 1)
        case "cardiomegaly": base = .cardiomegaly(value ?? 1)
        case "circulation": base = .circulation(value ?? 1)
        case "hyperinflation": base = .hyperinflation(value ?? 1)
        case "irregularRhythm": base = .irregularRhythm
        case "jaundice": base = .jaundice(value ?? 0)
        case "cyanosis": base = .cyanosis(value ?? 0)
        case "pallor": base = .pallor(value ?? 0)
        case "ascites": base = .ascites(value ?? 0)
        case "legEdema": base = .legEdema(left: left ?? 0, right: right ?? 0)
        default: base = nil
        }
        guard let base else { return nil }
        if let from, from > 0.001 { return .staged(from: from, base) }
        return base
    }
}

extension LesionKind {
    init?(name: String) {
        switch name {
        case "infarct": self = .infarct
        case "infection": self = .infection
        case "fluid": self = .fluid
        case "emphysema": self = .emphysema
        case "fibrosis": self = .fibrosis
        case "ischemia": self = .ischemia
        case "hemorrhage": self = .hemorrhage
        case "inflammation": self = .inflammation
        case "effusion": self = .effusion
        case "tumor": self = .tumor
        default: return nil
        }
    }
}

extension Tissue {
    static func massKind(_ name: String) -> Tissue? {
        switch name {
        case "stone": return .stone
        case "cyst": return .cyst
        case "hematoma": return .hematoma
        case "fibroid": return .fibroid
        case "varix": return .varix
        case "clot": return .clot
        case "plaque": return .plaque
        case "abscess": return .abscess
        case "polyp": return .polyp
        case "nodule": return .nodule
        default: return nil
        }
    }
}

extension DiseaseSpec {
    var template: DiseaseTemplate {
        var reveal = (reveal ?? []).compactMap(AnatomyLayer.init(rawValue:))
        let effects = self.effects.compactMap(\.effect)
        // Brain metastases live in the nervous layer.
        if self.effects.contains(where: { $0.to?.contains(.brain) == true }), !reveal.contains(.nerves) { reveal.append(.nerves) }
        var t = DiseaseTemplate(
            id: id,
            name: name.en,
            system: system.capitalized,
            focus: focus,
            synonyms: synonyms,
            complaintKeywords: complaints,
            summary: clinical.summary,
            mechanism: clinical.mechanism,
            visualization: "",
            symptoms: facts.symptoms.en,
            effects: effects,
            reveal: reveal,
            involves: involves,
            sex: sex.flatMap { Sex(rawValue: $0.capitalized) },
            severityEstimate: SeverityEstimators.estimator(for: id)
        )
        t.localizedName = name
        t.story = story
        t.facts = facts
        t.scale = scale
        t.defaultSeverity = self.default
        t.systemKey = system
        return t
    }

    /// Every condition file bundled with the app.
    static func loadAll() -> [DiseaseTemplate] {
        guard let root = Bundle.main.url(forResource: "Diseases", withExtension: nil) else { return [] }
        let files = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var out: [DiseaseTemplate] = []
        for url in files {
            do {
                let spec = try JSONDecoder().decode(DiseaseSpec.self, from: Data(contentsOf: url))
                out.append(spec.template)
            } catch {
                print("VitaScope: could not read \(url.lastPathComponent) – \(error)")
            }
        }
        return out
    }
}

/// Severity from the patient's own data, per condition id.
enum SeverityEstimators {
    private static func clamp01(_ v: Double, min lo: Double = 0.15) -> Float { Float(max(lo, min(1, v))) }

    static func estimator(for id: String) -> (Patient) -> Float? {
        switch id {
        case "myocardial-infarction":
            return { p in p.labs.troponin.map { clamp01(0.25 + log10(max($0, 1) / 14) / 3) } }
        case "heart-failure":
            return { p in p.labs.bnp.map { clamp01(0.2 + log10(max($0, 1) / 100) / 2.2) } }
        case "atrial-fibrillation":
            return { p in p.heartRate.map { clamp01(($0 - 90) / 80) } }
        case "hypertensive-heart-disease":
            return { p in p.systolicBP.map { clamp01(($0 - 130) / 60) } }
        case "pneumonia", "covid-19-pneumonia":
            return { p in
                var s = 0.3, known = false
                if let w = p.labs.wbc { known = true; s += min(0.3, max(0, (w - 11) / 30)) }
                if let c = p.labs.crp { known = true; s += min(0.3, max(0, (c - 10) / 300)) }
                if let o = p.spo2 { known = true; s += min(0.4, max(0, (94 - o) / 20)) }
                return known ? clamp01(s) : nil
            }
        case "pulmonary-embolism", "pleural-effusion", "asthma":
            return { p in p.spo2.map { clamp01((97 - $0) / 12) } }
        case "copd":
            return { p in p.spo2.map { clamp01((96 - $0) / 12) } }
        case "pneumothorax":
            return { p in p.spo2.map { clamp01((98 - $0) / 12) } }
        case "haemorrhagic-stroke":
            return { p in p.systolicBP.map { clamp01(($0 - 140) / 70) } }
        case "liver-cirrhosis":
            return { p in ClinicalScores.childPugh(p).map { clamp01(Double($0.points - 5) / 10 + 0.1) } }
        case "acute-appendicitis", "gallstones-cholecystitis", "acute-pancreatitis":
            return { p in p.labs.wbc.map { clamp01(($0 - 9) / 12) } }
        case "iron-deficiency-anaemia":
            return { p in p.labs.hemoglobin.map { clamp01((12.5 - $0) / 6) } }
        case "chronic-kidney-disease":
            return { p in p.labs.creatinine.map { clamp01(($0 - 1.2) / 5) } }
        default:
            return { _ in nil }
        }
    }
}
