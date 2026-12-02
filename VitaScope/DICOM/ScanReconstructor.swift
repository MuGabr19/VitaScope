import Foundation
import simd

/// A reconstructed surface in body coordinates (metres, Y up, facing +Z, +X = patient's left).
struct ScanMesh: Sendable {
    let name: String
    let tissue: Tissue
    let positions: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
    let indices: [UInt32]
}

enum ScanStructure: String, CaseIterable, Identifiable, Sendable {
    case body, bone, lungs, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .body: return "Body surface"
        case .bone: return "Bones"
        case .lungs: return "Lungs & airways"
        case .custom: return "Custom threshold"
        }
    }
}

/// Builds patient-specific surfaces from a DICOM volume with thresholds, connected
/// components and Surface Nets (no machine learning, runs fully on device).
enum ScanReconstructor {
    struct Grid {
        let nx: Int, ny: Int, nz: Int
        let fx: Int, fy: Int, fz: Int
        var hu: [Float]
        @inline(__always) func index(_ x: Int, _ y: Int, _ z: Int) -> Int { (z * ny + y) * nx + x }
    }

    static func reconstruct(_ volume: DICOMVolume, structures: Set<ScanStructure>, customThreshold: Float,
                            progress: (Double) -> Void = { _ in }) -> [ScanMesh] {
        let grid = downsample(volume)
        progress(0.15)
        var meshes: [ScanMesh] = []
        let ct = volume.isCT
        var outside: [Bool]?
        func outsideAir() -> [Bool] {
            if let outside { return outside }
            let o = floodFromBorder(grid) { $0 < -300 }
            outside = o
            return o
        }

        let steps = Double(max(structures.count, 1))
        var done = 0.0
        for s in ScanStructure.allCases where structures.contains(s) {
            var mask: [Bool]
            var tissue: Tissue
            switch s {
            case .body:
                guard ct else { continue }
                mask = grid.hu.map { $0 > -300 }
                mask = largestComponents(mask, grid, keepFraction: 0.5)
                tissue = .scan
            case .bone:
                guard ct else { continue }
                mask = grid.hu.map { $0 > 220 }
                mask = largestComponents(mask, grid, keepFraction: 0.002)
                tissue = .bone
            case .lungs:
                guard ct else { continue }
                let out = outsideAir()
                mask = zip(grid.hu, out).map { $0 < -500 && !$1 }
                mask = largestComponents(mask, grid, keepFraction: 0.05)
                tissue = .lung
            case .custom:
                mask = grid.hu.map { $0 > customThreshold }
                mask = largestComponents(mask, grid, keepFraction: 0.01)
                tissue = .organ
            }
            let field = blur(mask, grid)
            if let mesh = surfaceNets(field, grid, iso: 0.5, volume: volume, name: s.title, tissue: tissue) {
                meshes.append(mesh)
            }
            done += 1
            progress(0.15 + 0.85 * done / steps)
        }
        return meshes
    }

    // MARK: Grid

    /// Averages blocks so voxels are roughly isotropic and the longest side is ~150 voxels.
    static func downsample(_ v: DICOMVolume) -> Grid {
        let extent = SIMD3(Double(v.nx) * v.spacing.x, Double(v.ny) * v.spacing.y, Double(v.nz) * v.spacing.z)
        let target = max(2.0, max(extent.x, max(extent.y, extent.z)) / 150)
        let fx = max(1, Int((target / v.spacing.x).rounded()))
        let fy = max(1, Int((target / v.spacing.y).rounded()))
        let fz = max(1, Int((target / v.spacing.z).rounded()))
        let nx = max(1, v.nx / fx), ny = max(1, v.ny / fy), nz = max(1, v.nz / fz)
        var hu = [Float](repeating: 0, count: nx * ny * nz)
        let inv = 1 / Float(fx * fy * fz)
        for z in 0..<nz {
            for y in 0..<ny {
                for x in 0..<nx {
                    var sum: Float = 0
                    for dz in 0..<fz {
                        for dy in 0..<fy {
                            for dx in 0..<fx {
                                sum += Float(v.value(x * fx + dx, y * fy + dy, z * fz + dz))
                            }
                        }
                    }
                    hu[(z * ny + y) * nx + x] = sum * inv
                }
            }
        }
        return Grid(nx: nx, ny: ny, nz: nz, fx: fx, fy: fy, fz: fz, hu: hu)
    }

    /// Marks voxels connected to the volume border that satisfy `pass` (outside air).
    static func floodFromBorder(_ g: Grid, pass: (Float) -> Bool) -> [Bool] {
        var seen = [Bool](repeating: false, count: g.hu.count)
        var stack: [Int] = []
        func push(_ x: Int, _ y: Int, _ z: Int) {
            let i = g.index(x, y, z)
            if !seen[i] && pass(g.hu[i]) { seen[i] = true; stack.append(i) }
        }
        for z in 0..<g.nz {
            for y in 0..<g.ny { push(0, y, z); push(g.nx - 1, y, z) }
            for x in 0..<g.nx { push(x, 0, z); push(x, g.ny - 1, z) }
        }
        while let i = stack.popLast() {
            let x = i % g.nx, y = (i / g.nx) % g.ny, z = i / (g.nx * g.ny)
            if x > 0 { push(x - 1, y, z) }
            if x < g.nx - 1 { push(x + 1, y, z) }
            if y > 0 { push(x, y - 1, z) }
            if y < g.ny - 1 { push(x, y + 1, z) }
            if z > 0 { push(x, y, z - 1) }
            if z < g.nz - 1 { push(x, y, z + 1) }
        }
        return seen
    }

    /// Keeps connected components larger than `keepFraction` of the biggest one.
    static func largestComponents(_ mask: [Bool], _ g: Grid, keepFraction: Double) -> [Bool] {
        var label = [Int32](repeating: 0, count: mask.count)
        var sizes: [Int] = [0]
        var stack: [Int] = []
        for start in 0..<mask.count where mask[start] && label[start] == 0 {
            let id = Int32(sizes.count)
            var size = 0
            label[start] = id
            stack.append(start)
            let plane = g.nx * g.ny
            while let i = stack.popLast() {
                size += 1
                let x = i % g.nx, y = (i / g.nx) % g.ny, z = i / plane
                if x > 0, mask[i - 1], label[i - 1] == 0 { label[i - 1] = id; stack.append(i - 1) }
                if x < g.nx - 1, mask[i + 1], label[i + 1] == 0 { label[i + 1] = id; stack.append(i + 1) }
                if y > 0, mask[i - g.nx], label[i - g.nx] == 0 { label[i - g.nx] = id; stack.append(i - g.nx) }
                if y < g.ny - 1, mask[i + g.nx], label[i + g.nx] == 0 { label[i + g.nx] = id; stack.append(i + g.nx) }
                if z > 0, mask[i - plane], label[i - plane] == 0 { label[i - plane] = id; stack.append(i - plane) }
                if z < g.nz - 1, mask[i + plane], label[i + plane] == 0 { label[i + plane] = id; stack.append(i + plane) }
            }
            sizes.append(size)
        }
        guard let biggest = sizes.max(), biggest > 0 else { return mask }
        let minSize = Int(Double(biggest) * keepFraction)
        return label.map { $0 > 0 && sizes[Int($0)] >= max(minSize, 8) }
    }

    /// 3×3×3 box blur of a binary mask, giving a smooth field for the iso-surface.
    static func blur(_ mask: [Bool], _ g: Grid) -> [Float] {
        var a = mask.map { $0 ? Float(1) : 0 }
        var b = a
        // Separable: x, then y, then z.
        for axis in 0..<3 {
            for z in 0..<g.nz {
                for y in 0..<g.ny {
                    for x in 0..<g.nx {
                        var sum: Float = 0
                        var n: Float = 0
                        for d in -1...1 {
                            var xx = x, yy = y, zz = z
                            if axis == 0 { xx += d } else if axis == 1 { yy += d } else { zz += d }
                            if xx < 0 || yy < 0 || zz < 0 || xx >= g.nx || yy >= g.ny || zz >= g.nz { continue }
                            sum += a[g.index(xx, yy, zz)]
                            n += 1
                        }
                        b[g.index(x, y, z)] = sum / n
                    }
                }
            }
            swap(&a, &b)
        }
        return a
    }

    // MARK: Surface Nets

    private static let corners: [SIMD3<Int>] = [
        SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0),
        SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(0, 1, 1), SIMD3(1, 1, 1)
    ]
    private static let edges: [(Int, Int)] = [
        (0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)
    ]

    /// Surface Nets iso-surface. Faces are wound so normals point out of the region
    /// where `field > iso` (validated against a sphere: closed and outward-facing).
    static func surfaceNets(_ f: [Float], _ g: Grid, iso: Float, volume: DICOMVolume,
                            name: String, tissue: Tissue) -> ScanMesh? {
        guard g.nx > 2, g.ny > 2, g.nz > 2 else { return nil }
        var cellVertex = [Int32](repeating: -1, count: f.count)
        var grid: [SIMD3<Float>] = []
        var v = [Float](repeating: 0, count: 8)

        for k in 0..<(g.nz - 1) {
            for j in 0..<(g.ny - 1) {
                for i in 0..<(g.nx - 1) {
                    var insideCount = 0
                    for c in 0..<8 {
                        let o = corners[c]
                        v[c] = f[g.index(i + o.x, j + o.y, k + o.z)]
                        if v[c] > iso { insideCount += 1 }
                    }
                    if insideCount == 0 || insideCount == 8 { continue }
                    var acc = SIMD3<Float>(0, 0, 0)
                    var n: Float = 0
                    for (a, b) in edges where (v[a] > iso) != (v[b] > iso) {
                        let t = (iso - v[a]) / (v[b] - v[a])
                        let pa = SIMD3<Float>(Float(corners[a].x), Float(corners[a].y), Float(corners[a].z))
                        let pb = SIMD3<Float>(Float(corners[b].x), Float(corners[b].y), Float(corners[b].z))
                        acc += pa + (pb - pa) * t
                        n += 1
                    }
                    cellVertex[g.index(i, j, k)] = Int32(grid.count)
                    grid.append(SIMD3<Float>(Float(i), Float(j), Float(k)) + acc / n)
                }
            }
        }
        guard !grid.isEmpty else { return nil }

        var indices: [UInt32] = []
        let dims = [g.nx, g.ny, g.nz]
        for axis in 0..<3 {
            let u = (axis + 1) % 3, w = (axis + 2) % 3
            for k in 0..<g.nz {
                for j in 0..<g.ny {
                    for i in 0..<g.nx {
                        let p = [i, j, k]
                        if p[axis] + 1 >= dims[axis] || p[u] < 1 || p[w] < 1 { continue }
                        var q = p
                        q[axis] += 1
                        let a = f[g.index(p[0], p[1], p[2])] > iso
                        let b = f[g.index(q[0], q[1], q[2])] > iso
                        if a == b { continue }
                        func cell(_ du: Int, _ dw: Int) -> Int32 {
                            var c = p
                            c[u] -= du
                            c[w] -= dw
                            return cellVertex[g.index(c[0], c[1], c[2])]
                        }
                        let c0 = cell(1, 1), c1 = cell(0, 1), c2 = cell(0, 0), c3 = cell(1, 0)
                        if c0 < 0 || c1 < 0 || c2 < 0 || c3 < 0 { continue }
                        let i0 = UInt32(c0), i1 = UInt32(c1), i2 = UInt32(c2), i3 = UInt32(c3)
                        if a {
                            indices.append(contentsOf: [i0, i1, i2, i0, i2, i3])
                        } else {
                            indices.append(contentsOf: [i0, i2, i1, i0, i3, i2])
                        }
                    }
                }
            }
        }
        guard !indices.isEmpty else { return nil }

        // Grid → volume voxel → LPS mm → body metres (x, z, -y) / 1000.
        let half = SIMD3<Float>(Float(g.fx - 1), Float(g.fy - 1), Float(g.fz - 1)) * 0.5
        let positions: [SIMD3<Float>] = grid.map { gp in
            let vx = Double(gp.x * Float(g.fx) + half.x)
            let vy = Double(gp.y * Float(g.fy) + half.y)
            let vz = Double(gp.z * Float(g.fz) + half.z)
            let l = volume.lps(vx, vy, vz)
            return SIMD3<Float>(Float(l.x / 1000), Float(l.z / 1000), Float(-l.y / 1000))
        }

        // LPS→body is a proper rotation, but the volume axes may be left-handed; fix winding if so.
        let handed = simd_dot(simd_cross(volume.axisX, volume.axisY), volume.axisZ)
        if handed < 0 {
            for t in stride(from: 0, to: indices.count, by: 3) { indices.swapAt(t + 1, t + 2) }
        }

        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        for t in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[t]), b = Int(indices[t + 1]), c = Int(indices[t + 2])
            let n = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            normals[a] += n; normals[b] += n; normals[c] += n
        }
        normals = normals.map { simd_length($0) > 1e-12 ? simd_normalize($0) : SIMD3<Float>(0, 1, 0) }
        return ScanMesh(name: name, tissue: tissue, positions: positions, normals: normals, indices: indices)
    }
}
