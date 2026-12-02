import Foundation
import RealityKit

/// Orbit camera: yaw/pitch around a target point with smooth focus transitions.
final class CameraRig {
    let entity = PerspectiveCamera()

    private(set) var yaw: Float = 0
    private(set) var pitch: Float = 0.06
    private(set) var distance: Float = 2.4
    private(set) var target = Vec3(0, 1.0, 0)

    private var goalTarget: Vec3?
    private var goalDistance: Float?
    private var goalYaw: Float?
    private var goalPitch: Float = 0.06

    /// Part of the screen covered by UI: the camera shifts and backs off so the
    /// target sits in the middle of the visible area rather than behind the panel.
    private var bias: Float = 0
    private var fit: Float = 1
    private var goalBias: Float = 0
    private var goalFit: Float = 1

    /// `top`/`bottom`: points of the view covered by UI at the top and bottom; `height`: view height.
    func setObstruction(top: Float, bottom: Float, height: Float) {
        guard height > 1 else { return }
        let visible = max(height - top - bottom, height * 0.25)
        goalBias = clampf((bottom - top) / height, -0.5, 0.6)
        goalFit = clampf(sqrt(height / visible), 1, 1.45)
    }

    init() {
        entity.camera.fieldOfViewInDegrees = 38
        entity.camera.near = 0.01
        entity.camera.far = 50
        apply()
    }

    func orbit(dx: Float, dy: Float) {
        goalYaw = nil
        yaw -= dx * 0.008
        pitch = clampf(pitch + dy * 0.006, -1.35, 1.35)
    }

    func pan(dx: Float, dy: Float) {
        goalTarget = nil
        let right = Vec3(cos(yaw), 0, -sin(yaw))
        let k = distance * 0.0012
        target += (right * -dx + Vec3(0, 1, 0) * dy) * k
    }

    func zoom(by factor: Float) {
        goalDistance = nil
        distance = clampf(distance / max(factor, 0.01), 0.18, 6)
    }

    func focus(target t: Vec3, distance d: Float, frontal: Bool = false) {
        goalTarget = t
        goalDistance = d
        if frontal {
            goalYaw = 0
            goalPitch = 0.06
        }
    }

    /// Flies to a target from a given direction (yaw 0 = front, π/2 = patient's left side).
    func focus(target t: Vec3, distance d: Float, yaw: Float, pitch: Float) {
        goalTarget = t
        goalDistance = d
        goalYaw = yaw
        goalPitch = pitch
    }

    func jump(target t: Vec3, distance d: Float) {
        target = t
        distance = d
        yaw = 0
        pitch = 0.06
        goalTarget = nil
        goalDistance = nil
        goalYaw = nil
        apply()
    }

    func update(_ dt: Float) {
        let k = 1 - exp(-dt * 4.5)
        bias += (goalBias - bias) * k
        fit += (goalFit - fit) * k
        if let g = goalTarget {
            target += (g - target) * k
            if simd_distance(g, target) < 0.0005 { goalTarget = nil }
        }
        if let g = goalDistance {
            distance += (g - distance) * k
            if abs(g - distance) < 0.0005 { goalDistance = nil }
        }
        if let g = goalYaw {
            // shortest way back to the front view
            var delta = (g - yaw).truncatingRemainder(dividingBy: 2 * .pi)
            if delta > .pi { delta -= 2 * .pi }
            if delta < -.pi { delta += 2 * .pi }
            yaw += delta * k
            pitch += (goalPitch - pitch) * k
            if abs(delta) < 0.001 { goalYaw = nil }
        }
        apply()
    }

    private func apply() {
        let d = distance * fit
        let dir = Vec3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
        // Screen-up vector of the camera; moving the camera down lifts the target on screen.
        let right = simd_normalize(simd_cross(Vec3(0, 1, 0), dir))
        let up = simd_cross(dir, right)
        let halfHeight = d * tan(entity.camera.fieldOfViewInDegrees * .pi / 360)
        let shift = up * (-bias * halfHeight)
        entity.look(at: target + shift, from: target + dir * d + shift, relativeTo: nil)
    }
}
