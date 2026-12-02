import SwiftUI

struct PatientFormView: View {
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
                    Text("Enter what you know. Only age and diagnosis are required — everything else refines the 3D model.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("Required") {
                Stepper(value: $patient.age, in: 0...110) {
                    HStack {
                        Text("Age")
                        Spacer()
                        Text("\(patient.age) years").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Picker("Sex", selection: $patient.sex) {
                    ForEach(Sex.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField("Diagnosis, e.g. anterior STEMI", text: $patient.diagnosis, axis: .vertical)
                    .lineLimit(1...3)
                matchRow
            }

            Section {
                TextField("Chief complaint", text: $patient.complaint, axis: .vertical)
                    .lineLimit(2...4)
                if !suggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text("Fits:").font(.caption).foregroundStyle(.secondary)
                            ForEach(suggestions) { d in
                                Button(d.name) { templateOverride = d.id }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }
                }
            } header: {
                Text("Complaint")
            }

            Section {
                OptionalNumberField(title: "Height", unit: "cm", value: $patient.heightCm)
                OptionalNumberField(title: "Weight", unit: "kg", value: $patient.weightKg)
                if let bmi = patient.bmi {
                    LabeledContent("BMI", value: String(format: "%.1f", bmi))
                }
            } header: {
                Text("Body (optional)")
            }

            Section {
                OptionalNumberField(title: "Heart rate", unit: "bpm", value: $patient.heartRate)
                OptionalNumberField(title: "Respiratory rate", unit: "/min", value: $patient.respiratoryRate)
                OptionalNumberField(title: "Systolic BP", unit: "mmHg", value: $patient.systolicBP)
                OptionalNumberField(title: "SpO₂", unit: "%", value: $patient.spo2)
            } header: {
                Text("Vitals (optional)")
            }

            Section {
                OptionalNumberField(title: "hs-Troponin", unit: "ng/L", value: $patient.labs.troponin)
                OptionalNumberField(title: "BNP", unit: "pg/mL", value: $patient.labs.bnp)
                OptionalNumberField(title: "WBC", unit: "×10⁹/L", value: $patient.labs.wbc)
                OptionalNumberField(title: "CRP", unit: "mg/L", value: $patient.labs.crp)
                OptionalNumberField(title: "Haemoglobin", unit: "g/dL", value: $patient.labs.hemoglobin)
                OptionalNumberField(title: "D-dimer", unit: "ng/mL", value: $patient.labs.dDimer)
            } header: {
                Text("Labs (optional)")
            } footer: {
                Text("Labs and vitals set the severity and the animated heart/breathing rates. Low SpO₂ shows cyanosis, low haemoglobin pallor.")
            }

            Section {
                OptionalNumberField(title: "Bilirubin", unit: "mg/dL", value: $patient.labs.bilirubin)
                OptionalNumberField(title: "Albumin", unit: "g/dL", value: $patient.labs.albumin)
                OptionalNumberField(title: "INR", unit: "", value: $patient.labs.inr)
                OptionalNumberField(title: "Creatinine", unit: "mg/dL", value: $patient.labs.creatinine)
            } header: {
                Text("Liver & kidney (optional)")
            } footer: {
                Text("Used for Child-Pugh and MELD. Bilirubin above ~2.5 mg/dL shows jaundice.")
            }

            Section("Imaging notes (optional)") {
                TextField("e.g. CXR: RLL consolidation", text: $patient.imagingNotes, axis: .vertical)
                    .lineLimit(1...4)
            }

            ImagingSection(scan: $scan)

            Section {
                Picker("3D template", selection: $templateOverride) {
                    Text("Automatic").tag(String?.none)
                    ForEach(DiseaseLibrary.all.filter { $0.sex == nil || $0.sex == patient.sex }) { d in
                        Text(d.name).tag(Optional(d.id))
                    }
                }
            } footer: {
                Text("Automatic picks the template from the diagnosis text (English or Arabic).")
            }

            Section {
                Button(action: onGenerate) {
                    Label("Generate 3D Patient", systemImage: "cube.transparent")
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
        .navigationTitle("VitaScope")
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
                    Button("Clear form", role: .destructive) {
                        patient = Patient()
                        templateOverride = nil
                    }
                } label: {
                    Label("Samples", systemImage: "list.bullet.clipboard")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var matchRow: some View {
        if let override = templateOverride, let d = DiseaseLibrary.template(id: override) {
            Label("Template: \(d.name) (manual)", systemImage: "hand.point.up.left")
                .font(.footnote).foregroundStyle(Theme.accent)
        } else if let m = matched {
            Label("Recognised: \(m.name)", systemImage: "checkmark.seal.fill")
                .font(.footnote).foregroundStyle(.green)
        } else if !patient.diagnosis.trimmingCharacters(in: .whitespaces).isEmpty {
            let related = DiagnosisMatcher.related(patient.diagnosis).filter { $0.sex == nil || $0.sex == patient.sex }
            if related.isEmpty {
                Label("Not in the 3D library yet — a healthy baseline will be shown. Pick a template below.",
                      systemImage: "questionmark.circle")
                    .font(.footnote).foregroundStyle(.orange)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label("No exact match. Did you mean:", systemImage: "questionmark.circle")
                        .font(.footnote).foregroundStyle(.orange)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(related) { d in
                                Button(d.name) { templateOverride = d.id }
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
