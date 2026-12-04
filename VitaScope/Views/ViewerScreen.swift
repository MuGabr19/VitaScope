import SwiftUI

enum MoreTab: String, CaseIterable, Identifiable {
    case about, clinical, layers, explore, view
    var id: String { rawValue }
    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .about: return lang.t("About", "عن المرض")
        case .clinical: return lang.t("Clinical", "للطبيب")
        case .layers: return lang.t("Layers", "الطبقات")
        case .explore: return lang.t("Explore", "استكشاف")
        case .view: return lang.t("View", "العرض")
        }
    }
}

struct ViewerScreen: View {
    @ObservedObject var model: ViewerModel
    @Environment(\.dismiss) private var dismiss
    @State private var showMore = false
    @State private var moreTab: MoreTab = LaunchOptions.tab.flatMap(MoreTab.init(rawValue:)) ?? .about
    @State private var topCover: CGFloat = 0
    @State private var bottomCover: CGFloat = 0

    private var lang: AppLanguage { model.language }

    var body: some View {
        GeometryReader { screen in
            ZStack {
                AnatomyView(scene: model.scene) { id in
                    withAnimation(.snappy) { model.select(id) }
                }
                .ignoresSafeArea()

                LabelLayer(model: model, positions: model.labelPositions)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                if !LaunchOptions.xNoPanels {
                VStack(spacing: 10) {
                    VStack(spacing: 10) {
                        topBar
                        if let name = model.isolatedName {
                            HStack(spacing: 8) {
                                Image(systemName: "circle.dashed.inset.filled").foregroundStyle(Theme.accent)
                                Text(lang.t("Showing only: \(name)", "معروض وحده: \(name)"))
                                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                                Spacer()
                                Button { withAnimation(.snappy) { model.showWholeBody() } } label: {
                                    Label(lang.t("Whole body", "الجسم كله"), systemImage: "figure.stand")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(10)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        if let s = model.selection {
                            SelectionCard(summary: s, model: model)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        if model.showUnrecognisedNotice { unrecognisedNotice }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topCover = $0 }
                    Spacer()
                    if LaunchOptions.tab != "none" {
                        StoryPanel(model: model, narrator: model.narrator) { showMore = true }
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { bottomCover = $0 }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                }

                if !model.isLoaded {
                    LoadingOverlay(error: model.loadError, lang: lang)
                }
            }
            .onChange(of: [topCover, bottomCover, screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom], initial: true) { _, v in
                let height = v[2]
                let bottom = v[1] > 0 ? max(0, height - v[1]) : 0
                model.scene.camera.setObstruction(top: Float(v[0]), bottom: Float(bottom), height: Float(height))
            }
        }
        .background(Color.black)
        .appLanguage(lang)
        .sheet(isPresented: $showMore) {
            MoreSheet(model: model, tab: $moreTab)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .appLanguage(lang)
        }
        .onDisappear { model.narrator.stop() }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.backward")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(lang.t("Back", "رجوع"))

            Menu {
                Picker(lang.t("Condition", "الحالة"), selection: $model.diseaseID) {
                    ForEach(model.availableDiseases) { Text($0.title(lang)).tag($0.id) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(model.disease.title(lang))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    Text(model.isHealthy ? model.patient.summaryLine(lang) : model.stageLabel)
                        .font(.caption)
                        .foregroundStyle(model.isHealthy ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                }
            }
            Spacer(minLength: 4)
            VitalBadge(symbol: "heart.fill", value: "\(Int(model.heartRate.rounded()))", unit: "bpm", tint: .red,
                       irregular: model.scene.physiology.params.irregular)
            VitalBadge(symbol: "lungs.fill", value: "\(Int(model.respRate.rounded()))", unit: "/min", tint: .cyan, irregular: false)
            Button {
                model.language = lang == .ar ? .en : .ar
            } label: {
                Text(lang == .ar ? "EN" : "ع")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(lang.t("Switch to Arabic", "التبديل إلى الإنجليزية"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var unrecognisedNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(lang.t("“\(model.patient.diagnosis.trimmingCharacters(in: .whitespacesAndNewlines))” isn’t in the library yet, so a healthy body is shown.",
                         "«\(model.patient.diagnosis.trimmingCharacters(in: .whitespacesAndNewlines))» غير موجود في المكتبة بعد، لذلك يظهر جسم سليم."),
                  systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.orange)
            let related = model.relatedConditions
            if !related.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(related) { r in
                            Button(r.title(lang)) { model.diseaseID = r.id }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Story panel

private struct StoryPanel: View {
    @ObservedObject var model: ViewerModel
    @ObservedObject var narrator: Narrator
    var onMore: () -> Void
    @State private var collapsed = false

    private var lang: AppLanguage { model.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.isHealthy { stageRow }
            if let ch = model.chapter, !collapsed {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("\(model.chapterIndex + 1)/\(model.chapters.count)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(Theme.accent)
                        Text(ch.title(lang))
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Text(ch.text(lang))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(model.chapterIndex)
                        .transition(.opacity)
                    MotionLegend(motions: ch.motions ?? [], lang: lang)
                        .id("legend-\(model.chapterIndex)")
                }
                .animation(.easeInOut(duration: 0.25), value: model.chapterIndex)
            }
            controls
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .frame(maxWidth: 640)
        .gesture(DragGesture(minimumDistance: 24).onEnded { g in
            if g.translation.height > 30 { withAnimation(.snappy) { collapsed = true } }
            if g.translation.height < -30 { withAnimation(.snappy) { collapsed = false } }
            let dx = lang.isRTL ? -g.translation.width : g.translation.width
            if abs(g.translation.width) > 60 && abs(g.translation.height) < 40 {
                if dx < 0 { model.nextChapter() } else { model.previousChapter() }
            }
        })
    }

    private var stageRow: some View {
        VStack(spacing: 4) {
            HStack {
                Text(model.stageLabel)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(stageColor.opacity(0.22), in: Capsule())
                    .foregroundStyle(stageColor)
                Spacer()
                Toggle(isOn: $model.openView) {
                    Label(lang.t("Open view", "افتح العضو"), systemImage: "square.split.diagonal.2x2")
                        .font(.caption.weight(.semibold))
                }
                .toggleStyle(.button)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(model.openView ? Theme.accent : .secondary)
                Toggle(isOn: $model.compareHealthy) {
                    Label(lang.t("Healthy", "سليم"), systemImage: "arrow.left.arrow.right")
                        .font(.caption.weight(.semibold))
                }
                .toggleStyle(.button)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(model.compareHealthy ? .green : .secondary)
            }
            Slider(value: Binding(get: { model.severity }, set: { model.userSetSeverity($0) }), in: 0...1)
                .disabled(model.compareHealthy)
            if let scale = model.disease.scale, scale.levels.count > 1 {
                GeometryReader { g in
                    let levels = scale.levels
                    ForEach(Array(levels.enumerated()), id: \.offset) { i, level in
                        // Each label gets the room up to its neighbours (two short lines), so long names never
                        // run into each other.
                        let room = labelRoom(levels.map(\.at), index: i, width: g.size.width)
                        Text(lang == .ar ? level.ar : level.en)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                            .frame(width: room)
                            .position(x: levelX(level.at, width: g.size.width, room: room), y: 11)
                    }
                }
                .frame(height: 24)
                .environment(\.layoutDirection, .leftToRight)
                .opacity(0.9)
            }
        }
    }

    /// Slider position of a level label (the slider runs right-to-left in Arabic), kept on screen.
    private func levelX(_ at: Float, width: CGFloat, room: CGFloat) -> CGFloat {
        let f = CGFloat(lang.isRTL ? 1 - at : at)
        return min(max(14 + f * (width - 28), room / 2), width - room / 2)
    }

    /// Width available to a level label: the distance to its nearest neighbour on the track.
    private func labelRoom(_ stops: [Float], index i: Int, width: CGFloat) -> CGFloat {
        let track = width - 28
        var gap = CGFloat.infinity
        if i > 0 { gap = min(gap, CGFloat(abs(stops[i] - stops[i - 1])) * track) }
        if i + 1 < stops.count { gap = min(gap, CGFloat(abs(stops[i + 1] - stops[i])) * track) }
        return max(44, min(gap.isFinite ? gap - 4 : 120, 120))
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button { model.previousChapter() } label: {
                Image(systemName: "chevron.backward").frame(width: 30, height: 30)
            }
            .tint(Theme.accent)
            .opacity(model.chapterIndex == 0 ? 0.35 : 1)
            .disabled(model.chapterIndex == 0)
            Button { model.toggleStoryNarration() } label: {
                Label(narrator.isPlaying ? lang.t("Stop", "إيقاف") : lang.t("Explain", "اشرح لي"),
                      systemImage: narrator.isPlaying ? "stop.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(narrator.isPlaying ? .orange : Theme.accent)
            .layoutPriority(1)
            Button { model.nextChapter() } label: {
                Image(systemName: "chevron.forward").frame(width: 30, height: 30)
            }
            .tint(Theme.accent)
            .opacity(model.chapterIndex >= model.chapters.count - 1 ? 0.35 : 1)
            .disabled(model.chapterIndex >= model.chapters.count - 1)
            Menu {
                Section(lang.t("View from", "زاوية الرؤية")) {
                    ForEach(ViewSide.allCases) { side in
                        Button { model.scene.view(from: side) } label: { Label(side.title(lang), systemImage: side.symbol) }
                    }
                }
                Toggle(isOn: $model.insideView) {
                    Label(lang.t("See inside (inner walls)", "الرؤية من الداخل"), systemImage: "cube.transparent")
                }
                Toggle(isOn: $model.focusMode) {
                    Label(lang.t("Dissect around the disease", "تشريح حول المرض"), systemImage: "scissors")
                }
                Button { model.scene.focus(.body) } label: {
                    Label(lang.t("Whole body", "الجسم كله"), systemImage: "figure.stand")
                }
            } label: {
                Image(systemName: "rotate.3d").frame(width: 30, height: 30)
            }
            .tint(Theme.accent)
            .accessibilityLabel(lang.t("View", "العرض"))
            Button(action: onMore) {
                Image(systemName: "square.grid.2x2").frame(width: 30, height: 30)
            }
            .tint(Theme.accent)
            .accessibilityLabel(lang.t("More", "المزيد"))
        }
        .buttonStyle(.bordered)
    }

    private var stageColor: Color {
        switch model.severity {
        case ..<0.34: return .green
        case ..<0.67: return .orange
        default: return .red
        }
    }
}

// MARK: - Labels

private struct LabelLayer: View {
    @ObservedObject var model: ViewerModel
    @ObservedObject var positions: LabelPositions

    var body: some View {
        GeometryReader { _ in
            // Leader lines from each structure to its (de-overlapped) callout.
            Path { path in
                for label in model.labels {
                    guard let p = positions.points[label.id] else { continue }
                    path.move(to: p.anchor)
                    path.addLine(to: CGPoint(x: p.text.x + 22, y: p.text.y))
                }
            }
            .stroke(Theme.accent.opacity(0.7), lineWidth: 1)
            ForEach(model.labels) { label in
                if let p = positions.points[label.id] {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7)
                        .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1))
                        .position(p.anchor)
                    Text(label.text)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Theme.accent.opacity(0.6), lineWidth: 0.8))
                        .fixedSize()
                        .alignmentGuide(.leading) { _ in 0 }
                        .position(x: p.text.x + 22 + CGFloat(label.text.count) * 3.6 + 8, y: p.text.y)
                        .transition(.opacity)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeOut(duration: 0.2), value: model.labels)
    }
}

// MARK: - More sheet

private struct MoreSheet: View {
    @ObservedObject var model: ViewerModel
    @Binding var tab: MoreTab
    private var lang: AppLanguage { model.language }

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $tab) {
                ForEach(MoreTab.allCases) { Text($0.title(lang)).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 14)
            ScrollView {
                Group {
                    switch tab {
                    case .about: AboutTab(model: model)
                    case .clinical: ConditionTab(model: model)
                    case .layers: LayersTab(model: model)
                    case .explore: ExploreTab(model: model)
                    case .view: ViewTab(model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

private struct AboutTab: View {
    @ObservedObject var model: ViewerModel
    private var lang: AppLanguage { model.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let facts = model.disease.facts {
                section(lang.t("Symptoms", "الأعراض"), "waveform.path.ecg", facts.symptoms, .orange)
                section(lang.t("Causes & risk factors", "الأسباب وعوامل الخطورة"), "exclamationmark.triangle", facts.causes, .yellow)
                section(lang.t("Tests", "الفحوصات"), "stethoscope", facts.tests, .cyan)
                section(lang.t("Treatment", "العلاج"), "cross.case", facts.treatment, .green)
                section(lang.t("Prevention", "الوقاية"), "shield.lefthalf.filled", facts.prevention, .mint)
                section(lang.t("Seek urgent care if", "اطلب المساعدة فورًا إذا"), "light.beacon.max", facts.redFlags, .red)
            } else {
                Text(model.disease.summary).font(.callout)
            }
            Text(lang.t("Educational visualisation. It does not replace your doctor’s advice.",
                        "عرض تعليمي تقريبي، ولا يغني عن استشارة طبيبك."))
                .font(.caption2).foregroundStyle(.secondary)
            // Attribution required by the anatomy licences (CC BY-SA / CC BY).
            Button { showCredits = true } label: {
                Label(lang.t("Credits & licences", "المصادر والتراخيص"), systemImage: "info.circle")
                    .font(.caption)
            }
            .sheet(isPresented: $showCredits) { CreditsView().appLanguage(lang) }
        }
    }
    @State private var showCredits = false

    @ViewBuilder
    private func section(_ title: String, _ icon: String, _ items: LocalizedList, _ tint: Color) -> some View {
        let list = items(lang)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                ForEach(list, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(tint.opacity(0.7)).frame(width: 5, height: 5)
                        Text(item).font(.callout)
                    }
                }
            }
        }
    }
}

private struct LoadingOverlay: View {
    let error: String?
    let lang: AppLanguage
    var body: some View {
        VStack(spacing: 14) {
            if let error {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                Text(error).multilineTextAlignment(.center)
            } else {
                ProgressView().controlSize(.large)
                Text(lang.t("Building anatomy…", "جارٍ بناء الجسم…")).font(.headline)
            }
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct SelectionCard: View {
    @Environment(\.appLanguage) private var lang
    let summary: StructureSummary
    @ObservedObject var model: ViewerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: summary.layer.symbol)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.name).font(.subheadline.weight(.semibold))
                    Text("\(summary.layer.title(lang)) • \(summary.tissue.title(lang))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    withAnimation(.snappy) { model.select(nil) }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
            if !summary.members.isEmpty {
                Text(lang.t("Includes: ", "يشمل: ") + summary.members.prefix(6).joined(separator: ", ") + (summary.members.count > 6 ? "…" : ""))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 8) {
                Button { withAnimation(.snappy) { model.isolateSelection() } } label: {
                    Label(lang.t("Show only this", "اعرضه وحده"), systemImage: "circle.dashed.inset.filled")
                }
                .buttonStyle(.borderedProminent)
                Button { model.focusSelection() } label: { Label(lang.t("Focus", "ركّز"), systemImage: "scope") }
                Button { withAnimation(.snappy) { model.hideSelection() } } label: { Label(lang.t("Hide", "إخفاء"), systemImage: "eye.slash") }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .frame(maxWidth: 520)
    }
}

private struct VitalBadge: View {
    @Environment(\.appLanguage) private var lang
    let symbol: String
    let value: String
    let unit: String
    let tint: Color
    let irregular: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.caption2)
                    .foregroundStyle(tint)
                    .symbolEffect(.pulse, isActive: true)
                Text(value).font(.subheadline.monospacedDigit().weight(.semibold))
            }
            Text(irregular ? lang.t("irregular", "غير منتظم") : unit)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(irregular ? .orange : .secondary)
        }
        .frame(minWidth: 46)
    }
}

// MARK: - Condition

struct ConditionTab: View {
    @Environment(\.appLanguage) private var lang
    @ObservedObject var model: ViewerModel
    @ObservedObject var narrator: Narrator

    init(model: ViewerModel) {
        self.model = model
        self.narrator = model.narrator
    }

    var body: some View {
        let d = model.disease
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((BodySystem.of(d)?.title(lang) ?? d.system).uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text(d.title(lang)).font(.headline)
                }
                Spacer()
                Menu {
                    Picker(lang.t("Condition", "الحالة"), selection: $model.diseaseID) {
                        ForEach(model.availableDiseases) { Text($0.title(lang)).tag($0.id) }
                    }
                } label: {
                    Label(lang.t("Change", "تغيير"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.medium))
                }
            }

            if d.id != DiseaseLibrary.healthy.id {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(lang.t("Severity", "الشدة")).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(model.stageLabel)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(severityColor.opacity(0.25), in: Capsule())
                            .foregroundStyle(severityColor)
                    }
                    Slider(value: Binding(get: { model.severity }, set: { model.userSetSeverity($0) }), in: 0...1)
                    if model.severityFromData {
                        Text(lang.t("Estimated from the patient’s labs / vitals. Drag to explore.", "مقدّرة من تحاليل المريض وعلاماته الحيوية. اسحب للاستكشاف."))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $model.focusMode) {
                    Label(lang.t("Focus on affected structures", "التركيز على الأجزاء المصابة"), systemImage: "scope")
                        .font(.subheadline)
                }
            }

            let scores = model.scores
            if !scores.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(lang.t("Clinical scores", "المقاييس السريرية"))
                    ForEach(scores) { score in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(score.name).font(.subheadline.weight(.semibold))
                                Text(score.detail).font(.caption2).foregroundStyle(.secondary)
                                if !score.assumptions.isEmpty {
                                    Text(lang.t("Assumed: ", "مفترض: ") + score.assumptions.joined(separator: ", "))
                                        .font(.caption2).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("\(score.points)").font(.title3.monospacedDigit().weight(.bold))
                                Text(score.category).font(.caption2.weight(.medium)).foregroundStyle(Theme.accent)
                            }
                        }
                        .padding(8)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            Text(d.summary).font(.callout)

            SectionTitle(lang.t("What’s happening", "ماذا يحدث"))
            ForEach(Array(d.mechanism.enumerated()), id: \.offset) { index, step in
                let active = d.story.isEmpty && model.chapterIndex == index + 1
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.caption2.weight(.bold))
                        .frame(width: 20, height: 20)
                        .background(active ? Theme.accent : Theme.accent.opacity(0.2), in: Circle())
                        .foregroundStyle(active ? Color.black : Theme.accent)
                    Text(step).font(.callout.weight(active ? .semibold : .regular))
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 6)
                .background(active ? Theme.accent.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
            }

            SectionTitle(lang.t("On screen", "على الشاشة"))
            Text(d.visualization).font(.callout).foregroundStyle(.secondary)

            if !d.symptoms.isEmpty {
                SectionTitle(lang.t("Typical symptoms", "الأعراض المعتادة"))
                Text((d.facts.map { $0.symptoms(lang) } ?? d.symptoms).joined(separator: " • ")).font(.callout).foregroundStyle(.secondary)
            }

            if !model.patient.complaint.isEmpty {
                SectionTitle(lang.t("Patient’s complaint", "شكوى المريض"))
                Text(model.patient.complaint).font(.callout).foregroundStyle(.secondary)
            }

            if !model.patient.imagingNotes.isEmpty {
                SectionTitle(lang.t("Imaging notes", "ملاحظات الأشعة"))
                Text(model.patient.imagingNotes).font(.callout).foregroundStyle(.secondary)
            }

            Disclaimer()
        }
    }

    private var severityColor: Color {
        switch model.severity {
        case ..<0.34: return .green
        case ..<0.67: return .orange
        default: return .red
        }
    }
}

// MARK: - Layers

struct LayersTab: View {
    @Environment(\.appLanguage) private var lang
    @ObservedObject var model: ViewerModel
    @State private var showSlices = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LayerPreset.allCases) { preset in
                        Button(preset.title(lang)) { model.apply(preset) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
            ForEach(AnatomyLayer.allCases.filter { $0 != .scan || model.hasScan }) { layer in
                let isOn = model.layers[layer]?.visible ?? false
                HStack(spacing: 10) {
                    Image(systemName: layer.symbol)
                        .frame(width: 24)
                        .foregroundStyle(isOn ? Theme.accent : .secondary)
                    Text(layer.title(lang))
                        .font(.subheadline)
                        .frame(width: 72, alignment: .leading)
                    Slider(value: model.opacity(layer), in: 0...1)
                        .disabled(!isOn)
                        .opacity(isOn ? 1 : 0.4)
                    Toggle(layer.title(lang), isOn: model.visible(layer))
                        .labelsHidden()
                }
            }
            if model.hasScan {
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(lang.t("Patient scan", "أشعة المريض"))
                    HStack {
                        Text(lang.t("Height", "الارتفاع")).font(.caption)
                        Slider(value: $model.scanLift, in: -0.3...0.3)
                    }
                    HStack {
                        Button(lang.t("Scan only", "الأشعة فقط")) { model.showScanOnly() }
                        Button(lang.t("With atlas", "مع الأطلس")) { model.apply(.standard) }
                        if model.scan?.volume != nil {
                            Button(lang.t("Slices", "المقاطع")) { showSlices = true }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            if model.hiddenCount > 0 {
                Button {
                    model.showAllHidden()
                } label: {
                    Label(lang.t("Show \(model.hiddenCount) hidden structure\(model.hiddenCount == 1 ? "" : "s")", "إظهار \(model.hiddenCount) من الأجزاء المخفية"), systemImage: "eye")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Text(lang.t("Tip: tap any structure in 3D to identify it, focus on it or hide it.", "نصيحة: اضغط على أي جزء في المجسم لتعرف اسمه أو تركّز عليه أو تخفيه."))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showSlices) {
            if let v = model.scan?.volume {
                NavigationStack {
                    ScrollView { SliceViewer(volume: v).padding() }
                        .navigationTitle(v.title)
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
    }
}

// MARK: - Explore

struct ExploreTab: View {
    @Environment(\.appLanguage) private var lang
    @ObservedObject var model: ViewerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(lang.t("Search 1,000+ structures (e.g. aorta, femur, vagus)", "ابحث في أكثر من 1000 جزء (مثلاً aorta أو femur)"), text: $model.searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !model.searchText.isEmpty {
                    Button { model.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

            let results = model.searchResults
            if model.searchText.count >= 2 && results.isEmpty {
                Text(lang.t("No structures match “\(model.searchText)”.", "لا توجد أجزاء تطابق «\(model.searchText)».")).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(results) { r in
                Button {
                    model.pick(r)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: r.layer.symbol)
                            .frame(width: 22)
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.subheadline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            Text("\(r.layer.title(lang)) • \(r.tissue.title(lang))").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "scope").foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().opacity(0.3)
            }
            if model.searchText.count < 2 {
                Text(lang.t("Type at least two letters. Results open their layer, highlight the structure and fly the camera to it.", "اكتب حرفين على الأقل. النتيجة تفتح طبقتها وتميّز الجزء وتنقل الكاميرا إليه. أسماء الأجزاء بالإنجليزية العلمية."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - View

struct ViewTab: View {
    @Environment(\.appLanguage) private var lang
    @ObservedObject var model: ViewerModel
    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("View from", "زاوية الرؤية")).font(.subheadline)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ViewSide.allCases) { side in
                        Button { model.scene.view(from: side) } label: {
                            Label(side.title(lang), systemImage: side.symbol).font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            Toggle(isOn: $model.insideView) {
                Label(lang.t("See inside (inner walls)", "الرؤية من الداخل (الجدران الداخلية)"), systemImage: "cube.transparent")
            }
            Toggle(isOn: $model.mriMode) {
                Label(lang.t("MRI-style colours", "ألوان بنمط الرنين المغناطيسي"), systemImage: "waveform.path.ecg.rectangle")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("Cross-section", "المقطع العرضي")).font(.subheadline)
                Picker(lang.t("Cross-section", "المقطع العرضي"), selection: $model.clipMode) {
                    ForEach(ClipMode.allCases) { Text($0.title(lang)).tag($0) }
                }
                .pickerStyle(.segmented)
                if model.clipMode != .off {
                    HStack {
                        Image(systemName: "square.split.2x1").foregroundStyle(.secondary)
                        Slider(value: $model.clipFraction, in: 0...1)
                    }
                    Text(sliceHint).font(.caption2).foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $model.paused) {
                Label(lang.t("Pause physiology", "إيقاف النبض والتنفس مؤقتًا"), systemImage: "pause.circle")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("Playback speed", "سرعة الحركة")).font(.subheadline)
                Picker(lang.t("Speed", "السرعة"), selection: $model.speed) {
                    Text("0.25×").tag(Float(0.25))
                    Text("0.5×").tag(Float(0.5))
                    Text("1×").tag(Float(1))
                }
                .pickerStyle(.segmented)
            }
            SectionTitle(lang.t("Focus", "التركيز"))
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(FocusRegion.allCases) { region in
                    Button(region.title(lang)) { model.scene.focus(region) }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                }
            }
            Text(lang.t("Drag to rotate • two fingers to pan • pinch to zoom (right inside organs) • double-tap a part to orbit it, empty space to reset",
                        "اسحب للتدوير • إصبعان للتحريك • قرّب بإصبعين للتكبير حتى داخل الأعضاء • نقرتان على أي جزء للدوران حوله، وعلى الفراغ للرجوع"))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var sliceHint: String {
        switch model.clipMode {
        case .axial: return lang.t("Slides a horizontal cut from the feet to the head.", "يحرّك قطعًا أفقيًا من القدمين إلى الرأس.")
        case .coronal: return lang.t("Removes everything in front of the plane — slide from back to front.", "يزيل كل ما أمام المستوى — حرّكه من الخلف إلى الأمام.")
        case .sagittal: return lang.t("Removes the patient’s right side up to the plane.", "يزيل الجانب الأيمن للمريض حتى المستوى.")
        case .off: return ""
        }
    }
}

// MARK: - Shared

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }
}

struct Disclaimer: View {
    @Environment(\.appLanguage) private var lang
    var body: some View {
        Label(lang.t("Educational visualisation built from the entered data. It is approximate and is not a diagnostic tool.", "عرض تعليمي تقريبي مبني على البيانات المُدخلة، وليس أداة تشخيص."),
              systemImage: "exclamationmark.shield")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
    }
}

struct CreditsView: View {
    @Environment(\.appLanguage) private var lang
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section(lang.t("Anatomical models", "النماذج التشريحية")) {
                    Text("3D anatomy derived from the Z-Anatomy project (z-anatomy.com), itself based on BodyParts3D © The Database Center for Life Science (DBCLS), licensed under CC BY-SA. Models were cleaned, decimated and split into layers for mobile use.")
                        .font(.callout)
                    Text("Female anatomy (skin, pelvis, uterus, ovaries, uterine tubes, vagina and uterine vessels) from the Human Reference Atlas 3D Reference Object Library (HuBMAP / Visible Human Female), licensed under CC BY 4.0. The female skin was reposed to match the skeleton.")
                        .font(.callout)
                }
                .environment(\.layoutDirection, .leftToRight)
                Section(lang.t("Disclaimer", "تنبيه")) {
                    Text(lang.t("VitaScope is an educational visualisation tool. Disease depictions are schematic approximations driven by the data entered and must not be used for diagnosis or treatment decisions.",
                                "VitaScope أداة عرض تعليمية. تمثيل الأمراض تقريبي ومبني على البيانات المُدخلة، ولا يجوز استخدامه للتشخيص أو لاتخاذ قرارات علاجية."))
                        .font(.callout)
                }
            }
            .navigationTitle(lang.t("About", "حول التطبيق"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(lang.t("Done", "تم")) { dismiss() } } }
        }
    }
}

/// Explains the moving objects of a chapter's animation ("● Clot  ● Blood").
struct MotionLegend: View {
    let motions: [StoryMotion]
    let lang: AppLanguage

    private var items: [(String, Color)] {
        var seen: Set<String> = []
        var out: [(String, Color)] = []
        for m in motions {
            if m.type == "flow" || m.type == "pulse" {
                let kind = ParticleKind(name: m.kind ?? (m.type == "pulse" ? "impulse" : nil))
                guard seen.insert(kind.rawValue).inserted else { continue }
                out.append((kind.title(lang), Color(kind.color)))
            } else if m.type == "wave", seen.insert("wave").inserted {
                out.append((lang.t("Active area", "منطقة نشطة"), Color(red: 1, green: 0.78, blue: 0.25)))
            }
        }
        return out
    }

    var body: some View {
        let list = items
        if !list.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(list, id: \.0) { title, color in
                        HStack(spacing: 5) {
                            Circle().fill(color).frame(width: 9, height: 9)
                                .shadow(color: color.opacity(0.8), radius: 3)
                            Text(title).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .transition(.opacity)
        }
    }
}
