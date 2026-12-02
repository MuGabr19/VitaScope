import Foundation
import RealityKit
import simd

typealias Vec3 = SIMD3<Float>

@inline(__always) func pt(_ x: Float, _ y: Float, _ z: Float) -> Vec3 { Vec3(x, y, z) }

@inline(__always) func clampf(_ v: Float, _ lo: Float, _ hi: Float) -> Float { min(max(v, lo), hi) }

enum MeshFactory {
    static let unitSphere: MeshResource = .generateSphere(radius: 1)
}

/// Axis-aligned bounds in body coordinates.
struct Bounds {
    var lo: Vec3
    var hi: Vec3

    var center: Vec3 { (lo + hi) * 0.5 }
    var size: Vec3 { hi - lo }

    func point(rel: Vec3) -> Vec3 { lo + size * rel }

    func union(_ other: Bounds) -> Bounds {
        Bounds(lo: simd_min(lo, other.lo), hi: simd_max(hi, other.hi))
    }

    /// Distance from a point to the box (0 if inside).
    func distance(to p: Vec3) -> Float {
        let q = simd_clamp(p, lo, hi)
        return simd_distance(p, q)
    }
}

/// CPU copy of a mesh's triangles for tap picking (built on first use, per model).
struct PickMesh {
    let positions: [Vec3]
    let indices: [UInt32]
    let lo: Vec3
    let hi: Vec3

    init?(_ resource: MeshResource) {
        var positions: [Vec3] = []
        var indices: [UInt32] = []
        for model in resource.contents.models {
            for part in model.parts {
                let base = UInt32(positions.count)
                positions.append(contentsOf: part.positions.elements)
                if let tri = part.triangleIndices?.elements { indices.append(contentsOf: tri.map { $0 + base }) }
            }
        }
        guard let first = positions.first, indices.count >= 3 else { return nil }
        var lo = first, hi = first
        for p in positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        self.positions = positions
        self.indices = indices
        self.lo = lo - 0.001
        self.hi = hi + 0.001
    }

    /// Nearest accepted hit distance along the ray (Möller–Trumbore), or nil.
    func intersect(origin o: Vec3, direction d: Vec3, accept: (Vec3) -> Bool) -> Float? {
        // Slab test against the bounding box first.
        let inv = 1 / d
        let t0 = (lo - o) * inv, t1 = (hi - o) * inv
        let tNear = simd_reduce_max(simd_min(t0, t1)), tFar = simd_reduce_min(simd_max(t0, t1))
        guard tFar >= max(tNear, 0) else { return nil }

        var best = Float.infinity
        var i = 0
        while i + 2 < indices.count {
            let a = positions[Int(indices[i])], b = positions[Int(indices[i + 1])], c = positions[Int(indices[i + 2])]
            i += 3
            let e1 = b - a, e2 = c - a
            let pv = simd_cross(d, e2)
            let det = simd_dot(e1, pv)
            if abs(det) < 1e-12 { continue }
            let invDet = 1 / det
            let tv = o - a
            let u = simd_dot(tv, pv) * invDet
            if u < 0 || u > 1 { continue }
            let qv = simd_cross(tv, e1)
            let v = simd_dot(d, qv) * invDet
            if v < 0 || u + v > 1 { continue }
            let t = simd_dot(e2, qv) * invDet
            if t > 0 && t < best && accept(o + d * t) { best = t }
        }
        return best.isFinite ? best : nil
    }
}

/// Procedural unit-radius pathology meshes (scaled per lesion): a subdivided icosphere
/// displaced into lobulated, spiculated or smooth shapes. Cached per style and seed.
@MainActor
enum LesionMesh {
    private static var cache: [String: MeshResource] = [:]

    static func mesh(_ style: TumorStyle, seed: Int) -> MeshResource {
        let key = "\(style.rawValue)-\(seed % 8)"
        if let m = cache[key] { return m }
        let m = build(style, seed: seed % 8) ?? MeshFactory.unitSphere
        cache[key] = m
        return m
    }

    private static func hash(_ i: Int) -> Float {
        var x = UInt32(truncatingIfNeeded: i &* 747_796_405 &+ 2_891_336_453)
        x = ((x >> ((x >> 28) &+ 4)) ^ x) &* 277_803_737
        x = (x >> 22) ^ x
        return Float(x) / Float(UInt32.max)
    }

    private static func randomDirection(_ i: Int) -> Vec3 {
        let u = hash(i * 2 + 1) * 2 - 1, phi = hash(i * 2 + 2) * 2 * .pi
        let r = sqrt(max(0, 1 - u * u))
        return Vec3(r * cos(phi), u, r * sin(phi))
    }

    private static func build(_ style: TumorStyle, seed: Int) -> MeshResource? {
        var (positions, indices) = icosphere(subdivisions: style == .spiculated ? 4 : 3)
        let base = seed * 97
        // Lobes: a few broad bumps; spicules: many narrow spikes.
        let lobes = (0..<(style == .smooth ? 3 : 7)).map { (randomDirection(base + $0), 0.5 + hash(base + 50 + $0)) }
        // Spicules: many short, irregular strands of tumour reaching into the surrounding tissue.
        let spikes = style == .spiculated ? (0..<34).map { (randomDirection(base + 200 + $0), 0.12 + 0.38 * pow(hash(base + 300 + $0), 2)) } : []
        let lobeAmp: Float
        switch style {
        case .smooth: lobeAmp = 0.05
        case .lobulated: lobeAmp = 0.22
        case .spiculated: lobeAmp = 0.16
        case .infiltrative: lobeAmp = 0.32
        }
        for i in positions.indices {
            let n = simd_normalize(positions[i])
            var r: Float = 1
            for (d, w) in lobes { r += lobeAmp * w * pow(max(0, simd_dot(n, d)), 3) }
            for (d, len) in spikes { r += len * pow(max(0, simd_dot(n, d)), 160) }
            // Fine surface irregularity.
            r += 0.03 * sin(n.x * 17 + Float(seed)) * sin(n.y * 13) * sin(n.z * 19 + 1)
            if style == .infiltrative { r *= 1 + 0.25 * n.x * n.x }
            positions[i] = n * r
        }
        var normals = [Vec3](repeating: .zero, count: positions.count)
        var t = 0
        while t + 2 < indices.count {
            let a = Int(indices[t]), b = Int(indices[t + 1]), c = Int(indices[t + 2])
            let fn = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            normals[a] += fn; normals[b] += fn; normals[c] += fn
            t += 3
        }
        normals = normals.map { simd_length($0) > 0 ? simd_normalize($0) : Vec3(0, 1, 0) }
        var d = MeshDescriptor(name: "lesion-\(style.rawValue)")
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        d.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [d])
    }

    private static func icosphere(subdivisions: Int) -> ([Vec3], [UInt32]) {
        let t: Float = (1 + sqrt(5)) / 2
        var v: [Vec3] = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t),
                         (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)].map { simd_normalize(Vec3($0.0, $0.1, $0.2)) }
        var f: [UInt32] = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                           3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
        for _ in 0..<subdivisions {
            var mid: [UInt64: UInt32] = [:]
            func midpoint(_ a: UInt32, _ b: UInt32) -> UInt32 {
                let key = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
                if let m = mid[key] { return m }
                v.append(simd_normalize((v[Int(a)] + v[Int(b)]) / 2))
                let i = UInt32(v.count - 1)
                mid[key] = i
                return i
            }
            var next: [UInt32] = []
            next.reserveCapacity(f.count * 4)
            var i = 0
            while i + 2 < f.count {
                let a = f[i], b = f[i + 1], c = f[i + 2]
                let ab = midpoint(a, b), bc = midpoint(b, c), ca = midpoint(c, a)
                next += [a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]
                i += 3
            }
            f = next
        }
        return (v, f)
    }
}

/// Coarse solid occupancy of a mesh (about 20 cells along its longest side), for fast "does this ray pass
/// through the structure" questions (the cutaway asks dozens of them per camera move). The surface is
/// rasterised from the triangles, then everything not reachable from outside is filled as interior.
struct OccupancyGrid {
    private let lo: Vec3
    private let cell: Vec3
    private let dims: SIMD3<Int>
    private var bits: [UInt64]

    init?(_ mesh: PickMesh, resolution: Int = 20) {
        let size = mesh.hi - mesh.lo
        let longest = simd_reduce_max(size)
        guard longest > 0 else { return nil }
        let n = SIMD3<Int>(max(2, Int((size.x / longest * Float(resolution)).rounded(.up))),
                           max(2, Int((size.y / longest * Float(resolution)).rounded(.up))),
                           max(2, Int((size.z / longest * Float(resolution)).rounded(.up))))
        lo = mesh.lo
        dims = n
        cell = size / Vec3(Float(n.x), Float(n.y), Float(n.z))
        bits = [UInt64](repeating: 0, count: (n.x * n.y * n.z + 63) / 64)

        // Surface: sample each triangle densely enough that no cell it crosses is skipped.
        var surface = [Bool](repeating: false, count: n.x * n.y * n.z)
        let minCell = simd_reduce_min(cell)
        var i = 0
        let idx = mesh.indices, pos = mesh.positions
        while i + 2 < idx.count {
            let a = pos[Int(idx[i])], b = pos[Int(idx[i + 1])], c = pos[Int(idx[i + 2])]
            i += 3
            let edge = max(simd_distance(a, b), simd_distance(b, c), simd_distance(c, a))
            let steps = min(24, max(1, Int(edge / (minCell * 0.5)) + 1))
            for u in 0...steps {
                for v in 0...(steps - u) {
                    let fu = Float(u) / Float(steps), fv = Float(v) / Float(steps)
                    let p = a + (b - a) * fu + (c - a) * fv
                    if let k = index(of: p) { surface[k] = true }
                }
            }
        }
        // Flood the outside from the border; whatever it can't reach is the structure.
        var outside = [Bool](repeating: false, count: surface.count)
        var stack: [SIMD3<Int>] = []
        for z in 0..<n.z { for y in 0..<n.y { for x in 0..<n.x
            where x == 0 || y == 0 || z == 0 || x == n.x - 1 || y == n.y - 1 || z == n.z - 1 {
            let k = x + n.x * (y + n.y * z)
            if !surface[k] && !outside[k] { outside[k] = true; stack.append(SIMD3(x, y, z)) }
        } } }
        while let p = stack.popLast() {
            for d in [SIMD3(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, -1, 0), SIMD3(0, 0, 1), SIMD3(0, 0, -1)] {
                let q = p &+ d
                guard q.x >= 0, q.y >= 0, q.z >= 0, q.x < n.x, q.y < n.y, q.z < n.z else { continue }
                let k = q.x + n.x * (q.y + n.y * q.z)
                if !surface[k] && !outside[k] { outside[k] = true; stack.append(q) }
            }
        }
        for k in 0..<surface.count where !outside[k] { bits[k >> 6] |= 1 << UInt64(k & 63) }
    }

    private func index(of p: Vec3) -> Int? {
        let f = (p - lo) / cell
        let x = Int(f.x), y = Int(f.y), z = Int(f.z)
        guard f.x >= 0, f.y >= 0, f.z >= 0 else { return nil }
        let cx = min(x, dims.x - 1), cy = min(y, dims.y - 1), cz = min(z, dims.z - 1)
        guard x <= dims.x, y <= dims.y, z <= dims.z else { return nil }
        return cx + dims.x * (cy + dims.y * cz)
    }

    private func solid(_ p: Vec3) -> Bool {
        guard let k = index(of: p) else { return false }
        return bits[k >> 6] & (1 << UInt64(k & 63)) != 0
    }

    /// Whether the ray `o + d·t`, 0 ≤ t < maxT, passes through the structure.
    func hit(origin o: Vec3, direction d: Vec3, maxT: Float) -> Bool {
        let hi = lo + cell * Vec3(Float(dims.x), Float(dims.y), Float(dims.z))
        let inv = 1 / d
        let t0 = (lo - o) * inv, t1 = (hi - o) * inv
        let tNear = max(simd_reduce_max(simd_min(t0, t1)), 0)
        let tFar = min(simd_reduce_min(simd_max(t0, t1)), maxT)
        guard tFar > tNear else { return false }
        let step = simd_reduce_min(cell) * 0.5 / max(simd_length(d), 1e-6)
        var t = tNear + step * 0.5
        while t < tFar {
            if solid(o + d * t) { return true }
            t += step
        }
        return false
    }
}
