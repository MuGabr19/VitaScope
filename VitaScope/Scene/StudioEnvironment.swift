import CoreGraphics
import Foundation
import RealityKit
import simd

/// A soft photographic studio used as image-based lighting: a large warm key softbox above and to the
/// right, a cooler fill on the left, a rim light behind and a dark floor. Wet tissue picks up real
/// reflections of these, which is most of what makes organs read as living tissue instead of plastic.
/// Generated procedurally (no asset), once per app run.
@MainActor
enum StudioEnvironment {
    private static var cached: EnvironmentResource?
    private static var loading: Task<EnvironmentResource?, Never>?

    static func resource() async -> EnvironmentResource? {
        if let cached { return cached }
        if let loading { return await loading.value }
        let task = Task { @MainActor () -> EnvironmentResource? in
            // ~130k pixels: built off the main thread so it never delays a frame.
            let made = await Task.detached(priority: .utility) { makeImage(width: 512, height: 256) }.value
            guard let image = made else { return nil }
            let env = try? await EnvironmentResource(equirectangular: image)
            cached = env
            return env
        }
        loading = task
        return await task.value
    }

    /// Equirectangular image: u = longitude (0 = behind, 0.5 = in front of the patient), v = latitude.
    nonisolated static func makeImage(width: Int, height: Int) -> CGImage? {
        struct Light { var dir: SIMD3<Float>; var color: SIMD3<Float>; var size: Float }
        func dir(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { simd_normalize(SIMD3(x, y, z)) }
        let lights = [
            Light(dir: dir(0.6, 0.9, 1.0), color: SIMD3(1.0, 0.95, 0.88) * 2.4, size: 0.42),    // key softbox
            Light(dir: dir(-1.0, 0.35, 0.7), color: SIMD3(0.78, 0.85, 1.0) * 1.0, size: 0.55),  // fill
            Light(dir: dir(0.0, 0.8, -1.0), color: SIMD3(1.0, 1.0, 1.0) * 1.4, size: 0.3),      // rim
            Light(dir: dir(0.2, 1.0, 0.1), color: SIMD3(1.0, 0.98, 0.95) * 0.9, size: 0.6)      // overhead
        ]
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let lat = (0.5 - (Float(y) + 0.5) / Float(height)) * .pi
            for x in 0..<width {
                let lon = ((Float(x) + 0.5) / Float(width)) * 2 * .pi - .pi
                let d = SIMD3<Float>(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
                // Dim warm-grey room, darker towards the floor.
                let up = max(d.y, -1)
                var c = SIMD3<Float>(0.10, 0.10, 0.11) * (0.55 + 0.45 * (up * 0.5 + 0.5))
                for l in lights {
                    let cosA = simd_dot(d, l.dir)
                    let edge = cos(l.size)
                    // Soft-edged area light.
                    let k = simd_clamp((cosA - edge) / (1 - edge), 0, 1)
                    c += l.color * (k * k * (3 - 2 * k))
                }
                // Tone-map into 8 bits (the environment is an LDR image).
                c = c / (c + SIMD3(repeating: 0.6)) * 1.25
                let i = (y * width + x) * 4
                pixels[i] = UInt8(clamping: Int(min(c.x, 1) * 255))
                pixels[i + 1] = UInt8(clamping: Int(min(c.y, 1) * 255))
                pixels[i + 2] = UInt8(clamping: Int(min(c.z, 1) * 255))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
