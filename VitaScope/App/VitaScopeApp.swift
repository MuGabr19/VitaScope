import SwiftUI

@main
struct VitaScopeApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @State private var patient = Patient()
    @State private var templateOverride: String?
    @State private var scan: PatientScan?
    @State private var viewer: ViewerModel?
    @State private var showPatientCase = false
    @State private var language: AppLanguage = .current

    var body: some View {
        NavigationStack {
            LibraryView(language: $language, onOpen: open, onPatientCase: { showPatientCase = true })
                .navigationDestination(isPresented: $showPatientCase) {
                    PatientFormView(patient: $patient, templateOverride: $templateOverride, scan: $scan) {
                        viewer = ViewerModel(patient: patient, overrideID: templateOverride, scan: scan)
                    }
                }
        }
        .appLanguage(language)
        .onChange(of: language) { _, new in UserDefaults.standard.set(new.rawValue, forKey: "language") }
        .fullScreenCover(item: $viewer, onDismiss: { language = .current }) { model in
            ViewerScreen(model: model)
        }
        .task {
            // Parse the anatomy while the user browses, so opening a condition is quick.
            // (after the first screen is up, so launch stays instant).
            AnatomyStore.shared.prefetch(after: .milliseconds(LaunchOptions.sampleID == nil ? 700 : 0))
            Task { await MaterialLibrary.prepare() }
            Task { _ = await StudioEnvironment.resource() }
            guard let id = LaunchOptions.sampleID, viewer == nil else { return }
            if let sample = Patient.samples.first(where: { $0.id == id }) {
                patient = sample.patient
                viewer = ViewerModel(patient: patient, overrideID: nil, scan: nil)
            } else if let d = DiseaseLibrary.template(id: id) {
                open(d)
            }
        }
    }

    /// Opens a condition from the library for a typical adult of the right sex.
    private func open(_ d: DiseaseTemplate) {
        var p = Patient()
        if let sex = d.sex { p.sex = sex }
        viewer = ViewerModel(patient: p, overrideID: d.id, scan: nil)
    }
}

enum Theme {
    static let accent = Color(red: 0.20, green: 0.85, blue: 0.80)
    static let sceneBackground = UIColor(red: 0.035, green: 0.045, blue: 0.075, alpha: 1)
}
