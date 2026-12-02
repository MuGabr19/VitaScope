import SwiftUI

struct PatientFormView: View {
    @Environment(\.appLanguage) private var lang
    @Binding var patient: Patient
    @Binding var templateOverride: String?
    @Binding var scan: PatientScan?
    var onGenerate: () -> Void

    private var matched: DiseaseTemplate? { DiagnosisMatcher.match(patient.diagnosis) }
    private var suggestions: [DiseaseTemplate] { DiagnosisMatcher.suggestions(forComplaint: patient.complaint) }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "figure.stand")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text(lang.t("Enter what you know. Only age and diagnosis are required — everything else refines the 3D model.", "أدخل ما تعرفه. العمر والتشخيص فقط مطلوبان، وكل ما عداهما يحسّن دقة المجسم."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section(lang.t("Required", "مطلوب")) {
                Stepper(value: $patient.age, in: 0...110) {
                    HStack {
                        Text(lang.t("Age", "العمر"))
                        Spacer()
                        Text(lang.t("\(patient.age) years", "\(patient.age) سنة")).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Picker(lang.t("Sex", "النوع"), selection: $patient.sex) {
                    ForEach(Sex.allCases) { Text($0.title(lang)).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField(lang.t("Diagnosis, e.g. anterior STEMI", "التشخيص، مثلاً: جلطة قلبية أمامية"), text: $patient.diagnosis, axis: .vertical)
                    .lineLimit(1...3)
                matchRow
            }

            Section {
                TextField(lang.t("Chief complaint", "الشكوى الرئيسية"), text: $patient.complaint, axis: .vertical)
                    .lineLimit(2...4)
                if !suggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text(lang.t("Fits:", "يناسب:")).font(.caption).foregroundStyle(.secondary)
                            ForEach(suggestions) { d in
                                Button(d.title(lang)) { templateOverride = d.id }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }
                }
            } header: {
                Text(lang.t("Complaint", "الشكوى"))
            }

            Section {
                OptionalNumberField(title: lang.t("Height", "الطول"), unit: lang.t("cm", "سم"), value: $patient.heightCm)
                OptionalNumberField(title: lang.t("Weight", "الوزن"), unit: lang.t("kg", "كجم"), value: $patient.weightKg)
                if let bmi = patient.bmi {
                    LabeledContent(lang.t("BMI", "مؤشر كتلة الجسم"), value: String(format: "%.1f", bmi))
                }
            } header: {
                Text(lang.t("Body (optional)", "الجسم (اختياري)"))
            }

            Section {
                OptionalNumberField(title: lang.t("Heart rate", "معدل النبض"), unit: "bpm", value: $patient.heartRate)
                OptionalNumberField(title: lang.t("Respiratory rate", "معدل التنفس"), unit: "/min", value: $patient.respiratoryRate)
                OptionalNumberField(title: lang.t("Systolic BP", "الضغط الانقباضي"), unit: "mmHg", value: $patient.systolicBP)
                OptionalNumberField(title: lang.t("SpO₂", "تشبع الأكسجين"), unit: "%", value: $patient.spo2)
            } header: {
                Text(lang.t("Vitals (optional)", "العلامات الحيوية (اختياري)"))
            }

            Section {
                OptionalNumberField(title: "hs-Troponin", unit: "ng/L", value: $patient.labs.troponin)
                OptionalNumberField(title: "BNP", unit: "pg/mL", value: $patient.labs.bnp)
                OptionalNumberField(title: "WBC", unit: "×10⁹/L", value: $patient.labs.wbc)
                OptionalNumberField(title: "CRP", unit: "mg/L", value: $patient.labs.crp)
                OptionalNumberField(title: lang.t("Haemoglobin", "الهيموجلوبين"), unit: "g/dL", value: $patient.labs.hemoglobin)
                OptionalNumberField(title: "D-dimer", unit: "ng/mL", value: $patient.labs.dDimer)
            } header: {
                Text(lang.t("Labs (optional)", "التحاليل (اختياري)"))
            } footer: {
                Text(lang.t("Labs and vitals set the severity and the animated heart/breathing rates. Low SpO₂ shows cyanosis, low haemoglobin pallor.", "التحاليل والعلامات الحيوية تحدد شدة المرض ومعدل النبض والتنفس في المجسم. انخفاض الأكسجين يظهر زُرقة، وانخفاض الهيموجلوبين يظهر شحوبًا."))
            }

            Section {
                OptionalNumberField(title: lang.t("Bilirubin", "البيليروبين"), unit: "mg/dL", value: $patient.labs.bilirubin)
                OptionalNumberField(title: lang.t("Albumin", "الألبومين"), unit: "g/dL", value: $patient.labs.albumin)
                OptionalNumberField(title: "INR", unit: "", value: $patient.labs.inr)
                OptionalNumberField(title: lang.t("Creatinine", "الكرياتينين"), unit: "mg/dL", value: $patient.labs.creatinine)
            } header: {
                Text(lang.t("Liver & kidney (optional)", "الكبد والكلى (اختياري)"))
            } footer: {
                Text(lang.t("Used for Child-Pugh and MELD. Bilirubin above ~2.5 mg/dL shows jaundice.", "تُستخدم لحساب Child-Pugh وMELD. البيليروبين فوق 2.5 مجم/دسل تقريبًا يظهر صفارًا."))
            }

            Section(lang.t("Imaging notes (optional)", "ملاحظات الأشعة (اختياري)")) {
                TextField(lang.t("e.g. CXR: RLL consolidation", "مثلاً: أشعة صدر بها التهاب بالفص السفلي الأيمن"), text: $patient.imagingNotes, axis: .vertical)
                    .lineLimit(1...4)
            }

            ImagingSection(scan: $scan)

            Section {
                Picker(lang.t("3D template", "النموذج ثلاثي الأبعاد"), selection: $templateOverride) {
                    Text(lang.t("Automatic", "تلقائي")).tag(String?.none)
                    ForEach(DiseaseLibrary.all.filter { $0.sex == nil || $0.sex == patient.sex }) { d in
                        Text(d.title(lang)).tag(Optional(d.id))
                    }
                }
            } footer: {
                Text(lang.t("Automatic picks the template from the diagnosis text (English or Arabic).", "الاختيار التلقائي يحدد النموذج من نص التشخيص (عربي أو إنجليزي)."))
            }

            Section {
                Button(action: onGenerate) {
                    Label(lang.t("Generate 3D Patient", "إنشاء المريض ثلاثي الأبعاد"), systemImage: "cube.transparent")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                Disclaimer()
            }
        }
        .navigationTitle(lang.t("Patient case", "حالة مريض"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(Patient.samples) { sample in
                        Button(sample.title) {
                            patient = sample.patient
                            templateOverride = nil
                        }
                    }
                    Divider()
                    Button(lang.t("Clear form", "مسح البيانات"), role: .destructive) {
                        patient = Patient()
                        templateOverride = nil
                    }
                } label: {
                    Label(lang.t("Samples", "أمثلة"), systemImage: "list.bullet.clipboard")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var matchRow: some View {
        if let override = templateOverride, let d = DiseaseLibrary.template(id: override) {
            Label(lang.t("Template: \(d.name) (manual)", "النموذج: \(d.title(lang)) (يدوي)"), systemImage: "hand.point.up.left")
                .font(.footnote).foregroundStyle(Theme.accent)
        } else if let m = matched {
            Label(lang.t("Recognised: \(m.name)", "تم التعرف على: \(m.title(lang))"), systemImage: "checkmark.seal.fill")
                .font(.footnote).foregroundStyle(.green)
        } else if !patient.diagnosis.trimmingCharacters(in: .whitespaces).isEmpty {
            let related = DiagnosisMatcher.related(patient.diagnosis).filter { $0.sex == nil || $0.sex == patient.sex }
            if related.isEmpty {
                Label(lang.t("Not in the 3D library yet — a healthy baseline will be shown. Pick a template below.", "غير موجود في المكتبة بعد — سيظهر جسم سليم. اختر نموذجًا من الأسفل."),
                      systemImage: "questionmark.circle")
                    .font(.footnote).foregroundStyle(.orange)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label(lang.t("No exact match. Did you mean:", "لا يوجد تطابق تام. هل تقصد:"), systemImage: "questionmark.circle")
                        .font(.footnote).foregroundStyle(.orange)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(related) { d in
                                Button(d.title(lang)) { templateOverride = d.id }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A numeric text field bound to an optional value (empty = unknown).
struct OptionalNumberField: View {
    let title: String
    let unit: String
    @Binding var value: Double?
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("—", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 100)
                .onChange(of: text) { _, new in
                    let parsed = Double(new.replacingOccurrences(of: ",", with: "."))
                    if parsed != value { value = parsed }
                }
            Text(unit)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
        }
        .onAppear { text = Self.format(value) }
        .onChange(of: value) { _, new in
            if Double(text.replacingOccurrences(of: ",", with: ".")) != new { text = Self.format(new) }
        }
    }

    private static func format(_ v: Double?) -> String {
        guard let v else { return "" }
        return v.rounded() == v ? String(Int(v)) : String(v)
    }
}
