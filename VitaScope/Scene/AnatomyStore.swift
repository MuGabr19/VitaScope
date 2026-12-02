import Foundation
import RealityKit

/// Loads the anatomy assets once per app run and hands each viewer its own copy.
///
/// Parsing the USDZ layers took several seconds every time a condition was opened. The store starts
/// parsing at app launch (while the user browses the library), keeps one template per file, and each
/// viewer gets a cheap clone that shares the meshes. The manifest is decoded once as well.
@MainActor
final class AnatomyStore {
    static let shared = AnatomyStore()

    let manifest: AnatomyManifest? = AnatomyManifest.load()
    private var loads: [String: Task<Entity?, Never>] = [:]

    private init() {}

    /// Starts parsing every layer file (both sexes) in the background. Safe to call more than once.
    func prefetch() {
        guard let manifest else { return }
        // Layers that are shown by default first, so the first viewer can open sooner.
        let ordered = AnatomyLayer.allCases.sorted { a, b in
            (a.defaultSetting.visible ? 0 : 1) < (b.defaultSetting.visible ? 0 : 1)
        }
        for layer in ordered {
            if let entry = manifest.layers[layer.rawValue] { _ = template(entry.file) }
            if let entry = manifest.femaleLayers?[layer.rawValue] { _ = template(entry.file) }
        }
    }

    /// A fresh copy of a layer file's entity tree (nil if the file is missing or unreadable).
    func instance(of file: String) async -> Entity? {
        guard let template = await template(file).value else { return nil }
        return template.clone(recursive: true)
    }

    private func template(_ file: String) -> Task<Entity?, Never> {
        if let task = loads[file] { return task }
        let task = Task { @MainActor () -> Entity? in
            guard let url = AnatomyManifest.resourceURL(file) else { return nil }
            do {
                let root = try await Entity(contentsOf: url)
                PerfLog.mark("parsed \(file)")
                return root
            } catch {
                print("VitaScope: failed to load \(file) – \(error)")
                return nil
            }
        }
        loads[file] = task
        return task
    }
}
