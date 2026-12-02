import SwiftUI
import UniformTypeIdentifiers

// MARK: - Slice viewer

/// Scrollable axial / coronal / sagittal viewer with CT window presets.
struct SliceViewer: View {
    @Environment(\.appLanguage) private var lang
    let volume: DICOMVolume
    @State private var plane: ScanPlane = .axial
    @State private var fraction: Double = 0.5
    @State private var window: WindowPreset
    @State private var mrWidth: Double
    @State private var mrCenter: Double

    init(volume: DICOMVolume) {
        self.volume = volume
        _window = State(initialValue: volume.defaultWindow)
        _mrWidth = State(initialValue: volume.defaultWindow.width)
        _mrCenter = State(initialValue: volume.defaultWindow.center)
    }

    private var index: Int {
        let n = volume.sliceCount(plane)
        return min(n - 1, max(0, Int(fraction * Double(n - 1))))
    }

    private var activeWindow: WindowPreset {
        volume.isCT ? window : WindowPreset(id: "Custom", center: mrCenter, width: mrWidth)
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker(lang.t("Plane", "المستوى"), selection: $plane) {
                ForEach(ScanPlane.allCases) { Text($0.title(lang)).tag($0) }
            }
            .pickerStyle(.segmented)

            ZStack {
                Color.black
                if let image = volume.image(plane, index: index, window: activeWindow) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(volume.aspect(plane), contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 320)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topLeading) {
                Text("\(plane.title(lang)) \(index + 1)/\(volume.sliceCount(plane))")
                    .font(.caption2.monospacedDigit())
                    .padding(6)
                    .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    .padding(8)
            }

            HStack {
                Image(systemName: "square.stack.3d.down.right").foregroundStyle(.secondary)
                Slider(value: $fraction, in: 0...1)
            }

            if volume.isCT {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(WindowPreset.ct) { w in
                            Button(w.id) { window = w }
                                .buttonStyle(.bordered)
                                .tint(w == window ? Theme.accent : .gray)
                                .controlSize(.small)
                        }
                    }
                }
            } else {
                let range = volume.valueRange
                VStack(alignment: .leading, spacing: 2) {
                    Text(lang.t("Level", "المستوى")).font(.caption)
                    Slider(value: $mrCenter, in: range.0...max(range.1, range.0 + 1))
                    Text(lang.t("Width", "العرض")).font(.caption)
                    Slider(value: $mrWidth, in: 1...max(range.1 - range.0, 2))
                }
            }
        }
    }
}

// MARK: - DICOM import

/// Folder → series list → volume → slices + on-device 3D reconstruction.
struct DICOMImportSheet: View {
    @Environment(\.appLanguage) private var lang
    let folder: URL
    var onAttach: (PatientScan) -> Void
    @Environment(\.dismiss) private var dismiss

    enum Stage { case scanning, choose([DICOMSeriesInfo]), loading(Double), ready(DICOMVolume), building(Double), failed(String) }
    @State private var stage: Stage = .scanning
    @State private var structures: Set<ScanStructure> = [.body, .bone, .lungs]
    @State private var threshold: Double = 300

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding()
            }
            .navigationTitle(lang.t("Patient imaging", "أشعة المريض"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(lang.t("Close", "إغلاق")) { dismiss() } } }
        }
        .task { await scan() }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .scanning:
            ProgressView(lang.t("Reading DICOM files…", "جارٍ قراءة ملفات DICOM…")).frame(maxWidth: .infinity, minHeight: 200)
        case .choose(let series):
            Text(lang.t("Choose a series", "اختر سلسلة")).font(.headline)
            ForEach(series) { s in
                Button {
                    Task { await load(s) }
                } label: {
                    HStack {
                        Image(systemName: "square.stack.3d.up").foregroundStyle(Theme.accent)
                        VStack(alignment: .leading) {
                            Text(s.description).foregroundStyle(.primary)
                            Text("\(s.modality) • \(s.count) \(lang.t("images", "صورة"))\(s.bodyPart.isEmpty ? "" : " • \(s.bodyPart)")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        case .loading(let p):
            ProgressView(lang.t("Building volume…", "جارٍ بناء الحجم…"), value: p).padding(.vertical, 40)
        case .ready(let volume):
            Text("\(volume.title) • \(volume.modality) • \(volume.nx)×\(volume.ny)×\(volume.nz)")
                .font(.caption).foregroundStyle(.secondary)
            SliceViewer(volume: volume)
            reconstructionOptions(volume)
        case .building(let p):
            ProgressView(lang.t("Reconstructing the patient’s anatomy…", "جارٍ إعادة بناء تشريح المريض…"), value: p).padding(.vertical, 40)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private func reconstructionOptions(_ volume: DICOMVolume) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(lang.t("Build this patient in 3D", "ابنِ هذا المريض ثلاثي الأبعاد")).font(.headline)
            if volume.isCT {
                ForEach([ScanStructure.body, .bone, .lungs]) { s in
                    Toggle(s.title(lang), isOn: Binding(
                        get: { structures.contains(s) },
                        set: { if $0 { structures.insert(s) } else { structures.remove(s) } }))
                }
                Text(lang.t("CT thresholds (Hounsfield units) extract the body surface, bones and air-filled lungs. For individual organs (liver, kidneys, vessels…) use the TotalSegmentator script on a computer.", "عتبات الأشعة المقطعية (وحدات هاونسفيلد) تستخرج سطح الجسم والعظام والرئتين. للأعضاء المنفردة (الكبد والكلى والأوعية…) استخدم أداة TotalSegmentator على الكمبيوتر."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let range = volume.valueRange
                Text(lang.t("Intensity threshold: \(Int(threshold))", "عتبة الشدة: \(Int(threshold))")).font(.subheadline)
                Slider(value: $threshold, in: range.0...max(range.1, range.0 + 1))
                Text(lang.t("MRI intensities are not standardised: pick a threshold that outlines the tissue you want while watching the slices.", "شدّات الرنين غير موحّدة: اختر عتبة تحدد النسيج المطلوب وأنت تتابع المقاطع."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                Task { await build(volume) }
            } label: {
                Label(lang.t("Build 3D & attach to patient", "ابنِ المجسم وأضفه للمريض"), systemImage: "cube.transparent")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button(lang.t("Attach slices only", "أضف المقاطع فقط")) {
                onAttach(PatientScan(title: volume.title, regionHint: volume.bodyPart + " " + volume.title, volume: volume))
                dismiss()
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Work

    private func scan() async {
        let url = folder
        let series = await Task.detached(priority: .userInitiated) { () -> [DICOMSeriesInfo] in
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            return DICOMLoader.scan(folder: url)
        }.value
        if series.isEmpty {
            stage = .failed(DICOMError.noImages.localizedDescription)
        } else if series.count == 1 {
            await load(series[0])
        } else {
            stage = .choose(series)
        }
    }

    private func load(_ series: DICOMSeriesInfo) async {
        stage = .loading(0)
        let root = folder
        let result = await Task.detached(priority: .userInitiated) { () -> Result<DICOMVolume, Error> in
            let ok = root.startAccessingSecurityScopedResource()
            defer { if ok { root.stopAccessingSecurityScopedResource() } }
            do {
                let v = try DICOMLoader.load(series) { p in
                    Task { @MainActor in stage = .loading(p) }
                }
                return .success(v)
            } catch {
                return .failure(error)
            }
        }.value
        switch result {
        case .success(let v):
            threshold = v.isCT ? 300 : (v.valueRange.0 + v.valueRange.1) / 2
            stage = .ready(v)
        case .failure(let e): stage = .failed(e.localizedDescription)
        }
    }

    private func build(_ volume: DICOMVolume) async {
        stage = .building(0)
        let chosen: Set<ScanStructure> = volume.isCT ? structures : [.custom]
        let t = Float(threshold)
        let meshes = await Task.detached(priority: .userInitiated) { () -> [ScanMesh] in
            ScanReconstructor.reconstruct(volume, structures: chosen, customThreshold: t) { p in
                Task { @MainActor in stage = .building(p) }
            }
        }.value
        if meshes.isEmpty {
            stage = .failed(lang.t("Nothing could be reconstructed with these settings.", "تعذّر بناء أي شيء بهذه الإعدادات."))
            return
        }
        onAttach(PatientScan(title: volume.title, regionHint: volume.bodyPart + " " + volume.title, meshes: meshes, volume: volume))
        dismiss()
    }
}

// MARK: - Form section

/// "Imaging" section of the patient form.
struct ImagingSection: View {
    @Environment(\.appLanguage) private var lang
    @Binding var scan: PatientScan?
    enum ImportKind { case folder, package }
    @State private var importKind: ImportKind?
    /// Remembered separately: SwiftUI clears `isPresented` before calling the completion.
    @State private var lastKind: ImportKind = .folder
    @State private var folder: URL?
    @State private var showingSlices = false
    @State private var error: String?

    var body: some View {
        Section {
            if let scan {
                Label(scan.summary, systemImage: "checkmark.seal.fill")
                    .font(.footnote).foregroundStyle(.green)
                if scan.volume != nil {
                    Button(lang.t("View slices", "عرض المقاطع")) { showingSlices = true }
                }
                Button(lang.t("Remove imaging", "حذف الأشعة"), role: .destructive) { self.scan = nil }
            }
            Button {
                lastKind = .folder
                importKind = .folder
            } label: {
                Label(lang.t("Import DICOM folder (CT / MRI)", "استيراد مجلد DICOM (مقطعية / رنين)"), systemImage: "folder.badge.plus")
            }
            Button {
                lastKind = .package
                importKind = .package
            } label: {
                Label(lang.t("Import segmented organs (.usdz)", "استيراد أعضاء مُقسّمة (.usdz)"), systemImage: "square.stack.3d.up.badge.automatic")
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text(lang.t("Imaging (optional)", "الأشعة (اختياري)"))
        } footer: {
            Text(lang.t("DICOM is processed on this device and never uploaded. Segmented organs come from Tools/segment_scan.py (TotalSegmentator) run on a computer.", "ملفات DICOM تُعالج على الجهاز ولا تُرفع أبدًا. الأعضاء المُقسّمة تأتي من الأداة Tools/segment_scan.py (TotalSegmentator) على الكمبيوتر."))
        }
        .fileImporter(isPresented: Binding(get: { importKind != nil }, set: { if !$0 { importKind = nil } }),
                      allowedContentTypes: lastKind == .package ? [.usdz] : [.folder]) { result in
            let kind = lastKind
            importKind = nil
            guard case .success(let url) = result else { return }
            if kind == .folder {
                folder = url
                return
            }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".usdz")
            do {
                try FileManager.default.copyItem(at: url, to: local)
                scan = PatientScan(title: url.deletingPathExtension().lastPathComponent, regionHint: "", packageURL: local)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
        .sheet(item: Binding(get: { folder.map { IdentifiedURL(url: $0) } }, set: { folder = $0?.url })) { item in
            DICOMImportSheet(folder: item.url) { scan = $0 }
        }
        .sheet(isPresented: $showingSlices) {
            if let v = scan?.volume {
                NavigationStack {
                    ScrollView { SliceViewer(volume: v).padding() }
                        .navigationTitle(v.title)
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
    }
}

struct IdentifiedURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
