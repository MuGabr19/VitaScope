import CoreGraphics
import XCTest
@testable import VitaScope

final class DiagnosisMatcherTests: XCTestCase {
    func testEnglishDiagnosisIsRecognised() {
        XCTAssertEqual(DiagnosisMatcher.match("Acute anterior STEMI")?.id, "myocardial-infarction")
        XCTAssertEqual(DiagnosisMatcher.match("community-acquired pneumonia, RLL")?.id, "pneumonia")
        XCTAssertEqual(DiagnosisMatcher.match("Decompensated liver cirrhosis")?.id, "liver-cirrhosis")
    }

    func testArabicDiagnosisIsRecognisedWithSpellingVariants() {
        XCTAssertEqual(DiagnosisMatcher.match("جلطة في القلب")?.id, "myocardial-infarction")
        // ة/ه and أ/ا variants must not matter.
        XCTAssertEqual(DiagnosisMatcher.match("جلطه القلب")?.id, "myocardial-infarction")
        XCTAssertEqual(DiagnosisMatcher.match("التهاب رئوى")?.id, "pneumonia")
    }

    func testShortAbbreviationsOnlyMatchWholeWords() {
        // "mi" must not match inside another word.
        XCTAssertNotEqual(DiagnosisMatcher.match("migraine")?.id, "myocardial-infarction")
        XCTAssertEqual(DiagnosisMatcher.match("acute MI")?.id, "myocardial-infarction")
    }

    func testUnknownTextIsNotMatched() {
        XCTAssertNil(DiagnosisMatcher.match("zzz qqq"))
        XCTAssertNil(DiagnosisMatcher.match("   "))
    }

    func testNormalisationFoldsArabicLetterForms() {
        XCTAssertEqual(DiagnosisMatcher.normalize("أإآ"), "ااا")
        XCTAssertEqual(DiagnosisMatcher.normalize("رئوية"), "رئويه")
    }
}

final class DiseaseLibraryTests: XCTestCase {
    func testConditionIDsAreUniqueAndLookupWorks() {
        let ids = DiseaseLibrary.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "duplicate condition ids")
        XCTAssertGreaterThan(ids.count, 100)
        for id in ids {
            XCTAssertEqual(DiseaseLibrary.template(id: id)?.id, id)
        }
    }

    func testEveryConditionHasArabicTitleAndStory() {
        for d in DiseaseLibrary.all where !d.story.isEmpty {
            XCTAssertFalse(d.title(.ar).isEmpty, d.id)
            for chapter in d.story {
                XCTAssertFalse(chapter.text(.ar).isEmpty, "\(d.id): empty Arabic chapter text")
                XCTAssert((0...1).contains(chapter.stage), "\(d.id): stage out of range")
            }
        }
    }

    func testSexSpecificConditions() {
        XCTAssertEqual(DiseaseLibrary.template(id: "ovarian-cyst")?.sex, .female)
    }
}

final class ClinicalScoreTests: XCTestCase {
    private func patient(bili: Double, alb: Double, inr: Double, cr: Double = 1, text: String = "") -> Patient {
        var p = Patient()
        p.labs.bilirubin = bili
        p.labs.albumin = alb
        p.labs.inr = inr
        p.labs.creatinine = cr
        p.complaint = text
        return p
    }

    func testChildPughClasses() {
        // 1 + 1 + 1 + 1 (no ascites) + 1 (no encephalopathy) = 5 → A
        let a = ClinicalScores.childPugh(patient(bili: 1, alb: 4, inr: 1.1))
        XCTAssertEqual(a?.points, 5)
        XCTAssertEqual(a?.category, "Class A")
        XCTAssertEqual(a?.assumptions.count, 2)
        // 2 + 2 + 2 + 2 (ascites) + 1 = 9 → B
        let b = ClinicalScores.childPugh(patient(bili: 2.5, alb: 3.0, inr: 2.0, text: "ascites"))
        XCTAssertEqual(b?.points, 9)
        XCTAssertEqual(b?.category, "Class B")
        // 3 + 3 + 3 + 3 + 3 = 15 → C
        let c = ClinicalScores.childPugh(patient(bili: 5, alb: 2.2, inr: 3, text: "tense ascites, coma"))
        XCTAssertEqual(c?.points, 15)
        XCTAssertEqual(c?.category, "Class C")
    }

    func testChildPughNeedsLabs() {
        XCTAssertNil(ClinicalScores.childPugh(Patient()))
    }

    func testMELDMatchesTheUNOSFormula() {
        // 3.78·ln 2 + 11.2·ln 1.5 + 9.57·ln 1.2 + 6.43 = 15.3 → 15
        XCTAssertEqual(ClinicalScores.meld(patient(bili: 2, alb: 3, inr: 1.5, cr: 1.2))?.points, 15)
        // Values below 1 are raised to 1, creatinine is capped at 4.
        XCTAssertEqual(ClinicalScores.meld(patient(bili: 0.5, alb: 3, inr: 0.9, cr: 0.6))?.points, 6)
        let capped = ClinicalScores.meld(patient(bili: 1, alb: 3, inr: 1, cr: 9))?.points
        XCTAssertEqual(capped, ClinicalScores.meld(patient(bili: 1, alb: 3, inr: 1, cr: 4))?.points)
    }

    func testCRB65() {
        var p = Patient()
        p.age = 70
        p.respiratoryRate = 32
        p.systolicBP = 120
        XCTAssertEqual(ClinicalScores.crb65(p).points, 2)
        p.complaint = "confused"
        p.systolicBP = 85
        XCTAssertEqual(ClinicalScores.crb65(p).points, 4)
    }
}

final class PatientTests: XCTestCase {
    func testBMIAndTypicalHeight() {
        var p = Patient()
        p.heightCm = 180
        p.weightKg = 81
        XCTAssertEqual(p.bmi ?? 0, 25, accuracy: 0.01)
        XCTAssertEqual(Patient.typicalHeight(age: 30, sex: .female), 162)
        XCTAssertLessThan(Patient.typicalHeight(age: 5, sex: .male), 120)
    }

    func testSummaryLineIsLocalised() {
        var p = Patient()
        p.age = 40
        p.sex = .female
        XCTAssertTrue(p.summaryLine(.ar).contains("أنثى"))
        XCTAssertTrue(p.summaryLine(.en).contains("Female"))
    }
}

final class SeverityScaleTests: XCTestCase {
    func testLabelPicksTheLevelReached() {
        let scale = SeverityScale(kind: "stage", levels: [
            .init(at: 0, en: "Mild", ar: "خفيف"),
            .init(at: 0.5, en: "Moderate", ar: "متوسط"),
            .init(at: 0.9, en: "Severe", ar: "شديد")
        ])
        XCTAssertEqual(scale.label(at: 0.2, .en), "Mild")
        XCTAssertEqual(scale.label(at: 0.5, .en), "Moderate")
        XCTAssertEqual(scale.label(at: 1, .ar), "شديد")
    }
}

@MainActor
final class LabelLayoutTests: XCTestCase {
    func testOverlappingCalloutsAreSeparated() {
        let labels = [StoryLabel(id: 0, text: "Left ventricle", anchor: .zero),
                      StoryLabel(id: 1, text: "LAD artery", anchor: .zero),
                      StoryLabel(id: 2, text: "Aorta", anchor: .zero)]
        let points: [Int: CGPoint] = [0: CGPoint(x: 100, y: 200), 1: CGPoint(x: 110, y: 205), 2: CGPoint(x: 400, y: 600)]
        let placed = ViewerModel.separated(points, labels: labels)
        XCTAssertEqual(placed.count, 3)
        let a = placed[0]!.text.y, b = placed[1]!.text.y
        XCTAssertGreaterThanOrEqual(abs(a - b), 28, "callouts still overlap")
        // Anchors stay on the structures; a label far from the others doesn't move.
        XCTAssertEqual(placed[1]!.anchor, CGPoint(x: 110, y: 205))
        XCTAssertEqual(placed[2]!.text, CGPoint(x: 400, y: 600))
    }
}

final class GeometryTests: XCTestCase {
    func testPolylineArcLength() {
        let line = Polyline([Vec3(0, 0, 0), Vec3(0, 1, 0)])
        XCTAssertEqual(line.length, 1, accuracy: 1e-5)
        XCTAssertEqual(line.point(at: 0.5).y, 0.5, accuracy: 1e-4)
        XCTAssertEqual(line.tangent(at: 0.5).y, 1, accuracy: 1e-4)
    }

    func testCenterlineOfATubeFollowsItsAxis() {
        // Points on a thin cylinder along y.
        var verts: [Vec3] = []
        for i in 0..<200 {
            let y = Float(i) / 200 * 0.3
            let a = Float(i) * 0.7
            verts.append(Vec3(cos(a) * 0.004, y, sin(a) * 0.004))
        }
        let line = Centerline.compute(verts)
        XCTAssertGreaterThan(line.count, 4)
        for p in line { XCTAssertLessThan(abs(p.x) + abs(p.z), 0.006) }
    }

    func testBoundsDistance() {
        let b = Bounds(lo: Vec3(0, 0, 0), hi: Vec3(1, 1, 1))
        XCTAssertEqual(b.distance(to: Vec3(0.5, 0.5, 0.5)), 0)
        XCTAssertEqual(b.distance(to: Vec3(2, 0.5, 0.5)), 1, accuracy: 1e-6)
    }
}

final class StudioEnvironmentTests: XCTestCase {
    func testEnvironmentImageIsBrightAboveAndDarkBelow() throws {
        let image = try XCTUnwrap(StudioEnvironment.makeImage(width: 64, height: 32))
        XCTAssertEqual(image.width, 64)
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        func brightness(row: Int) -> Int {
            (0..<64).reduce(0) { sum, x in
                let i = (row * 64 + x) * 4
                return sum + Int(data[i]) + Int(data[i + 1]) + Int(data[i + 2])
            }
        }
        XCTAssertGreaterThan(brightness(row: 6), brightness(row: 30))
    }
}
