import Foundation

enum Sex: String, CaseIterable, Identifiable, Codable {
    case male = "Male"
    case female = "Female"
    var id: String { rawValue }
}

struct LabResults: Codable, Equatable {
    /// High-sensitivity cardiac troponin (ng/L)
    var troponin: Double?
    /// B-type natriuretic peptide (pg/mL)
    var bnp: Double?
    /// White blood cell count (×10⁹/L)
    var wbc: Double?
    /// C-reactive protein (mg/L)
    var crp: Double?
    /// Total bilirubin (mg/dL)
    var bilirubin: Double?
    /// Serum albumin (g/dL)
    var albumin: Double?
    /// International normalised ratio
    var inr: Double?
    /// Serum creatinine (mg/dL)
    var creatinine: Double?
    /// Haemoglobin (g/dL)
    var hemoglobin: Double?
    /// D-dimer (ng/mL FEU)
    var dDimer: Double?
}

/// Everything except age and diagnosis is optional — the visualisation
/// falls back to age/sex-typical values for anything that is missing.
struct Patient: Codable, Equatable {
    var age: Int = 45
    var sex: Sex = .male
    var heightCm: Double?
    var weightKg: Double?
    var heartRate: Double?
    var respiratoryRate: Double?
    var systolicBP: Double?
    var spo2: Double?
    var complaint: String = ""
    var diagnosis: String = ""
    var labs = LabResults()
    var imagingNotes: String = ""

    var bmi: Double? {
        guard let h = heightCm, let w = weightKg, h > 30 else { return nil }
        let m = h / 100
        return w / (m * m)
    }

    var effectiveHeightCm: Double { heightCm ?? Self.typicalHeight(age: age, sex: sex) }

    static func typicalHeight(age: Int, sex: Sex) -> Double {
        switch age {
        case ..<1: return 68
        case 1..<13: return 75 + Double(age) * 6.3
        case 13..<18: return sex == .male ? 158 + Double(age - 13) * 3.4 : 154 + Double(age - 13) * 1.6
        default: return sex == .male ? 175 : 162
        }
    }

    /// Typical resting heart rate for the age group (bpm).
    var baselineHeartRate: Double {
        switch age {
        case ..<1: return 125
        case 1..<6: return 105
        case 6..<12: return 90
        case 12..<18: return 80
        default: return 72
        }
    }

    /// Typical resting respiratory rate for the age group (breaths/min).
    var baselineRespRate: Double {
        switch age {
        case ..<1: return 38
        case 1..<6: return 26
        case 6..<12: return 20
        case 12..<18: return 17
        default: return 14
        }
    }

    func summaryLine(_ lang: AppLanguage) -> String {
        var parts = [lang.t("\(age) y", "\(age) سنة"), sex.title(lang)]
        if let bmi { parts.append(lang.t("BMI", "كتلة") + String(format: " %.0f", bmi)) }
        return parts.joined(separator: " • ")
    }
}

struct PatientSample: Identifiable {
    let id: String
    let title: String
    let patient: Patient
}

extension Patient {
    static let samples: [PatientSample] = {
        var mi = Patient()
        mi.age = 58; mi.sex = .male; mi.heightCm = 176; mi.weightKg = 92
        mi.heartRate = 104; mi.respiratoryRate = 20; mi.systolicBP = 150; mi.spo2 = 95
        mi.complaint = "Crushing chest pain radiating to the left arm for 2 hours, sweating"
        mi.diagnosis = "Acute anterior STEMI"
        mi.labs.troponin = 2400

        var pneumonia = Patient()
        pneumonia.age = 34; pneumonia.sex = .female; pneumonia.heightCm = 165; pneumonia.weightKg = 60
        pneumonia.heartRate = 108; pneumonia.respiratoryRate = 26; pneumonia.spo2 = 91
        pneumonia.complaint = "Fever, productive cough and right-sided chest pain for 4 days"
        pneumonia.diagnosis = "Right lower lobe pneumonia"
        pneumonia.labs.wbc = 17; pneumonia.labs.crp = 160

        var hf = Patient()
        hf.age = 71; hf.sex = .male; hf.heightCm = 170; hf.weightKg = 88
        hf.heartRate = 98; hf.respiratoryRate = 24; hf.spo2 = 92
        hf.complaint = "Breathlessness on exertion, orthopnea, swollen ankles"
        hf.diagnosis = "Congestive heart failure, dilated cardiomyopathy"
        hf.labs.bnp = 1800

        var af = Patient()
        af.age = 66; af.sex = .female
        af.heartRate = 138
        af.complaint = "Palpitations and dizziness since this morning"
        af.diagnosis = "Atrial fibrillation with rapid ventricular response"

        var copd = Patient()
        copd.age = 68; copd.sex = .male; copd.heightCm = 172; copd.weightKg = 61
        copd.respiratoryRate = 24; copd.spo2 = 88
        copd.complaint = "Chronic cough and progressive dyspnea, 40 pack-year smoker"
        copd.diagnosis = "COPD – emphysema"

        var htn = Patient()
        htn.age = 55; htn.sex = .female; htn.heightCm = 160; htn.weightKg = 84
        htn.systolicBP = 182
        htn.complaint = "Headaches and exertional breathlessness"
        htn.diagnosis = "Long-standing hypertension with LVH"

        var stroke = Patient()
        stroke.age = 72; stroke.sex = .male; stroke.heightCm = 174; stroke.weightKg = 80
        stroke.heartRate = 112; stroke.systolicBP = 176
        stroke.complaint = "Sudden right-sided weakness, facial droop and difficulty speaking for 1 hour"
        stroke.diagnosis = "Acute ischemic stroke, left MCA territory"

        var pe = Patient()
        pe.age = 41; pe.sex = .female; pe.heightCm = 168; pe.weightKg = 74
        pe.heartRate = 124; pe.respiratoryRate = 28; pe.spo2 = 89
        pe.complaint = "Sudden shortness of breath and pleuritic chest pain after a long flight; swollen left calf"
        pe.diagnosis = "Pulmonary embolism"
        pe.labs.dDimer = 3800

        var cirrhosis = Patient()
        cirrhosis.age = 59; cirrhosis.sex = .male; cirrhosis.heightCm = 171; cirrhosis.weightKg = 70
        cirrhosis.heartRate = 92
        cirrhosis.complaint = "Yellow eyes, abdominal swelling (ascites) and fatigue"
        cirrhosis.diagnosis = "Liver cirrhosis (post-hepatitis C)"
        cirrhosis.labs.bilirubin = 3.4; cirrhosis.labs.albumin = 2.7; cirrhosis.labs.inr = 1.9
        cirrhosis.labs.creatinine = 1.1; cirrhosis.labs.hemoglobin = 10.8

        return [
            PatientSample(id: "stroke", title: "Stroke (left MCA)", patient: stroke),
            PatientSample(id: "pe", title: "Pulmonary embolism", patient: pe),
            PatientSample(id: "cirrhosis", title: "Liver cirrhosis", patient: cirrhosis),
            PatientSample(id: "mi", title: "Heart attack (STEMI)", patient: mi),
            PatientSample(id: "pneumonia", title: "Pneumonia", patient: pneumonia),
            PatientSample(id: "hf", title: "Heart failure", patient: hf),
            PatientSample(id: "af", title: "Atrial fibrillation", patient: af),
            PatientSample(id: "copd", title: "COPD / Emphysema", patient: copd),
            PatientSample(id: "htn", title: "Hypertensive heart", patient: htn)
        ]
    }()
}
