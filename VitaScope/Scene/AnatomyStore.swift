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

    private var prefetching = false

    /// Starts parsing every layer file (both sexes) in the background. Safe to call more than once.
    /// Layers shown by default are parsed together; the others follow one at a time, so building their
    /// entities never stalls the interface for long. A viewer that needs a file sooner starts it at once.
    func prefetch(after delay: Duration = .zero) {
        guard !prefetching, let manifest else { return }
        prefetching = true
        func files(visible: Bool) -> [String] {
            AnatomyLayer.allCases.filter { $0.defaultSetting.visible == visible }.flatMap { layer in
                [manifest.layers[layer.rawValue]?.file, manifest.femaleLayers?[layer.rawValue]?.file].compactMap { $0 }
            }
        }
        Task { @MainActor in
            if delay > .zero { try? await Task.sleep(for: delay) }
            let first = files(visible: true)
            let tasks = first.map { template($0) }
            for task in tasks { _ = await task.value }
            for file in files(visible: false) { _ = await template(file).value }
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
            // Prefer the precompiled RealityKit file (Tools/compile_reality.sh): it loads without processing
            // USD on the device, which took anywhere from 1 to 37 s per launch.
            let compiled = (file as NSString).deletingPathExtension + ".reality"
            let candidates = [LaunchOptions.xUSD ? nil : AnatomyManifest.resourceURL(compiled), AnatomyManifest.resourceURL(file)]
            for url in candidates.compactMap({ $0 }) {
                do {
                    let root = try await Entity(contentsOf: url)
                    PerfLog.mark("parsed \(url.lastPathComponent)")
                    return root
                } catch {
                    // A compiled file that can't be read (e.g. built for another platform) falls back to USD.
                    print("VitaScope: failed to load \(url.lastPathComponent) – \(error)")
                }
            }
            return nil
        }
        loads[file] = task
        return task
    }
}
