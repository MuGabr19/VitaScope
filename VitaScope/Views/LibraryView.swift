import SwiftUI

/// Body systems shown in the library, in display order.
enum BodySystem: String, CaseIterable, Identifiable {
    case cardiovascular, respiratory, nervous, digestive, hepatobiliary, urinary, reproductive, endocrine, musculoskeletal, blood, eyeEnt = "eye-ent", skin
    var id: String { rawValue }

    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .cardiovascular: return lang.t("Heart & vessels", "القلب والأوعية الدموية")
        case .respiratory: return lang.t("Lungs & breathing", "الرئة والجهاز التنفسي")
        case .nervous: return lang.t("Brain & nerves", "المخ والأعصاب")
        case .digestive: return lang.t("Digestive system", "الجهاز الهضمي")
        case .hepatobiliary: return lang.t("Liver, gallbladder & pancreas", "الكبد والمرارة والبنكرياس")
        case .urinary: return lang.t("Kidneys & urinary tract", "الكلى والمسالك البولية")
        case .reproductive: return lang.t("Reproductive system", "الجهاز التناسلي")
        case .endocrine: return lang.t("Hormones & glands", "الغدد والهرمونات")
        case .musculoskeletal: return lang.t("Bones, joints & spine", "العظام والمفاصل والعمود الفقري")
        case .blood: return lang.t("Blood & lymph", "الدم والجهاز الليمفاوي")
        case .eyeEnt: return lang.t("Eye, ear, nose & throat", "العين والأنف والأذن والحنجرة")
        case .skin: return lang.t("Skin", "الجلد")
        }
    }

    var symbol: String {
        switch self {
        case .cardiovascular: return "heart.fill"
        case .respiratory: return "lungs.fill"
        case .nervous: return "brain.head.profile"
        case .digestive: return "fork.knife"
        case .hepatobiliary: return "drop.halffull"
        case .urinary: return "drop.fill"
        case .reproductive: return "figure.dress.line.vertical.figure"
        case .endocrine: return "bolt.heart"
        case .musculoskeletal: return "figure.walk"
        case .blood: return "drop.triangle"
        case .eyeEnt: return "eye"
        case .skin: return "hand.raised"
        }
    }

    var tint: Color {
        switch self {
        case .cardiovascular: return .red
        case .respiratory: return .cyan
        case .nervous: return .purple
        case .digestive: return .orange
        case .hepatobiliary: return .brown
        case .urinary: return .yellow
        case .reproductive: return .pink
        case .endocrine: return .indigo
        case .musculoskeletal: return .gray
        case .blood: return .red
        case .eyeEnt: return .teal
        case .skin: return .mint
        }
    }

    static func of(_ d: DiseaseTemplate) -> BodySystem? {
        if let s = BodySystem(rawValue: d.systemKey) { return s }
        switch d.system.lowercased() {
        case "cardiovascular": return .cardiovascular
        case "respiratory": return .respiratory
        case "nervous": return .nervous
        case "digestive": return .digestive
        case "urinary": return .urinary
        case "reproductive": return .reproductive
        default: return nil
        }
    }
}

struct LibraryView: View {
    @Binding var language: AppLanguage
    var onOpen: (DiseaseTemplate) -> Void
    var onPatientCase: () -> Void
    @State private var query = ""
    @State private var system: BodySystem?

    private var conditions: [DiseaseTemplate] {
        DiseaseLibrary.all.filter { $0.id != DiseaseLibrary.healthy.id }
    }

    private var filtered: [DiseaseTemplate] {
        let q = DiagnosisMatcher.normalize(query.trimmingCharacters(in: .whitespaces))
        return conditions.filter { d in
            (system == nil || BodySystem.of(d) == system) &&
            (q.isEmpty || ([d.name, d.title(.ar)] + d.synonyms).contains { DiagnosisMatcher.normalize($0).contains(q) })
        }
        .sorted { $0.title(language).localizedCompare($1.title(language)) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                searchField
                systemChips
                if filtered.isEmpty {
                    Text(language.t("No condition matches “\(query)”.", "لا توجد حالة تطابق «\(query)»."))
                        .foregroundStyle(.secondary)
                        .padding(.top, 20)
                } else if system == nil && query.isEmpty {
                    ForEach(BodySystem.allCases) { s in
                        let items = filtered.filter { BodySystem.of($0) == s }
                        if !items.isEmpty { group(s, items) }
                    }
                } else {
                    LazyVStack(spacing: 8) { ForEach(filtered) { row($0) } }
                }
                healthyCard
                Text(language.t("Educational visualisation built on real anatomy. It does not replace medical advice.",
                                "عرض تعليمي مبني على تشريح حقيقي، ولا يغني عن استشارة الطبيب."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(red: 0.04, green: 0.05, blue: 0.08).ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { onPatientCase() } label: {
                    Label(language.t("Patient case", "حالة مريض"), systemImage: "stethoscope")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Picker("", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0 == .ar ? "ع" : "EN").tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 96)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("VitaScope").font(.largeTitle.weight(.bold))
            Text(language.t("See what happens inside the body – \(conditions.count) conditions explained in 3D.",
                            "شاهد ما يحدث داخل الجسم – \(conditions.count) حالة مشروحة بالـ 3D."))
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(language.t("Search a condition (e.g. diabetes, جلطة)", "ابحث عن مرض (مثلاً: السكر، stroke)"), text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var systemChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil, language.t("All", "الكل"), "square.grid.2x2", Theme.accent)
                ForEach(BodySystem.allCases.filter { s in conditions.contains { BodySystem.of($0) == s } }) { s in
                    chip(s, s.title(language), s.symbol, s.tint)
                }
            }
        }
    }

    private func chip(_ s: BodySystem?, _ title: String, _ icon: String, _ tint: Color) -> some View {
        let on = system == s
        return Button {
            withAnimation(.snappy) { system = s }
        } label: {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(on ? tint.opacity(0.3) : Color.white.opacity(0.07), in: Capsule())
                .foregroundStyle(on ? tint : .primary)
        }
        .buttonStyle(.plain)
    }

    private func group(_ s: BodySystem, _ items: [DiseaseTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(s.title(language), systemImage: s.symbol)
                .font(.headline)
                .foregroundStyle(s.tint)
            ForEach(items) { row($0) }
        }
    }

    private func row(_ d: DiseaseTemplate) -> some View {
        let s = BodySystem.of(d)
        return Button { onOpen(d) } label: {
            HStack(spacing: 12) {
                Image(systemName: s?.symbol ?? "cross.case")
                    .font(.title3)
                    .foregroundStyle(s?.tint ?? Theme.accent)
                    .frame(width: 40, height: 40)
                    .background((s?.tint ?? Theme.accent).opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.title(language)).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text(language == .ar ? d.name : (d.localizedName?.ar ?? d.system))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if d.story.isEmpty == false {
                    Image(systemName: "play.circle.fill").foregroundStyle(Theme.accent)
                }
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var healthyCard: some View {
        Button { onOpen(DiseaseLibrary.healthy) } label: {
            Label(language.t("Explore the healthy body", "استكشف الجسم السليم"), systemImage: "figure.stand")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(Theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
