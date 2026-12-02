import Foundation
import simd

/// How a lesion looks on the organ surface (drawn by the `vsLesion` Metal shader).
enum LesionKind: Int {
    case infarct = 0      // necrotic muscle / tissue
    case infection = 1    // consolidation, pus
    case fluid = 2        // oedema, congestion
    case emphysema = 3    // destroyed alveoli
    case fibrosis = 4     // nodular scarring (cirrhosis)
    case ischemia = 5     // hypoperfused brain / tissue
    case hemorrhage = 6   // bleeding into tissue
    case tumor = 7        // infiltrating tumour
    case inflammation = 8 // acutely inflamed, swollen tissue
    case effusion = 9     // fluid layering at the bottom of a cavity (gravity-dependent)
}

/// Where a lesion is centred, resolved against the real anatomy at runtime.
enum LesionAnchor {
    /// A point inside the bounding box of the first structure whose name matches `structure`
    /// (`rel` is 0…1 per axis: x = patient right→left, y = feet→head, z = back→front).
    case point(structure: String, rel: SIMD3<Float>)
    /// The centre of the distal part (lowest `fraction` of the height) of a vessel — its territory.
    case vesselTerritory(vessel: String, fraction: Float)
}

/// A visual or physiological change applied to the 3D body.
/// Numeric factors are the value reached at *full* severity; lower severity
/// interpolates between 1 (normal) and that factor. Name patterns are
/// case-insensitive regular expressions matched against anatomical names.
indirect enum DiseaseEffect {
    case heartRate(Float)
    case respRate(Float)
    case breathingDepth(Float)
    case contractility(Float)
    case cardiomegaly(Float)
    case irregularRhythm
    case circulation(Float)
    case hyperinflation(Float)
    case lesion(targets: String, anchor: LesionAnchor, kind: LesionKind, radius: Float)
    case occlusion(vessels: String, clotIn: String, clotAt: SIMD3<Float>)
    case stenosis(vessels: String, plaques: Int)
    case enlarge(structures: String, factor: Float)
    case aneurysm(vessel: String, factor: Float)
    case bullae(count: Int)
    /// Discrete lesion(s) such as stones, cysts, tumours or haematomas placed in/on a structure.
    /// Several masses are scattered around `rel` by up to `spread` of the structure's size.
    case mass(in: String, rel: SIMD3<Float>, radius: Float, tissue: Tissue, count: Int, onSurface: Bool, spread: Float = 0.35)
    /// Shrinks (collapses) structures toward a point in their combined bounds, e.g. pneumothorax.
    case shrink(structures: String, factor: Float, toward: SIMD3<Float>)
    /// Makes structures throb / glow (inflamed, constricted or calcified).
    case glow(structures: String)
    /// Systemic signs drawn on the skin (0…1 at full severity).
    case jaundice(Float)
    case ascites(Float)
    case legEdema(left: Float, right: Float)
    case cyanosis(Float)
    case pallor(Float)
    /// A real 3D tumour inside a structure; the host turns glass-like so it can be seen.
    case tumor(in: String, rel: SIMD3<Float>, radius: Float, style: TumorStyle)
    case lymphNodes(stations: [LymphStation], size: Float)
    case metastases(to: [MetastasisSite], count: Int, size: Float)
    /// Appears once severity reaches `from`, growing from there (staging, late complications).
    case staged(from: Float, DiseaseEffect)
}

enum FocusRegion: String, CaseIterable, Identifiable, Codable {
    case body, head, chest, heart, lungs, upperAbdomen, abdomen, pelvis, legs
    var id: String { rawValue }
    var title: String {
        switch self {
        case .upperAbdomen: return "Upper abd."
        default: return rawValue.capitalized
        }
    }
}

struct DiseaseTemplate: Identifiable {
    let id: String
    let name: String
    let system: String
    let focus: FocusRegion
    let synonyms: [String]
    let complaintKeywords: [String]
    let summary: String
    let mechanism: [String]
    let visualization: String
    let symptoms: [String]
    let effects: [DiseaseEffect]
    /// Layers switched on when the condition is shown (e.g. muscles for a calf DVT).
    var reveal: [AnatomyLayer] = []
    /// Extra structures that belong to the condition (kept solid in focus mode) beyond those the effects touch.
    var involves: String? = nil
    /// Set for conditions that only exist in one sex.
    var sex: Sex? = nil
    /// Derives a 0…1 severity from whatever patient data is available, or nil.
    let severityEstimate: (Patient) -> Float?

    // Patient-education content (condition files).
    var localizedName: LocalizedText? = nil
    var story: [StoryChapter] = []
    var facts: DiseaseFacts? = nil
    var scale: SeverityScale? = nil
    var defaultSeverity: Float? = nil
    var systemKey: String = ""

    func title(_ lang: AppLanguage) -> String { localizedName?(lang) ?? name }
}

private func clamp01(_ v: Double, min lo: Double = 0.15) -> Float {
    Float(Swift.max(lo, Swift.min(1, v)))
}

private let coronaries = "^Anterior interventricular artery|^Circumflex artery of heart|^Right coronary artery|^Left coronary artery"
private let lad = "^Anterior interventricular artery"
private let brainTissue = "lobe$|^Telencephalon|White matter of telencephalon|^Insula|^Limbic"

enum DiseaseLibrary {
    static let healthy = DiseaseTemplate(
        id: "healthy",
        name: "Healthy Baseline",
        system: "Reference",
        focus: .chest,
        synonyms: ["healthy", "normal", "checkup", "check-up"],
        complaintKeywords: [],
        summary: "A normal adult body for reference: the heart beats regularly, the lungs expand with every breath and each heartbeat sends a pulse wave out through the arteries (red) while blood returns through the veins (blue).",
        mechanism: [
            "The right ventricle pumps oxygen-poor blood into the pulmonary arteries.",
            "The lungs load oxygen; pulmonary veins return it to the left atrium.",
            "The left ventricle ejects oxygen-rich blood into the aorta.",
            "Arteries deliver it to every organ; veins bring it back to the heart."
        ],
        visualization: "Regular heartbeat at the age-typical rate, normal breathing and pulse waves travelling through the real arterial and venous trees.",
        symptoms: [],
        effects: [],
        severityEstimate: { _ in nil }
    )

    /// Healthy baseline, every condition file, then the built-in templates not yet migrated.
    static let all: [DiseaseTemplate] = {
        let files = DiseaseSpec.loadAll()
        let migrated = Set(files.map(\.id)).union(files.flatMap(\.synonyms))
        let legacy = builtIn.filter { t in !t.synonyms.prefix(2).contains { migrated.contains($0) } }
        return [healthy] + files + legacy
    }()

    private static let builtIn: [DiseaseTemplate] = [
        DiseaseTemplate(
            id: "mi",
            name: "Acute Myocardial Infarction",
            system: "Cardiovascular",
            focus: .heart,
            synonyms: ["myocardial infarction", "heart attack", "stemi", "nstemi", "mi", "acute coronary syndrome", "acs",
                       "infarction", "infarct", "احتشاء", "جلطة القلب", "جلطه القلب", "جلطة في القلب", "جلطة بالقلب", "ازمة قلبية", "أزمة قلبية"],
            complaintKeywords: ["chest pain", "chest tightness", "left arm", "jaw pain", "crushing", "sweating", "الم في الصدر", "ألم في الصدر", "الم بالصدر"],
            summary: "The left anterior descending artery (LAD) is suddenly blocked by a clot on a ruptured plaque. The heart muscle it feeds — the front wall of the left ventricle and the apex — loses its oxygen and starts to die within minutes.",
            mechanism: [
                "A cholesterol plaque in the proximal LAD ruptures.",
                "Platelets and fibrin build a clot that occludes the artery.",
                "No pulse wave passes beyond the clot — the LAD goes dark.",
                "The LAD territory (anterior wall and apex of the left ventricle) becomes necrotic.",
                "The damaged wall contracts weakly; the heart beats faster to compensate."
            ],
            visualization: "A clot in the proximal LAD, the whole LAD without flow, and the infarcted anterior wall of the real left ventricle glowing. Severity widens the infarct and weakens contraction.",
            symptoms: ["Crushing chest pain", "Pain radiating to left arm or jaw", "Sweating", "Breathlessness", "Nausea"],
            effects: [
                .occlusion(vessels: "\(lad)|^Septal branches of anterior interventricular", clotIn: lad, clotAt: SIMD3(0.25, 0.85, 0.6)),
                .lesion(targets: "^Left ventricle$|^Right ventricle$|papillary muscle of left ventricle", anchor: .vesselTerritory(vessel: lad, fraction: 0.5),
                        kind: .infarct, radius: 0.04),
                .contractility(0.45), .heartRate(1.3)
            ],
            severityEstimate: { p in
                guard let t = p.labs.troponin else { return nil }
                return clamp01(0.25 + log10(Swift.max(t, 1) / 14) / 3)
            }
        ),
        DiseaseTemplate(
            id: "cad",
            name: "Coronary Artery Disease",
            system: "Cardiovascular",
            focus: .heart,
            synonyms: ["coronary artery disease", "cad", "ihd", "ischemic heart disease", "ischaemic heart disease", "angina",
                       "stable angina", "atherosclerosis", "ذبحة صدرية", "ذبحه صدريه", "تصلب الشرايين", "قصور الشريان التاجي"],
            complaintKeywords: ["exertional chest pain", "chest pain on exertion", "angina"],
            summary: "Fatty plaques build up inside the coronary arteries over years and narrow them. At rest enough blood gets through, but on exertion the heart muscle cannot get the extra oxygen it needs — that is angina.",
            mechanism: [
                "LDL cholesterol enters the damaged artery wall.",
                "Inflammation and foam cells form a growing plaque.",
                "The lumen narrows and coronary flow slows.",
                "Demand outstrips supply during exercise → angina."
            ],
            visualization: "Yellow plaques on the real LAD, circumflex and right coronary arteries with visibly slower pulse waves. Severity adds plaques and slows the flow further.",
            symptoms: ["Chest pain on exertion", "Relief with rest", "Breathlessness on effort"],
            effects: [.stenosis(vessels: coronaries, plaques: 14)],
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "hf",
            name: "Heart Failure (Dilated)",
            system: "Cardiovascular",
            focus: .chest,
            synonyms: ["heart failure", "hf", "chf", "congestive heart failure", "cardiomyopathy", "dilated cardiomyopathy",
                       "dcm", "hfref", "reduced ejection fraction", "فشل القلب", "هبوط القلب", "هبوط في القلب", "ضعف عضلة القلب", "تضخم القلب"],
            complaintKeywords: ["shortness of breath", "breathlessness", "orthopnea", "swollen ankles", "leg swelling", "edema", "ضيق تنفس", "نهجان", "تورم"],
            summary: "The heart muscle is weakened and the chambers dilate. Each beat ejects less blood, so pressure backs up into the lungs (fluid at the lung bases) while the heart and breathing rates rise to compensate.",
            mechanism: [
                "Damaged muscle stretches; the ventricles dilate.",
                "Ejection fraction falls — less blood per beat.",
                "Pressure backs up into the pulmonary veins.",
                "Fluid leaks into both lower lobes → breathlessness.",
                "Heart rate and breathing rate rise to compensate."
            ],
            visualization: "An enlarged heart with weak contractions, slower circulation, faster breathing, bilateral pleural fluid layering at the lung bases and pitting oedema of both ankles.",
            symptoms: ["Breathlessness on exertion or lying flat", "Ankle swelling", "Fatigue", "Night-time cough"],
            effects: [
                .cardiomegaly(1.3), .contractility(0.3), .heartRate(1.3), .respRate(1.5), .circulation(0.7),
                .lesion(targets: "^Inferior lobe of right lung$", anchor: .point(structure: "^Inferior lobe of right lung$", rel: SIMD3(0.5, 0.0, 0.4)),
                        kind: .effusion, radius: 0.07),
                .lesion(targets: "^Inferior lobe of left lung$", anchor: .point(structure: "^Inferior lobe of left lung$", rel: SIMD3(0.5, 0.0, 0.4)),
                        kind: .effusion, radius: 0.07),
                .legEdema(left: 0.9, right: 0.9)
            ],
            involves: "ventricle$|atrium$|leaflet|papillary muscle",
            severityEstimate: { p in
                guard let b = p.labs.bnp else { return nil }
                return clamp01(0.2 + log10(Swift.max(b, 1) / 100) / 2.2)
            }
        ),
        DiseaseTemplate(
            id: "af",
            name: "Atrial Fibrillation",
            system: "Cardiovascular",
            focus: .heart,
            synonyms: ["atrial fibrillation", "af", "afib", "a-fib", "irregular heartbeat", "irregularly irregular",
                       "رجفان اذيني", "رجفان أذيني", "عدم انتظام ضربات القلب"],
            complaintKeywords: ["palpitations", "irregular heartbeat", "racing heart", "خفقان", "دقات سريعة"],
            summary: "Chaotic electrical activity makes the atria quiver instead of contracting. The ventricles receive impulses at random intervals, so the heartbeat is irregularly irregular and often fast. Blood pooling in the atria can form clots.",
            mechanism: [
                "Multiple wavelets of electrical activity fire in the atria.",
                "The atria fibrillate — no effective atrial contraction.",
                "The AV node passes impulses at irregular intervals.",
                "Ventricular rate becomes irregular and often rapid."
            ],
            visualization: "The real left and right atria quivering continuously while the ventricles beat at irregular intervals.",
            symptoms: ["Palpitations", "Dizziness", "Breathlessness", "Fatigue"],
            effects: [.irregularRhythm, .heartRate(1.7), .contractility(0.85)],
            involves: "atrium$|ventricle$|leaflet|papillary muscle",
            severityEstimate: { p in
                guard let hr = p.heartRate else { return nil }
                return clamp01((hr - 90) / 80)
            }
        ),
        DiseaseTemplate(
            id: "htn",
            name: "Hypertensive Heart Disease",
            system: "Cardiovascular",
            focus: .heart,
            synonyms: ["hypertension", "high blood pressure", "htn", "hypertensive", "lvh", "left ventricular hypertrophy",
                       "ارتفاع ضغط الدم", "ارتفاع الضغط", "ضغط الدم", "ضغط عالي"],
            complaintKeywords: ["headache", "high blood pressure", "صداع"],
            summary: "Years of high blood pressure force the left ventricle to pump against greater resistance. Like any overworked muscle its wall thickens (hypertrophy), becoming stiffer and hungrier for oxygen.",
            mechanism: [
                "Raised vascular resistance increases afterload.",
                "The left ventricular wall thickens to cope.",
                "The thick wall relaxes poorly and fills less well.",
                "Arteries stiffen; early coronary plaques appear."
            ],
            visualization: "A thickened real left ventricle, forceful fast arterial pulse waves and early coronary plaques.",
            symptoms: ["Often none", "Headache", "Breathlessness on exertion"],
            effects: [.enlarge(structures: "^Left ventricle$", factor: 1.18), .circulation(1.25), .stenosis(vessels: coronaries, plaques: 4)],
            severityEstimate: { p in
                guard let sbp = p.systolicBP else { return nil }
                return clamp01((sbp - 130) / 60)
            }
        ),
        DiseaseTemplate(
            id: "aaa",
            name: "Abdominal Aortic Aneurysm",
            system: "Cardiovascular",
            focus: .abdomen,
            synonyms: ["abdominal aortic aneurysm", "aaa", "aortic aneurysm", "aneurysm", "تمدد الشريان الاورطي", "تمدد الأورطي", "تمدد الاورطي"],
            complaintKeywords: ["back pain", "pulsatile mass", "abdominal pain", "pulsating"],
            summary: "The wall of the abdominal aorta weakens and balloons outward. It often grows silently; the danger is rupture, which causes massive internal bleeding.",
            mechanism: [
                "Atherosclerosis and inflammation degrade elastin in the aortic wall.",
                "The weakened wall dilates under arterial pressure.",
                "Wall tension rises as the diameter grows (Laplace’s law).",
                "Above ~5.5 cm the risk of rupture rises steeply."
            ],
            visualization: "The real abdominal aorta ballooned below the renal arteries and pulsing. Severity sets the diameter.",
            symptoms: ["Often none", "Pulsatile abdominal mass", "Back or abdominal pain"],
            effects: [.aneurysm(vessel: "^Abdominal aorta$", factor: 2.4)],
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "pneumonia",
            name: "Pneumonia (Right Lower Lobe)",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["pneumonia", "chest infection", "lobar pneumonia", "consolidation", "lower respiratory tract infection", "lrti",
                       "التهاب رئوي", "التهاب الرئة", "التهاب بالرئة", "التهاب في الرئة", "عدوى صدرية"],
            complaintKeywords: ["cough", "fever", "sputum", "phlegm", "pleuritic", "كحة", "سعال", "حرارة", "سخونية", "بلغم"],
            summary: "An infection fills the air sacs of the right lower lobe with fluid, white cells and debris. That part of the lung stops exchanging gas, so oxygen falls and the patient breathes faster and shallower.",
            mechanism: [
                "Bacteria reach the alveoli of the right lower lobe.",
                "Inflammation floods the alveoli with exudate (consolidation).",
                "The consolidated lobe cannot oxygenate blood.",
                "Oxygen saturation drops; breathing and heart rate rise."
            ],
            visualization: "Consolidation spreading through the real right lower lobe, rapid shallow breathing and a faster heart rate.",
            symptoms: ["Fever", "Productive cough", "Pleuritic chest pain", "Breathlessness"],
            effects: [
                .lesion(targets: "^Inferior lobe of right lung$", anchor: .point(structure: "^Inferior lobe of right lung$", rel: SIMD3(0.35, 0.3, 0.55)),
                        kind: .infection, radius: 0.08),
                .respRate(1.8), .breathingDepth(0.65), .heartRate(1.3)
            ],
            severityEstimate: { p in
                var s = 0.3
                var known = false
                if let w = p.labs.wbc { known = true; s += Swift.min(0.3, Swift.max(0, (w - 11) / 30)) }
                if let c = p.labs.crp { known = true; s += Swift.min(0.3, Swift.max(0, (c - 10) / 300)) }
                if let o = p.spo2 { known = true; s += Swift.min(0.4, Swift.max(0, (94 - o) / 20)) }
                return known ? clamp01(s) : nil
            }
        ),
        DiseaseTemplate(
            id: "pe",
            name: "Pulmonary Embolism",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["pulmonary embolism", "pulmonary embolus", "pe", "lung clot", "جلطة رئوية", "جلطة في الرئة", "جلطة بالرئة", "انسداد رئوي"],
            complaintKeywords: ["sudden breathlessness", "sudden shortness of breath", "hemoptysis", "haemoptysis", "calf swelling", "pleuritic"],
            summary: "A blood clot — usually from a leg vein — travels through the right heart and lodges in a pulmonary artery. The lung tissue beyond it is ventilated but not perfused, oxygen falls and the right heart strains.",
            mechanism: [
                "A deep-vein clot breaks free and reaches the right heart.",
                "It lodges in the right inferior lobar pulmonary artery.",
                "No blood reaches that part of the lung (dead space).",
                "A wedge of lung can infarct; oxygen drops, heart and breathing race."
            ],
            visualization: "An embolus in the real right inferior lobar artery, that branch without flow, and a wedge-shaped infarct at the base of the right lower lobe.",
            symptoms: ["Sudden breathlessness", "Pleuritic chest pain", "Fast heart rate", "Coughing blood"],
            effects: [
                .occlusion(vessels: "^Inferior lobar artery of right lung$", clotIn: "^Inferior lobar artery of right lung$", clotAt: SIMD3(0.7, 0.75, 0.5)),
                .lesion(targets: "^Inferior lobe of right lung$", anchor: .point(structure: "^Inferior lobe of right lung$", rel: SIMD3(0.2, 0.15, 0.45)),
                        kind: .infarct, radius: 0.05),
                .heartRate(1.55), .respRate(1.7), .breathingDepth(0.8)
            ],
            severityEstimate: { p in
                guard let o = p.spo2 else { return nil }
                return clamp01((97 - o) / 12)
            }
        ),
        DiseaseTemplate(
            id: "copd",
            name: "COPD / Emphysema",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["copd", "emphysema", "chronic bronchitis", "chronic obstructive pulmonary disease", "chronic obstructive",
                       "السدة الرئوية", "انتفاخ الرئة", "الانسداد الرئوي", "مرض الانسداد الرئوي المزمن"],
            complaintKeywords: ["chronic cough", "smoker", "wheeze", "progressive dyspnea", "مدخن"],
            summary: "Long-term smoke exposure destroys alveolar walls — worst in the upper lobes — merging air sacs into large useless spaces (bullae). Air gets trapped, the lungs over-inflate and each breath moves less fresh air.",
            mechanism: [
                "Smoke triggers chronic inflammation and protease damage.",
                "Alveolar walls break down, mostly in the upper lobes; bullae form.",
                "Airways collapse on exhalation → air trapping.",
                "Lungs hyper-inflate; breaths become shallow and fast."
            ],
            visualization: "Over-inflated lungs, destroyed (porous) upper lobes with bullae, and shallow, rapid breathing.",
            symptoms: ["Chronic cough", "Progressive breathlessness", "Wheeze", "Barrel chest"],
            effects: [
                .hyperinflation(1.12), .bullae(count: 12), .breathingDepth(0.4), .respRate(1.6), .heartRate(1.15),
                .lesion(targets: "^Superior lobe of right lung$", anchor: .point(structure: "^Superior lobe of right lung$", rel: SIMD3(0.5, 0.85, 0.5)),
                        kind: .emphysema, radius: 0.1),
                .lesion(targets: "^Superior lobe of left lung$", anchor: .point(structure: "^Superior lobe of left lung$", rel: SIMD3(0.5, 0.85, 0.5)),
                        kind: .emphysema, radius: 0.1)
            ],
            severityEstimate: { p in
                guard let o = p.spo2 else { return nil }
                return clamp01((96 - o) / 12)
            }
        ),
        DiseaseTemplate(
            id: "stroke",
            name: "Ischaemic Stroke (Left MCA)",
            system: "Nervous",
            focus: .head,
            synonyms: ["stroke", "ischemic stroke", "ischaemic stroke", "cva", "cerebrovascular accident", "cerebral infarction", "mca",
                       "جلطة دماغية", "جلطة في المخ", "جلطة بالمخ", "سكتة دماغية", "جلطة مخية"],
            complaintKeywords: ["weakness", "slurred speech", "facial droop", "numbness", "aphasia", "hemiplegia", "تنميل", "شلل", "ضعف", "ثقل في الكلام"],
            summary: "A clot blocks the left middle cerebral artery (MCA). The lateral surface of the left hemisphere — motor and sensory cortex for the right side of the body and, in most people, language — loses its blood supply.",
            mechanism: [
                "A clot (often from the heart or carotid) lodges in the left MCA.",
                "Flow stops in the MCA branches beyond it.",
                "A core of brain tissue dies within minutes; the surrounding penumbra is at risk.",
                "Right-sided weakness, facial droop and aphasia follow."
            ],
            visualization: "A clot in the real left MCA, its branches without flow, and the ischaemic territory over the left frontal, parietal and temporal lobes. Tip: hide the skin and skeleton, or use a cross-section.",
            symptoms: ["Sudden right-sided weakness", "Facial droop", "Slurred speech / aphasia", "Right-sided numbness"],
            effects: [
                .occlusion(vessels: "^Middle cerebral artery.*\\(left\\)$|^Insular branches of middle cerebral artery.*\\(left\\)$",
                           clotIn: "^Middle cerebral artery \\(M1-segment\\) \\(left\\)$", clotAt: SIMD3(0.3, 0.5, 0.5)),
                .lesion(targets: brainTissue, anchor: .point(structure: "^Middle cerebral artery \\(M3 segment\\) \\(left\\)$", rel: SIMD3(0.8, 0.55, 0.6)),
                        kind: .ischemia, radius: 0.05)
            ],
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "cirrhosis",
            name: "Liver Cirrhosis",
            system: "Digestive",
            focus: .upperAbdomen,
            synonyms: ["cirrhosis", "liver cirrhosis", "chronic liver disease", "cld", "hepatic fibrosis", "portal hypertension",
                       "تليف الكبد", "تليف كبدي", "تشمع الكبد"],
            complaintKeywords: ["jaundice", "ascites", "abdominal swelling", "yellow eyes", "صفرا", "اصفرار", "استسقاء", "انتفاخ البطن"],
            summary: "Chronic injury (viral hepatitis, alcohol, fatty liver disease) replaces healthy liver tissue with fibrous scar and regenerative nodules. The shrunken, nodular liver resists portal blood flow: portal pressure rises, the spleen enlarges, fluid leaks into the abdomen (ascites) and collateral veins such as oesophageal varices open up. Failing hepatocytes cannot clear bilirubin (jaundice) or make albumin and clotting factors.",
            mechanism: [
                "Repeated hepatocyte injury activates hepatic stellate cells, which lay down collagen.",
                "Fibrous septa bridge the portal tracts; surviving hepatocytes regrow as regenerative nodules.",
                "The liver shrinks and hardens; intrahepatic resistance raises portal pressure (HVPG > 10 mmHg).",
                "The spleen congests and enlarges (hypersplenism → low platelets).",
                "Porto-systemic collaterals form: oesophageal varices can rupture and bleed (HVPG > 12 mmHg).",
                "Low albumin and sodium retention cause ascites; reduced bilirubin clearance causes jaundice."
            ],
            visualization: "A shrunken liver covered in regenerative nodules and fibrous septa across all Couinaud segments, a dilated portal and splenic venous system, splenomegaly, oesophageal varices, free ascitic fluid with a distended abdomen and jaundiced skin and sclerae. Severity follows Child-Pugh when bilirubin, albumin and INR are entered.",
            symptoms: ["Jaundice", "Abdominal distension (ascites)", "Haematemesis from varices", "Easy bruising", "Confusion (hepatic encephalopathy)", "Fatigue, muscle wasting"],
            effects: [
                .lesion(targets: "segment of liver", anchor: .point(structure: "^Posterior segment of liver \\(I\\)$", rel: SIMD3(0.5, 0.5, 0.5)),
                        kind: .fibrosis, radius: 0.3),
                .shrink(structures: "segment of liver", factor: 0.84, toward: SIMD3(0.5, 0.55, 0.45)),
                .enlarge(structures: "^Spleen$", factor: 1.6),
                .enlarge(structures: "^Tributaries of hepatic portal vein$|^Splenic vein$", factor: 1.25),
                .mass(in: "^Oesophagus$", rel: SIMD3(0.5, 0.05, 0.5), radius: 0.0032, tissue: .varix, count: 8, onSurface: true, spread: 0.06),
                .ascites(0.9), .jaundice(0.8), .heartRate(1.12)
            ],
            involves: "segment of liver|^Spleen$|^Oesophagus$|^Tributaries of hepatic portal vein$|^Splenic vein$|^Extrahepatic bile ducts$",
            severityEstimate: { p in
                guard let cp = ClinicalScores.childPugh(p) else { return nil }
                return clamp01(Double(cp.points - 5) / 10 + 0.1)
            }
        ),
        DiseaseTemplate(
            id: "hemorrhagic-stroke",
            name: "Haemorrhagic Stroke (Left Basal Ganglia)",
            system: "Nervous",
            focus: .head,
            synonyms: ["hemorrhagic stroke", "haemorrhagic stroke", "intracerebral hemorrhage", "intracerebral haemorrhage", "ich",
                       "brain bleed", "brain hemorrhage", "نزيف في المخ", "نزيف بالمخ", "نزيف دماغي", "نزيف المخ"],
            complaintKeywords: ["sudden headache", "worst headache", "vomiting", "weakness", "صداع شديد", "ترجيع"],
            summary: "A small artery deep in the left hemisphere — usually damaged by years of high blood pressure — ruptures. Blood forms a haematoma that compresses and destroys the surrounding brain and raises pressure inside the skull.",
            mechanism: [
                "Chronic hypertension weakens small penetrating arteries.",
                "One ruptures and blood pours into the left basal ganglia.",
                "The haematoma grows and compresses nearby brain tissue.",
                "Oedema forms around it; intracranial pressure rises.",
                "Right-sided weakness, headache, vomiting and drowsiness follow."
            ],
            visualization: "A dark haematoma deep in the left hemisphere with a ring of damaged, oedematous brain around it. Severity sets the haematoma volume.",
            symptoms: ["Sudden severe headache", "Right-sided weakness", "Vomiting", "Reduced consciousness"],
            effects: [
                .mass(in: "^White matter of telencephalon \\(left\\)$", rel: SIMD3(0.45, 0.4, 0.5), radius: 0.018, tissue: .hematoma, count: 1, onSurface: false),
                .lesion(targets: brainTissue, anchor: .point(structure: "^White matter of telencephalon \\(left\\)$", rel: SIMD3(0.45, 0.4, 0.5)),
                        kind: .hemorrhage, radius: 0.04),
                .heartRate(0.9)
            ],
            reveal: [.nerves],
            severityEstimate: { p in
                guard let sbp = p.systolicBP else { return nil }
                return clamp01((sbp - 140) / 70)
            }
        ),
        DiseaseTemplate(
            id: "kidney-stone",
            name: "Kidney Stone with Hydronephrosis",
            system: "Urinary",
            focus: .abdomen,
            synonyms: ["kidney stone", "renal stone", "ureteric stone", "ureteral stone", "nephrolithiasis", "urolithiasis", "renal colic",
                       "hydronephrosis", "حصوة", "حصوه", "حصوة في الكلى", "حصوة بالكلى", "حصوة الحالب", "مغص كلوي"],
            complaintKeywords: ["flank pain", "loin pain", "colicky", "blood in urine", "hematuria", "مغص", "دم في البول", "الم في الجنب"],
            summary: "A crystal stone formed in the left kidney moves down and lodges in the upper ureter. Urine backs up behind it and the kidney’s collecting system balloons (hydronephrosis), causing severe colicky pain.",
            mechanism: [
                "Calcium oxalate crystals aggregate into a stone in the kidney.",
                "The stone passes into the ureter and gets stuck.",
                "The ureter spasms around it → waves of colicky pain.",
                "Urine backs up and the kidney swells (hydronephrosis)."
            ],
            visualization: "A stone lodged in the real left ureter and a swollen, fluid-filled left kidney.",
            symptoms: ["Severe colicky flank pain radiating to the groin", "Blood in the urine", "Nausea and vomiting"],
            effects: [
                .mass(in: "^Ureter \\(left\\)$", rel: SIMD3(0.5, 0.78, 0.5), radius: 0.0045, tissue: .stone, count: 1, onSurface: true),
                .lesion(targets: "^Kidney \\(left\\)$", anchor: .point(structure: "^Kidney \\(left\\)$", rel: SIMD3(0.4, 0.5, 0.5)),
                        kind: .fluid, radius: 0.04),
                .enlarge(structures: "^Kidney \\(left\\)$", factor: 1.18),
                .glow(structures: "^Ureter \\(left\\)$"),
                .heartRate(1.2)
            ],
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "cholecystitis",
            name: "Gallstones & Acute Cholecystitis",
            system: "Digestive",
            focus: .upperAbdomen,
            synonyms: ["cholecystitis", "gallstones", "gallstone", "cholelithiasis", "biliary colic",
                       "حصوة المرارة", "حصوات المرارة", "حصوه في المراره", "التهاب المرارة", "التهاب المراره"],
            complaintKeywords: ["right upper quadrant pain", "ruq pain", "fatty meal", "murphy", "الم تحت الضلوع اليمين"],
            summary: "Cholesterol stones form in the gallbladder. When one blocks its outlet after a fatty meal, bile is trapped, the wall becomes inflamed and infected, and pain settles under the right ribs.",
            mechanism: [
                "Bile supersaturated with cholesterol forms stones.",
                "A stone impacts in the gallbladder neck.",
                "Trapped bile irritates the wall; it swells and becomes infected.",
                "Inflammation touches the abdominal wall → localised tenderness."
            ],
            visualization: "Several stones inside a swollen, inflamed real gallbladder beneath the liver. Tip: hide the liver to see it clearly.",
            symptoms: ["Right upper abdominal pain", "Fever", "Nausea", "Pain after fatty meals"],
            effects: [
                .mass(in: "^Gallbladder$", rel: SIMD3(0.5, 0.35, 0.5), radius: 0.005, tissue: .stone, count: 4, onSurface: false),
                .lesion(targets: "^Gallbladder$", anchor: .point(structure: "^Gallbladder$", rel: SIMD3(0.5, 0.5, 0.5)), kind: .inflammation, radius: 0.05),
                .enlarge(structures: "^Gallbladder$", factor: 1.35),
                .heartRate(1.15)
            ],
            severityEstimate: { p in
                guard let w = p.labs.wbc else { return nil }
                return clamp01((w - 9) / 12)
            }
        ),
        DiseaseTemplate(
            id: "appendicitis",
            name: "Acute Appendicitis",
            system: "Digestive",
            focus: .abdomen,
            synonyms: ["appendicitis", "acute appendicitis", "appendix", "الزائدة", "الزايدة", "التهاب الزائدة", "التهاب الزايده"],
            complaintKeywords: ["right lower quadrant", "rlq pain", "periumbilical pain", "mcburney", "الم تحت السرة", "الم في الجنب اليمين"],
            summary: "The opening of the appendix is blocked (often by hardened stool). Mucus and bacteria build up, the appendix swells and becomes inflamed — and if untreated it can perforate.",
            mechanism: [
                "A faecolith blocks the appendix lumen.",
                "Pressure rises; the wall’s blood supply is squeezed.",
                "Bacteria invade the wall → acute inflammation.",
                "Pain moves from the umbilicus to the right lower abdomen.",
                "Without surgery it may perforate and cause peritonitis."
            ],
            visualization: "The real vermiform appendix swollen and throbbing with inflammation at the caecum.",
            symptoms: ["Pain starting around the navel, moving to the right lower abdomen", "Fever", "Loss of appetite", "Vomiting"],
            effects: [
                .lesion(targets: "^Vermiform appendix$|^Meso-appendix$", anchor: .point(structure: "^Vermiform appendix$", rel: SIMD3(0.5, 0.5, 0.5)),
                        kind: .inflammation, radius: 0.04),
                .enlarge(structures: "^Vermiform appendix$", factor: 1.6),
                .heartRate(1.2)
            ],
            severityEstimate: { p in
                var s = 0.3
                var known = false
                if let w = p.labs.wbc { known = true; s += Swift.min(0.35, Swift.max(0, (w - 10) / 20)) }
                if let c = p.labs.crp { known = true; s += Swift.min(0.35, Swift.max(0, (c - 10) / 200)) }
                return known ? clamp01(s) : nil
            }
        ),
        DiseaseTemplate(
            id: "pancreatitis",
            name: "Acute Pancreatitis",
            system: "Digestive",
            focus: .upperAbdomen,
            synonyms: ["pancreatitis", "acute pancreatitis", "التهاب البنكرياس", "التهاب البنكرياس الحاد"],
            complaintKeywords: ["epigastric pain radiating to the back", "pain radiating to back", "الم في فم المعدة"],
            summary: "Digestive enzymes are activated inside the pancreas instead of the gut — most often because of a gallstone or alcohol — and start digesting the gland itself. It swells, becomes inflamed and can release toxins into the circulation.",
            mechanism: [
                "A gallstone or alcohol triggers premature enzyme activation.",
                "Trypsin digests pancreatic tissue (autodigestion).",
                "The gland swells; fluid leaks around it.",
                "Systemic inflammation raises heart and breathing rates."
            ],
            visualization: "The real pancreas swollen with hot, throbbing inflammation behind the stomach. Tip: hide the stomach or use a coronal cross-section.",
            symptoms: ["Severe epigastric pain radiating to the back", "Vomiting", "Fever", "Tachycardia"],
            effects: [
                .lesion(targets: "^Pancreas$", anchor: .point(structure: "^Pancreas$", rel: SIMD3(0.5, 0.5, 0.5)), kind: .inflammation, radius: 0.09),
                .enlarge(structures: "^Pancreas$", factor: 1.3),
                .heartRate(1.35), .respRate(1.3)
            ],
            severityEstimate: { p in
                guard let w = p.labs.wbc else { return nil }
                return clamp01((w - 9) / 12)
            }
        ),
        DiseaseTemplate(
            id: "lung-cancer",
            name: "Lung Cancer (Right Upper Lobe)",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["lung cancer", "bronchogenic carcinoma", "lung carcinoma", "lung mass", "lung tumor", "lung tumour", "nsclc", "sclc",
                       "سرطان الرئة", "ورم بالرئة", "ورم في الرئة", "كانسر الرئة"],
            complaintKeywords: ["weight loss", "hemoptysis", "haemoptysis", "chronic cough", "كحة بدم", "نقص الوزن"],
            summary: "Cells lining the airways of the right upper lobe — damaged by years of smoking — grow uncontrollably into a tumour that invades the surrounding lung and can spread to lymph nodes and distant organs.",
            mechanism: [
                "Carcinogens in smoke damage the DNA of bronchial cells.",
                "A malignant clone grows into a nodule.",
                "The tumour invades surrounding lung tissue.",
                "It can narrow an airway, bleed, or spread to lymph nodes."
            ],
            visualization: "A tumour mass inside the real right upper lobe, infiltrating the surrounding lung. Severity sets the tumour size.",
            symptoms: ["Persistent cough", "Coughing blood", "Weight loss", "Chest pain"],
            effects: [
                .mass(in: "^Superior lobe of right lung$", rel: SIMD3(0.35, 0.65, 0.6), radius: 0.018, tissue: .tumor, count: 1, onSurface: false),
                .lesion(targets: "^Superior lobe of right lung$", anchor: .point(structure: "^Superior lobe of right lung$", rel: SIMD3(0.35, 0.65, 0.6)),
                        kind: .tumor, radius: 0.04)
            ],
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "pneumothorax",
            name: "Pneumothorax (Right)",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["pneumothorax", "collapsed lung", "ptx", "tension pneumothorax", "استرواح صدري", "انهيار الرئة", "هواء في الصدر"],
            complaintKeywords: ["sudden chest pain", "sudden breathlessness", "tall thin", "الم مفاجئ في الصدر"],
            summary: "Air leaks into the pleural space around the right lung — from a ruptured bleb or an injury. The lung loses the negative pressure that keeps it expanded and collapses toward its root.",
            mechanism: [
                "A small bleb on the lung surface ruptures.",
                "Air enters the pleural space.",
                "The elastic lung recoils and collapses toward the hilum.",
                "Gas exchange falls; breathing and heart rate rise."
            ],
            visualization: "The real right lung lobes collapsed toward the hilum, leaving an air-filled space, with rapid shallow breathing.",
            symptoms: ["Sudden one-sided chest pain", "Breathlessness", "Fast heart rate"],
            effects: [
                .shrink(structures: "lobe of right lung$|right lung|Right main bronchus|Intermediate bronchus|Middle lobar bronchus", factor: 0.5,
                        toward: SIMD3(1.0, 0.65, 0.45)),
                .respRate(1.6), .heartRate(1.4), .breathingDepth(0.6)
            ],
            severityEstimate: { p in
                guard let o = p.spo2 else { return nil }
                return clamp01((98 - o) / 12)
            }
        ),
        DiseaseTemplate(
            id: "effusion",
            name: "Pleural Effusion (Left)",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["pleural effusion", "effusion", "hydrothorax", "مياه على الرئة", "ماء على الرئة", "انصباب جنبي"],
            complaintKeywords: ["breathlessness", "dull chest", "ضيق تنفس"],
            summary: "Fluid collects in the pleural space around the base of the left lung (from heart failure, infection or cancer). It compresses the lower lobe from below so that part of the lung cannot expand.",
            mechanism: [
                "Fluid production exceeds drainage in the pleural space.",
                "Fluid settles at the lung base by gravity.",
                "The lower lobe is compressed (compressive atelectasis).",
                "Breathing becomes faster and shallower."
            ],
            visualization: "Fluid layering in the base of the left pleural space with a meniscus, and a compressed left lower lobe.",
            symptoms: ["Breathlessness", "Dry cough", "Pleuritic chest pain"],
            effects: [
                .lesion(targets: "^Inferior lobe of left lung$", anchor: .point(structure: "^Inferior lobe of left lung$", rel: SIMD3(0.6, 0.0, 0.35)),
                        kind: .effusion, radius: 0.09),
                .shrink(structures: "^Inferior lobe of left lung$", factor: 0.8, toward: SIMD3(0.3, 1.0, 0.5)),
                .respRate(1.4), .breathingDepth(0.75)
            ],
            severityEstimate: { p in
                guard let o = p.spo2 else { return nil }
                return clamp01((97 - o) / 12)
            }
        ),
        DiseaseTemplate(
            id: "asthma",
            name: "Acute Asthma",
            system: "Respiratory",
            focus: .lungs,
            synonyms: ["asthma", "acute asthma", "asthma attack", "bronchospasm", "wheezing", "ربو", "الربو", "أزمة ربو", "حساسية صدر", "حساسية على الصدر"],
            complaintKeywords: ["wheeze", "wheezing", "chest tightness", "تزييق", "صفير"],
            summary: "The airways are chronically inflamed and over-reactive. A trigger makes the bronchial muscle constrict, the lining swell and mucus build up, so air — especially breathing out — has to squeeze through narrowed tubes.",
            mechanism: [
                "A trigger (allergen, cold air, infection) reaches the airways.",
                "Bronchial smooth muscle constricts (bronchospasm).",
                "The airway lining swells and produces thick mucus.",
                "Air is trapped; breathing becomes fast and laboured."
            ],
            visualization: "The real bronchial tree throbbing as it constricts, with fast, shallow breathing.",
            symptoms: ["Wheeze", "Breathlessness", "Chest tightness", "Cough at night"],
            effects: [
                .glow(structures: "bronch|^Trachea$"),
                .respRate(1.7), .breathingDepth(0.55), .heartRate(1.3)
            ],
            severityEstimate: { p in
                guard let o = p.spo2 else { return nil }
                return clamp01((97 - o) / 10)
            }
        ),
        DiseaseTemplate(
            id: "dvt",
            name: "Deep Vein Thrombosis (Left Leg)",
            system: "Cardiovascular",
            focus: .legs,
            synonyms: ["deep vein thrombosis", "dvt", "leg clot", "venous thrombosis", "جلطة في الرجل", "جلطة بالرجل", "جلطة في الساق", "جلطة وريدية"],
            complaintKeywords: ["calf swelling", "swollen calf", "leg swelling", "calf pain", "تورم في الرجل", "الم في السمانة"],
            summary: "A blood clot forms in the deep veins of the left leg — after immobility, surgery, pregnancy or a long flight. It blocks blood returning from the leg, so the calf swells and hurts. Part of it can break off and travel to the lungs.",
            mechanism: [
                "Slow flow, vessel injury and sticky blood (Virchow’s triad).",
                "A clot forms in the popliteal and femoral veins.",
                "Venous return from the leg is blocked.",
                "The calf becomes swollen, warm and painful.",
                "A fragment can embolise to the lungs (pulmonary embolism)."
            ],
            visualization: "A clot in the real left popliteal vein, the deep veins without flow and a swollen, oedematous left calf.",
            symptoms: ["One-sided calf swelling", "Calf pain", "Warmth and redness"],
            effects: [
                .occlusion(vessels: "^(Femoral|Popliteal) vein \\(left\\)$", clotIn: "^Popliteal vein \\(left\\)$", clotAt: SIMD3(0.5, 0.6, 0.5)),
                .lesion(targets: "gastrocnemius \\(left\\)$|^Soleus muscle \\(left\\)$",
                        anchor: .point(structure: "^Soleus muscle \\(left\\)$", rel: SIMD3(0.5, 0.6, 0.5)), kind: .fluid, radius: 0.09),
                .enlarge(structures: "gastrocnemius \\(left\\)$|^Soleus muscle \\(left\\)$", factor: 1.15),
                .legEdema(left: 1, right: 0)
            ],
            reveal: [.muscles, .veins],
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "aortic-stenosis",
            name: "Aortic Stenosis",
            system: "Cardiovascular",
            focus: .heart,
            synonyms: ["aortic stenosis", "calcific aortic stenosis", "aortic valve stenosis", "ضيق الصمام الاورطي", "ضيق الصمام الأورطي", "ضيق الاورطي"],
            complaintKeywords: ["exertional syncope", "syncope", "murmur", "اغماء", "دوخة مع المجهود"],
            summary: "The three leaflets of the aortic valve thicken and calcify with age, so the valve no longer opens fully. The left ventricle must generate much higher pressure to push blood through, and its wall thickens.",
            mechanism: [
                "Wear and inflammation deposit calcium on the valve leaflets.",
                "The leaflets stiffen; the valve opening narrows.",
                "The left ventricle pressure-overloads and hypertrophies.",
                "Less blood reaches the body on exertion → breathlessness, chest pain, fainting."
            ],
            visualization: "Calcium nodules on the real aortic valve leaflets, a thickened left ventricle and reduced forward flow. Tip: use a coronal cross-section to look inside the heart.",
            symptoms: ["Breathlessness on exertion", "Chest pain", "Fainting on effort"],
            effects: [
                .mass(in: "^(Left coronary|Right coronary|Non-coronary) leaflet$", rel: SIMD3(0.5, 0.5, 0.5), radius: 0.0028, tissue: .stone, count: 9, onSurface: true),
                .glow(structures: "^(Left coronary|Right coronary|Non-coronary) leaflet$"),
                .enlarge(structures: "^Left ventricle$", factor: 1.15),
                .circulation(0.7)
            ],
            involves: "^Ascending aorta|^Left atrium$",
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "fibroids",
            name: "Uterine Fibroids",
            system: "Reproductive",
            focus: .pelvis,
            synonyms: ["fibroids", "fibroid", "uterine fibroids", "leiomyoma", "myoma", "ليفي", "ورم ليفي", "اورام ليفية", "أورام ليفية", "ليفة بالرحم"],
            complaintKeywords: ["heavy periods", "menorrhagia", "pelvic pressure", "دورة غزيرة", "نزيف مع الدورة"],
            summary: "Benign growths of the uterine muscle (leiomyomas) develop under the influence of oestrogen. They enlarge and distort the uterus, causing heavy periods, pelvic pressure and sometimes fertility problems.",
            mechanism: [
                "A single smooth-muscle cell of the uterine wall proliferates.",
                "Oestrogen and progesterone drive the nodule’s growth.",
                "Several fibroids enlarge and distort the uterus.",
                "The larger lining surface bleeds more during periods."
            ],
            visualization: "Firm white fibroid nodules on the real uterus, which is enlarged. Tip: hide the skeleton to see the pelvis clearly.",
            symptoms: ["Heavy, prolonged periods", "Pelvic pressure", "Frequent urination", "Anaemia"],
            effects: [
                .mass(in: "^Uterus$", rel: SIMD3(0.5, 0.6, 0.5), radius: 0.011, tissue: .fibroid, count: 4, onSurface: true),
                .enlarge(structures: "^Uterus$|^Cervix of uterus$", factor: 1.3)
            ],
            reveal: [.organs],
            sex: .female,
            severityEstimate: { _ in nil }
        ),
        DiseaseTemplate(
            id: "ovarian-cyst",
            name: "Ovarian Cyst (Right)",
            system: "Reproductive",
            focus: .pelvis,
            synonyms: ["ovarian cyst", "ovary cyst", "functional cyst", "endometrioma", "pcos", "polycystic ovary",
                       "كيس على المبيض", "كيس بالمبيض", "تكيس المبايض", "تكيس"],
            complaintKeywords: ["pelvic pain", "lower abdominal pain", "الم في الحوض", "الم اسفل البطن"],
            summary: "A fluid-filled sac develops on the right ovary — usually a follicle that failed to release its egg. Most are harmless and resolve, but a large cyst can cause pain or twist the ovary (torsion).",
            mechanism: [
                "A follicle grows but does not rupture at ovulation.",
                "It keeps filling with fluid and becomes a cyst.",
                "The enlarging cyst stretches the ovarian capsule → pelvic pain.",
                "A large cyst risks rupture or ovarian torsion."
            ],
            visualization: "A translucent fluid-filled cyst on the real right ovary. Severity sets the cyst size.",
            symptoms: ["Pelvic pain", "Bloating", "Pain during intercourse", "Irregular periods"],
            effects: [
                .mass(in: "^Ovary \\(right\\)$", rel: SIMD3(0.5, 0.5, 0.6), radius: 0.02, tissue: .cyst, count: 1, onSurface: true),
                .glow(structures: "^Ovary \\(right\\)$")
            ],
            reveal: [.organs],
            sex: .female,
            severityEstimate: { _ in nil }
        )
    ]

    private static let byID: [String: DiseaseTemplate] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    static func template(id: String) -> DiseaseTemplate? {
        byID[id]
    }
}

enum DiagnosisMatcher {
    static func normalize(_ text: String) -> String {
        var s = text.lowercased().folding(options: [.diacriticInsensitive], locale: nil)
        // Arabic letter normalisation so spelling variants still match.
        let replacements: [(String, String)] = [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ة", "ه"), ("ى", "ي"), ("ـ", "")]
        for (from, to) in replacements { s = s.replacingOccurrences(of: from, with: to) }
        return s
    }

    private static func tokens(_ normalized: String) -> Set<String> {
        Set(normalized.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
    }

    /// Returns the template whose longest synonym appears in the text.
    static func match(_ text: String) -> DiseaseTemplate? {
        best(in: text, keywords: { $0.synonyms })
    }

    /// Conditions sharing a meaningful word with the text (e.g. "liver" → Liver Cirrhosis),
    /// for when no synonym matches exactly.
    static func related(_ text: String) -> [DiseaseTemplate] {
        let stop: Set<String> = ["acute", "chronic", "disease", "left", "right", "with", "syndrome", "lower", "upper", "pain", "مرض", "حاد", "مزمن"]
        func words(_ s: String) -> Set<String> {
            Set(tokens(normalize(s)).map { $0.hasPrefix("ال") && $0.count > 4 ? String($0.dropFirst(2)) : $0 }
                .filter { $0.count >= 3 && !stop.contains($0) })
        }
        let query = words(text)
        guard !query.isEmpty else { return [] }
        return DiseaseLibrary.all.filter { d in
            d.id != DiseaseLibrary.healthy.id && !words(([d.name] + d.synonyms + d.complaintKeywords).joined(separator: " ")).isDisjoint(with: query)
        }
    }

    /// Conditions suggested by the complaint (for the form's hint chips).
    static func suggestions(forComplaint text: String) -> [DiseaseTemplate] {
        let norm = normalize(text)
        guard !norm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let toks = tokens(norm)
        return DiseaseLibrary.all.filter { d in
            d.complaintKeywords.contains { hits(normalize($0), in: norm, tokens: toks) }
        }
    }

    private static func hits(_ keyword: String, in norm: String, tokens: Set<String>) -> Bool {
        // Short single words (e.g. "mi", "af") must match a whole word.
        if keyword.count <= 4 && !keyword.contains(" ") && !keyword.contains("-") {
            return tokens.contains(keyword)
        }
        return norm.contains(keyword)
    }

    private static func best(in text: String, keywords: (DiseaseTemplate) -> [String]) -> DiseaseTemplate? {
        let norm = normalize(text)
        guard !norm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let toks = tokens(norm)
        var winner: DiseaseTemplate?
        var bestLength = 0
        for d in DiseaseLibrary.all where d.id != DiseaseLibrary.healthy.id {
            for keyword in keywords(d) {
                let k = normalize(keyword)
                if k.count > bestLength && hits(k, in: norm, tokens: toks) {
                    winner = d
                    bestLength = k.count
                }
            }
        }
        return winner
    }
}
