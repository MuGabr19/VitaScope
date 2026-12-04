import CoreGraphics
import Foundation
import QuartzCore

/// Developer launch arguments (ignored in normal use):
///   -vsSample <id>   open a sample patient (see `Patient.samples`) straight into the viewer
///   -vsPerf          log load phases, frame times and disease-update cost to stdout
///   -vsOrbit         slowly orbit the camera (repeatable perf runs)
enum LaunchOptions {
    private static let args = ProcessInfo.processInfo.arguments

    static var sampleID: String? {
        guard let i = args.firstIndex(of: "-vsSample"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static let perf = args.contains("-vsPerf")
    /// `-vsOpen`: start in open view.
    static let openView = args.contains("-vsOpen")
    // Temporary performance experiments.
    static let xNoMotion = args.contains("-xNoMotion")
    static let xNoShaders = args.contains("-xNoShaders")
    static let xNoTransparency = args.contains("-xNoTransparency")
    static let xNativeScale = args.contains("-xNativeScale")
    static let xTwoLights = args.contains("-xTwoLights")
    static let orbit = args.contains("-vsOrbit")
    static let xNoDissect = args.contains("-xNoDissect")
    static let xNoAbdomen = args.contains("-xNoAbdomen")
    /// Load the .usdz layers even when precompiled .reality files are bundled.
    static let xUSD = args.contains("-xUSD")
    static let xNoHDR = args.contains("-xNoHDR")
    /// `-xScale <n>`: render at this many pixels per point (default 2).
    static var xScale: CGFloat? {
        guard let i = args.firstIndex(of: "-xScale"), i + 1 < args.count, let v = Double(args[i + 1]) else { return nil }
        return CGFloat(v)
    }
    /// Hides the story panel and top bar (their blurred glass samples the 3D view every frame).
    static let xNoPanels = args.contains("-xNoPanels")

    /// `-vsFocus <region>`: camera region after loading (screenshots).
    static var focus: FocusRegion? {
        guard let i = args.firstIndex(of: "-vsFocus"), i + 1 < args.count else { return nil }
        return FocusRegion(rawValue: args[i + 1])
    }

    /// `-vsHide skin,muscles`: layers to hide initially.
    static var hiddenLayers: [AnatomyLayer] {
        guard let i = args.firstIndex(of: "-vsHide"), i + 1 < args.count else { return [] }
        return args[i + 1].split(separator: ",").compactMap { AnatomyLayer(rawValue: String($0)) }
    }

    /// `-vsChapter <n>`: story chapter to open.
    static var chapter: Int? {
        guard let i = args.firstIndex(of: "-vsChapter"), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }

    /// `-vsIsolate <name>`: show only the first structure whose name contains this (screenshots).
    static var isolate: String? {
        guard let i = args.firstIndex(of: "-vsIsolate"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// `-vsOpenView`: open the organ in view after loading.
    static let openAfterLoad = args.contains("-vsOpenView")

    /// `-vsLang ar|en`: interface language for this launch.
    static var language: AppLanguage? {
        guard let i = args.firstIndex(of: "-vsLang"), i + 1 < args.count else { return nil }
        return AppLanguage(rawValue: args[i + 1])
    }

    /// `-vsTab <condition|layers|explore|view|none>`: initial panel tab; `none` collapses the panel.
    static var tab: String? {
        guard let i = args.firstIndex(of: "-vsTab"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// Lightweight timing log, active only with `-vsPerf`.
/// Lines go to Documents/perf.log (stdout under `devicectl --console` can back up and stall the app).
enum PerfLog {
    private static let start = CACurrentMediaTime()
    private static let file: FileHandle? = {
        guard LaunchOptions.perf,
              let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("perf.log") else { return nil }
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    fileprivate static func write(_ line: String) {
        file?.write(Data((line + "\n").utf8))
    }

    static func mark(_ label: String) {
        guard LaunchOptions.perf else { return }
        write(String(format: "VSPERF %7.3fs  %@", CACurrentMediaTime() - start, label))
    }

    @discardableResult
    static func measure<T>(_ label: String, _ body: () -> T) -> T {
        guard LaunchOptions.perf else { return body() }
        let t0 = CACurrentMediaTime()
        let r = body()
        write(String(format: "VSPERF %@: %.1f ms", label, (CACurrentMediaTime() - t0) * 1000))
        return r
    }

    /// Frame-time statistics, printed every few seconds.
    final class Frames {
        private var samples: [Float] = []
        private var window: Float = 0

        func add(_ dt: Float) {
            guard LaunchOptions.perf, dt > 0 else { return }
            samples.append(dt)
            window += dt
            guard window >= 3 else { return }
            let sorted = samples.sorted()
            let avg = window / Float(samples.count)
            let p95 = sorted[min(sorted.count - 1, Int(Float(sorted.count) * 0.95))]
            let worst = sorted.last ?? 0
            let info = ProcessInfo.processInfo
            let gpu = GPUTimer.shared.takeAverage()
            PerfLog.write(String(format: "VSPERF fps %.1f  avg %.1f ms  p95 %.1f ms  worst %.1f ms  gpu %.1f ms  lowPower=%d thermal=%d",
                         1 / avg, avg * 1000, p95 * 1000, worst * 1000, gpu * 1000,
                         info.isLowPowerModeEnabled ? 1 : 0, info.thermalState.rawValue))
            samples.removeAll(keepingCapacity: true)
            window = 0
        }
    }
}


/// GPU time of each rendered frame (from the command buffer RealityKit hands to the post-process callback),
/// averaged per perf window. Only installed with -vsPerf.
final class GPUTimer: @unchecked Sendable {
    static let shared = GPUTimer()
    private let lock = NSLock()
    private var total: Double = 0
    private var count = 0

    func add(_ seconds: Double) {
        lock.lock(); total += seconds; count += 1; lock.unlock()
    }

    func takeAverage() -> Double {
        lock.lock(); defer { total = 0; count = 0; lock.unlock() }
        return count > 0 ? total / Double(count) : 0
    }
}
