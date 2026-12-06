import CoreMotion
import Foundation

/// Ángulo de inclinación lateral del teléfono para la guía de horizonte.
@MainActor
final class LevelMonitor: ObservableObject {
    /// Grados; 0 = teléfono derecho. Nil si está casi plano (el horizonte no tiene sentido).
    @Published var angle: Double?
    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 15
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let g = m?.gravity else { return }
            Task { @MainActor in
                self?.angle = abs(g.z) > 0.9 ? nil : Self.roll(gx: g.x, gy: g.y)
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }

    /// Roll en grados a partir de la gravedad (teléfono vertical: gx = 0, gy = -1).
    nonisolated static func roll(gx: Double, gy: Double) -> Double {
        atan2(gx, -gy) * 180 / .pi
    }
}
