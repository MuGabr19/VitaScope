import Foundation

/// Validated bedside scores computed from whatever the user entered.
/// Each returns nil when its required inputs are missing.
enum ClinicalScores {
    struct Result: Identifiable {
        let id: String
        let name: String
        let points: Int
        let category: String
        let detail: String
        /// Parts of the score that were assumed rather than entered.
        var assumptions: [String] = []
    }

    private static func mentions(_ p: Patient, _ words: [String]) -> Bool {
        let text = DiagnosisMatcher.normalize(p.complaint + " " + p.diagnosis + " " + p.imagingNotes)
        return words.contains { text.contains(DiagnosisMatcher.normalize($0)) }
    }

    /// Child-Turcotte-Pugh (cirrhosis). Needs bilirubin, albumin and INR;
    /// ascites and encephalopathy are read from the complaint/diagnosis text.
    static func childPugh(_ p: Patient) -> Result? {
        guard let bili = p.labs.bilirubin, let alb = p.labs.albumin, let inr = p.labs.inr else { return nil }
        var pts = 0
        pts += bili < 2 ? 1 : bili <= 3 ? 2 : 3
        pts += alb > 3.5 ? 1 : alb >= 2.8 ? 2 : 3
        pts += inr < 1.7 ? 1 : inr <= 2.3 ? 2 : 3
        var assumed: [String] = []
        if mentions(p, ["tense ascites", "massive ascites", "refractory ascites"]) {
            pts += 3
        } else if mentions(p, ["ascites", "abdominal swelling", "distension", "استسقاء", "انتفاخ البطن"]) {
            pts += 2
        } else {
            pts += 1
            assumed.append("no ascites")
        }
        if mentions(p, ["coma", "grade 3", "grade 4", "غيبوبة"]) {
            pts += 3
        } else if mentions(p, ["confusion", "encephalopathy", "asterixis", "drowsy", "تشوش", "لخبطة"]) {
            pts += 2
        } else {
            pts += 1
            assumed.append("no encephalopathy")
        }
        let cls = pts <= 6 ? "A" : pts <= 9 ? "B" : "C"
        let survival = cls == "A" ? "1-year survival ≈ 100%" : cls == "B" ? "1-year survival ≈ 80%" : "1-year survival ≈ 45%"
        return Result(id: "child-pugh", name: "Child-Pugh", points: pts, category: "Class \(cls)", detail: survival, assumptions: assumed)
    }

    /// MELD (original UNOS formula). Needs bilirubin, INR and creatinine.
    static func meld(_ p: Patient) -> Result? {
        guard let bili = p.labs.bilirubin, let inr = p.labs.inr, let cr = p.labs.creatinine else { return nil }
        let b = max(bili, 1), i = max(inr, 1), c = min(max(cr, 1), 4)
        let score = Int((3.78 * log(b) + 11.2 * log(i) + 9.57 * log(c) + 6.43).rounded())
        let mortality: String
        switch score {
        case ..<10: mortality = "3-month mortality ≈ 2%"
        case 10..<20: mortality = "3-month mortality ≈ 6%"
        case 20..<30: mortality = "3-month mortality ≈ 20%"
        case 30..<40: mortality = "3-month mortality ≈ 53%"
        default: mortality = "3-month mortality ≈ 71%"
        }
        return Result(id: "meld", name: "MELD", points: score, category: score >= 15 ? "Transplant referral" : "Monitor", detail: mortality)
    }

    /// CRB-65 (community-acquired pneumonia, no urea needed).
    static func crb65(_ p: Patient) -> Result {
        var pts = 0
        var assumed: [String] = []
        if mentions(p, ["confusion", "confused", "disoriented", "تشوش"]) { pts += 1 }
        if let rr = p.respiratoryRate { if rr >= 30 { pts += 1 } } else { assumed.append("RR < 30") }
        if let sbp = p.systolicBP { if sbp < 90 { pts += 1 } } else { assumed.append("SBP ≥ 90") }
        if p.age >= 65 { pts += 1 }
        let category = pts == 0 ? "Low risk – home treatment" : pts <= 2 ? "Intermediate – consider admission" : "High risk – urgent admission"
        let mortality = pts == 0 ? "30-day mortality ≈ 1%" : pts <= 2 ? "30-day mortality ≈ 8%" : "30-day mortality ≈ 31%"
        return Result(id: "crb65", name: "CRB-65", points: pts, category: category, detail: mortality, assumptions: assumed)
    }

    /// Scores relevant to a condition.
    static func scores(for diseaseID: String, patient p: Patient) -> [Result] {
        switch diseaseID {
        case "cirrhosis", "liver-cirrhosis": return [childPugh(p), meld(p)].compactMap { $0 }
        case "pneumonia", "covid-19-pneumonia": return [crb65(p)]
        default: return []
        }
    }
}
