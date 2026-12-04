import Metal
import RealityKit
import SwiftUI
import UIKit

/// Hosts the RealityKit scene in a non-AR ARView with custom orbit/pan/zoom/tap gestures.
struct AnatomyView: UIViewRepresentable {
    let scene: BodyScene
    var onSelect: (String?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(scene: scene, onSelect: onSelect)
    }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions.insert(.disableMotionBlur)
        view.renderOptions.insert(.disableCameraGrain)
        view.renderOptions.insert(.disableDepthOfField)
        // Nothing to ground or occlude in a non-AR anatomy view; skipping these passes saves frame time.
        view.renderOptions.formUnion([.disableGroundingShadows, .disableAREnvironmentLighting, .disablePersonOcclusion, .disableFaceMesh])
        // Render at 2× instead of the native 3×: half the pixels to shade, no visible loss on a phone.
        if !LaunchOptions.xNativeScale {
            view.contentScaleFactor = min(UIScreen.main.scale, LaunchOptions.xScale ?? 2)
        }
        if LaunchOptions.xNoHDR { view.renderOptions.insert(.disableHDR) }
        if LaunchOptions.perf {
            // Measures how long the GPU spends on each frame (copying the frame through unchanged).
            view.renderCallbacks.postProcess = { context in
                if let blit = context.commandBuffer.makeBlitCommandEncoder() {
                    blit.copy(from: context.sourceColorTexture, to: context.targetColorTexture)
                    blit.endEncoding()
                }
                context.commandBuffer.addCompletedHandler { buffer in
                    let seconds = buffer.gpuEndTime - buffer.gpuStartTime
                    if seconds > 0 && seconds < 1 { GPUTimer.shared.add(seconds) }
                }
            }
        }
        scene.attach(to: view)
        context.coordinator.install(on: view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.onSelect = onSelect
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let scene: BodyScene
        var onSelect: (String?) -> Void
        private weak var view: ARView?

        init(scene: BodyScene, onSelect: @escaping (String?) -> Void) {
            self.scene = scene
            self.onSelect = onSelect
        }

        func install(on view: ARView) {
            self.view = view
            let orbit = UIPanGestureRecognizer(target: self, action: #selector(handleOrbit(_:)))
            orbit.maximumNumberOfTouches = 1
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.minimumNumberOfTouches = 2
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.require(toFail: doubleTap)
            pan.delegate = self
            pinch.delegate = self
            for g in [orbit, pan, pinch, doubleTap, tap] as [UIGestureRecognizer] {
                view.addGestureRecognizer(g)
            }
        }

        @objc private func handleOrbit(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            scene.camera.orbit(dx: Float(t.x), dy: Float(t.y))
            g.setTranslation(.zero, in: g.view)
        }

        @objc private func handlePan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            scene.camera.pan(dx: Float(t.x), dy: Float(t.y))
            g.setTranslation(.zero, in: g.view)
        }

        @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
            scene.camera.zoom(by: Float(g.scale))
            g.scale = 1
        }

        @objc private func handleTap(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            guard let ray = view.ray(through: g.location(in: view)) else { return }
            onSelect(PerfLog.measure("pick") { scene.pick(origin: ray.origin, direction: ray.direction) })
        }

        /// Double tap on a structure: fly to it and orbit around it. On empty space: whole body.
        @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
            guard let view, let ray = view.ray(through: g.location(in: view)),
                  let id = scene.pick(origin: ray.origin, direction: ray.direction) else {
                scene.focus(.body)
                return
            }
            onSelect(id)
            scene.focus(onStructure: id)
        }

        nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
