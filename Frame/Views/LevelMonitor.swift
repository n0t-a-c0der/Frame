import CoreMotion
import Foundation

/// How far the phone leans from the nearest level position, in degrees.
final class LevelMonitor: ObservableObject {
    @Published private(set) var lean: Double?
    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 15
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let g = data?.gravity else { return }
            // Lying flat, there is no horizon to compare with.
            guard abs(g.z) < 0.85 else { self?.lean = nil; return }
            let angle = atan2(g.x, -g.y) * 180 / .pi
            self?.lean = angle - (angle / 90).rounded() * 90
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        lean = nil
    }
}
