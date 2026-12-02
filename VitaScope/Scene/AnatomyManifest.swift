import Foundation

/// Index of the anatomy assets produced by `Tools/build_anatomy.py`.
struct AnatomyManifest: Decodable {
    struct Structure: Decodable {
        let name: String
        let layer: String
        let tissue: String
        let motion: String
        let min: [Float]
        let max: [Float]
        let triangles: Int
        let members: [String]
        let sex: String?
        /// Anatomical groups the structure belongs to (e.g. "Brainstem", "Metacarpal bones").
        var groups: [String]? = nil

        var bounds: Bounds {
            Bounds(lo: Vec3(min[0], min[1], min[2]), hi: Vec3(max[0], max[1], max[2]))
        }
    }

    struct Layer: Decodable {
        let file: String
        let structures: [String]
    }

    let version: Int
    let layers: [String: Layer]
    let femaleLayers: [String: Layer]?
    let structures: [String: Structure]

    static func resourceURL(_ file: String) -> URL? {
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Anatomy")
            ?? Bundle.main.url(forResource: name, withExtension: ext)
    }

    static func load() -> AnatomyManifest? {
        guard let url = resourceURL("manifest.json"), let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(AnatomyManifest.self, from: data)
        } catch {
            print("VitaScope: manifest decode failed – \(error)")
            return nil
        }
    }
}
