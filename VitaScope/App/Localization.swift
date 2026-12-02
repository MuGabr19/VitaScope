import SwiftUI

// Interface language for every screen. Disease content carries its own Arabic and English text
// (LocalizedText); everything the app itself shows is translated here or inline with `lang.t(en, ar)`.

private struct AppLanguageKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .current
}

extension EnvironmentValues {
    /// The interface language chosen in the app (independent of the device language).
    var appLanguage: AppLanguage {
        get { self[AppLanguageKey.self] }
        set { self[AppLanguageKey.self] = newValue }
    }
}

extension View {
    /// Sets the interface language and the matching reading direction.
    func appLanguage(_ lang: AppLanguage) -> some View {
        environment(\.appLanguage, lang)
            .environment(\.layoutDirection, lang.isRTL ? .rightToLeft : .leftToRight)
    }
}

extension AnatomyLayer {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .skin: return lang.t("Skin", "الجلد")
        case .muscles: return lang.t("Muscles", "العضلات")
        case .skeleton: return lang.t("Skeleton", "الهيكل العظمي")
        case .organs: return lang.t("Organs", "الأعضاء")
        case .arteries: return lang.t("Arteries", "الشرايين")
        case .veins: return lang.t("Veins", "الأوردة")
        case .nerves: return lang.t("Nervous", "الأعصاب")
        case .scan: return lang.t("Patient scan", "أشعة المريض")
        }
    }
}

extension LayerPreset {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .standard: return lang.t("Default", "الافتراضي")
        case .fullBody: return lang.t("Full", "كامل")
        case .skeleton: return lang.t("Bones", "العظام")
        case .circulation: return lang.t("Blood", "الدورة الدموية")
        case .organs: return lang.t("Organs", "الأعضاء")
        case .nervous: return lang.t("Nerves", "الأعصاب")
        }
    }
}

extension ClipMode {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .off: return lang.t("Off", "إيقاف")
        case .axial: return lang.t("Axial", "محوري")
        case .coronal: return lang.t("Coronal", "تاجي")
        case .sagittal: return lang.t("Sagittal", "سهمي")
        }
    }
}

extension FocusRegion {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .body: return lang.t("Body", "الجسم كله")
        case .head: return lang.t("Head", "الرأس")
        case .chest: return lang.t("Chest", "الصدر")
        case .heart: return lang.t("Heart", "القلب")
        case .lungs: return lang.t("Lungs", "الرئتان")
        case .upperAbdomen: return lang.t("Upper abd.", "أعلى البطن")
        case .abdomen: return lang.t("Abdomen", "البطن")
        case .pelvis: return lang.t("Pelvis", "الحوض")
        case .legs: return lang.t("Legs", "الساقان")
        }
    }
}

extension Sex {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .male: return lang.t("Male", "ذكر")
        case .female: return lang.t("Female", "أنثى")
        }
    }
}

extension ScanPlane {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .axial: return lang.t("Axial", "محوري")
        case .coronal: return lang.t("Coronal", "تاجي")
        case .sagittal: return lang.t("Sagittal", "سهمي")
        }
    }
}

extension ScanStructure {
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .body: return lang.t("Body surface", "سطح الجسم")
        case .bone: return lang.t("Bones", "العظام")
        case .lungs: return lang.t("Lungs & airways", "الرئتان والممرات الهوائية")
        case .custom: return lang.t("Custom threshold", "عتبة مخصصة")
        }
    }
}

extension Tissue {
    /// Tissue type shown under a structure's name.
    func title(_ lang: AppLanguage) -> String {
        guard lang == .ar else { return title }
        switch self {
        case .skin: return "جلد"
        case .muscle: return "عضلة"
        case .tendon: return "وتر"
        case .diaphragm: return "الحجاب الحاجز"
        case .bone: return "عظم"
        case .cartilage: return "غضروف"
        case .tooth: return "سن"
        case .heartMuscle: return "عضلة القلب"
        case .atrium: return "أذين"
        case .valve: return "صمام"
        case .lung: return "رئة"
        case .airway: return "مجرى هوائي"
        case .liver: return "كبد"
        case .kidney: return "كلية"
        case .spleen: return "طحال"
        case .pancreas: return "بنكرياس"
        case .stomach: return "معدة"
        case .intestine: return "أمعاء"
        case .gland: return "غدة"
        case .organ: return "عضو"
        case .bladder: return "مثانة"
        case .gallbladder: return "مرارة"
        case .artery: return "شريان"
        case .coronary: return "شريان تاجي"
        case .pulmonaryArtery: return "شريان رئوي"
        case .vein: return "وريد"
        case .pulmonaryVein: return "وريد رئوي"
        case .nerve: return "عصب"
        case .brain: return "مخ"
        case .csf: return "سائل دماغي شوكي"
        case .eye: return "عين"
        case .uterus: return "رحم"
        case .ovary: return "مبيض"
        case .clot: return "جلطة"
        case .plaque: return "ترسّب دهني"
        case .bulla: return "فقاعة هوائية"
        case .stone: return "حصوة"
        case .cyst: return "كيس"
        case .tumor: return "ورم"
        case .hematoma: return "تجمّع دموي"
        case .fibroid: return "ورم ليفي"
        case .varix: return "دوالي"
        case .ascites: return "استسقاء"
        case .abscess: return "خُرّاج"
        case .polyp: return "سليلة"
        case .nodule: return "عُقيدة"
        case .lymphNode: return "عقدة ليمفاوية"
        case .scan: return "أشعة"
        }
    }
}
