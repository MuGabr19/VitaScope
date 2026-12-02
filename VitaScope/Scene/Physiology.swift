import Foundation

struct PhysiologyParams {
    var heartRate: Float = 72          // bpm
    var respRate: Float = 14           // breaths / min
    var contractility: Float = 1       // 1 = normal squeeze
    var heartScale: Float = 1          // > 1 = dilated
    var irregular = false              // atrial fibrillation
    var breathingDepth: Float = 1
    var lungScale: Float = 1           // > 1 = hyperinflated
    var circulation: Float = 1         // pulse-wave speed factor
}

/// Drives the cardiac and respiratory cycles.
final class PhysiologyClock {
    var params = PhysiologyParams()

    private(set) var cardiacPhase: Float = 0
    private(set) var respPhase: Float = 0
    /// Ventricular contraction 0…1.
    private(set) var contraction: Float = 0
    /// Atrial contraction 0…1 (late diastole).
    private(set) var atrialContraction: Float = 0
    /// Inspiration 0 (end-expiration) … 1 (end-inspiration).
    private(set) var breath: Float = 0

    private var beatInterval: Float = 60 / 72

    func advance(_ dt: Float) {
        guard dt > 0 else { return }
        let nominal = 60 / max(params.heartRate, 20)
        if !params.irregular { beatInterval = nominal }

        cardiacPhase += dt / beatInterval
        if cardiacPhase >= 1 {
            cardiacPhase -= floor(cardiacPhase)
            if params.irregular {
                beatInterval = nominal * Float.random(in: 0.5...1.5)
            }
        }

        // Systole lasts ~0.3 s regardless of rate, so it takes a bigger share of fast beats.
        let systoleFraction = min(0.6, 0.3 / beatInterval)
        let p = cardiacPhase
        contraction = p < systoleFraction ? sin(.pi * p / systoleFraction) : 0
        atrialContraction = (!params.irregular && p > 0.85) ? sin(.pi * (p - 0.85) / 0.15) : 0

        respPhase += dt * params.respRate / 60
        respPhase -= floor(respPhase)
        breath = 0.5 - 0.5 * cos(2 * .pi * respPhase)
    }
}
