import CoreGraphics
import Foundation
import simd

struct DICOMSeriesInfo: Identifiable, Hashable {
    let id: String
    let description: String
    let modality: String
    let bodyPart: String
    let urls: [URL]
    var count: Int { urls.count }
}

enum ScanPlane: String, CaseIterable, Identifiable {
    case axial, coronal, sagittal
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct WindowPreset: Identifiable, Hashable {
    let id: String
    let center: Double
    let width: Double

    static let ct: [WindowPreset] = [
        WindowPreset(id: "Soft tissue", center: 40, width: 400),
        WindowPreset(id: "Lung", center: -600, width: 1500),
        WindowPreset(id: "Bone", center: 400, width: 1800),
        WindowPreset(id: "Brain", center: 40, width: 80),
        WindowPreset(id: "Liver", center: 60, width: 160)
    ]
}

/// A 3D scalar volume in DICOM patient coordinates (LPS, millimetres).
final class DICOMVolume: @unchecked Sendable {
    let nx: Int, ny: Int, nz: Int
    let voxels: [Int16]
    /// Millimetres between voxel centres along x (columns), y (rows) and z (slices).
    let spacing: SIMD3<Double>
    /// LPS position of voxel (0, 0, 0).
    let origin: SIMD3<Double>
    let axisX: SIMD3<Double>, axisY: SIMD3<Double>, axisZ: SIMD3<Double>
    let modality: String
    let title: String
    let bodyPart: String
    let defaultWindow: WindowPreset

    var isCT: Bool { modality == "CT" }

    init(nx: Int, ny: Int, nz: Int, voxels: [Int16], spacing: SIMD3<Double>, origin: SIMD3<Double>,
         axisX: SIMD3<Double>, axisY: SIMD3<Double>, axisZ: SIMD3<Double>,
         modality: String, title: String, bodyPart: String, defaultWindow: WindowPreset) {
        self.nx = nx; self.ny = ny; self.nz = nz
        self.voxels = voxels
        self.spacing = spacing
        self.origin = origin
        self.axisX = axisX; self.axisY = axisY; self.axisZ = axisZ
        self.modality = modality
        self.title = title
        self.bodyPart = bodyPart
        self.defaultWindow = defaultWindow
    }

    @inline(__always) func value(_ x: Int, _ y: Int, _ z: Int) -> Int16 {
        voxels[(z * ny + y) * nx + x]
    }

    /// LPS millimetres of a (fractional) voxel coordinate.
    func lps(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Double> {
        origin + axisX * (x * spacing.x) + axisY * (y * spacing.y) + axisZ * (z * spacing.z)
    }

    /// True when increasing z goes toward the head (so images can be drawn head-up).
    var zPointsUp: Bool { axisZ.z >= 0 }

    var valueRange: (Double, Double) {
        var lo = Int16.max, hi = Int16.min
        for v in voxels { lo = min(lo, v); hi = max(hi, v) }
        return (Double(lo), Double(hi))
    }

    // MARK: Slices

    func sliceCount(_ plane: ScanPlane) -> Int {
        switch plane {
        case .axial: return nz
        case .coronal: return ny
        case .sagittal: return nx
        }
    }

    /// Physical width / height of a slice image.
    func aspect(_ plane: ScanPlane) -> CGFloat {
        switch plane {
        case .axial: return CGFloat((Double(nx) * spacing.x) / (Double(ny) * spacing.y))
        case .coronal: return CGFloat((Double(nx) * spacing.x) / (Double(nz) * spacing.z))
        case .sagittal: return CGFloat((Double(ny) * spacing.y) / (Double(nz) * spacing.z))
        }
    }

    func image(_ plane: ScanPlane, index: Int, window: WindowPreset) -> CGImage? {
        let lo = window.center - window.width / 2
        let scale = 255 / max(window.width, 1)
        func gray(_ v: Int16) -> UInt8 {
            UInt8(max(0, min(255, (Double(v) - lo) * scale)))
        }
        let w: Int, h: Int
        var pixels: [UInt8]
        switch plane {
        case .axial:
            let z = max(0, min(nz - 1, index))
            w = nx; h = ny
            pixels = [UInt8](repeating: 0, count: w * h)
            for y in 0..<ny { for x in 0..<nx { pixels[y * w + x] = gray(value(x, y, z)) } }
        case .coronal:
            let y = max(0, min(ny - 1, index))
            w = nx; h = nz
            pixels = [UInt8](repeating: 0, count: w * h)
            for z in 0..<nz {
                let row = zPointsUp ? (nz - 1 - z) : z
                for x in 0..<nx { pixels[row * w + x] = gray(value(x, y, z)) }
            }
        case .sagittal:
            let x = max(0, min(nx - 1, index))
            w = ny; h = nz
            pixels = [UInt8](repeating: 0, count: w * h)
            for z in 0..<nz {
                let row = zPointsUp ? (nz - 1 - z) : z
                for y in 0..<ny { pixels[row * w + y] = gray(value(x, y, z)) }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

enum DICOMLoader {
    /// Reads every file under `folder` (headers only) and groups the images into series.
    static func scan(folder: URL) -> [DICOMSeriesInfo] {
        var groups: [String: (info: DICOMSlice, urls: [URL])] = [:]
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return [] }
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: Set(keys)).isRegularFile) == true else { continue }
            if url.lastPathComponent.uppercased() == "DICOMDIR" { continue }
            guard let slice = try? DICOMParser.parse(url: url, includePixels: false),
                  slice.rows > 0, slice.columns > 0, slice.samplesPerPixel == 1 else { continue }
            let key = slice.seriesUID.isEmpty ? "\(slice.rows)x\(slice.columns)" : slice.seriesUID
            if groups[key] == nil { groups[key] = (slice, []) }
            groups[key]?.urls.append(url)
        }
        return groups.map { key, g in
            DICOMSeriesInfo(id: key,
                            description: g.info.seriesDescription.isEmpty ? "Series" : g.info.seriesDescription,
                            modality: g.info.modality, bodyPart: g.info.bodyPart, urls: g.urls)
        }
        .sorted { $0.count > $1.count }
    }

    /// Builds a volume from one series, downsampling in-plane to at most `maxInPlane`
    /// pixels and to at most `maxSlices` slices to keep memory reasonable on a phone.
    static func load(_ series: DICOMSeriesInfo, maxInPlane: Int = 320, maxSlices: Int = 360,
                     progress: (Double) -> Void = { _ in }) throws -> DICOMVolume {
        var slices: [DICOMSlice] = []
        for (i, url) in series.urls.enumerated() {
            if let s = try? DICOMParser.parse(url: url), s.hasPixels, s.samplesPerPixel == 1,
               s.bitsAllocated == 16 || s.bitsAllocated == 8 {
                slices.append(s)
            }
            progress(Double(i + 1) / Double(series.urls.count) * 0.7)
        }
        // Keep the dominant image size.
        let sizes = Dictionary(grouping: slices, by: { "\($0.rows)x\($0.columns)" })
        guard let dominant = sizes.max(by: { $0.value.count < $1.value.count })?.value, let first = dominant.first else {
            throw DICOMError.noImages
        }

        let o = first.orientation
        let rowDir = simd_normalize(SIMD3(o[0], o[1], o[2]))
        let colDir = simd_normalize(SIMD3(o[3], o[4], o[5]))
        let normal = simd_normalize(simd_cross(rowDir, colDir))

        let ordered = dominant.sorted {
            if let a = $0.position, let b = $1.position { return simd_dot(a, normal) < simd_dot(b, normal) }
            return $0.instanceNumber < $1.instanceNumber
        }
        var gaps: [Double] = []
        for i in 1..<max(ordered.count, 1) {
            if let a = ordered[i - 1].position, let b = ordered[i].position {
                let g = abs(simd_dot(b - a, normal))
                if g > 1e-3 { gaps.append(g) }
            }
        }
        gaps.sort()
        let sliceGap = gaps.isEmpty ? (first.sliceThickness ?? 1) : gaps[gaps.count / 2]

        let d = max(1, Int((Double(max(first.columns, first.rows)) / Double(maxInPlane)).rounded(.up)))
        let zStep = max(1, Int((Double(ordered.count) / Double(maxSlices)).rounded(.up)))
        let nx = first.columns / d, ny = first.rows / d
        let used = stride(from: 0, to: ordered.count, by: zStep).map { ordered[$0] }
        let nz = used.count
        var voxels = [Int16](repeating: 0, count: nx * ny * nz)
        let invArea = 1 / Float(d * d)

        for (z, s) in used.enumerated() {
            let v = s.values()
            let cols = s.columns
            for y in 0..<ny {
                for x in 0..<nx {
                    var sum: Float = 0
                    for dy in 0..<d {
                        let rowBase = (y * d + dy) * cols + x * d
                        for dx in 0..<d { sum += v[rowBase + dx] }
                    }
                    voxels[(z * ny + y) * nx + x] = Int16(max(-32768, min(32767, (sum * invArea).rounded())))
                }
            }
            progress(0.7 + 0.3 * Double(z + 1) / Double(nz))
        }

        let half = Double(d - 1) / 2
        let origin = (used[0].position ?? .zero)
            + rowDir * (first.columnSpacing * half) + colDir * (first.rowSpacing * half)
        let window: WindowPreset
        if first.modality == "CT" {
            window = WindowPreset.ct[0]
        } else if let c = first.windowCenter, let w = first.windowWidth {
            window = WindowPreset(id: "Default", center: c, width: w)
        } else {
            window = WindowPreset(id: "Default", center: 500, width: 1000)
        }
        return DICOMVolume(nx: nx, ny: ny, nz: nz, voxels: voxels,
                           spacing: SIMD3(first.columnSpacing * Double(d), first.rowSpacing * Double(d), sliceGap * Double(zStep)),
                           origin: origin, axisX: rowDir, axisY: colDir, axisZ: normal,
                           modality: first.modality, title: series.description, bodyPart: first.bodyPart, defaultWindow: window)
    }
}
