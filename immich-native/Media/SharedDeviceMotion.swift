import CoreMotion
import Foundation

/// One reading from the motion sensor, as plain values.
nonisolated struct DeviceMotionSample: Sendable {
    let rotation: CMRotationMatrix
    let gravity: CMAcceleration
}

/// The app's one Core Motion manager (Core Motion recommends a single instance). Several views can listen at
/// the same time: updates start when the first listener starts and stop when the last one stops.
/// No permission prompt is needed for device motion.
@MainActor final class SharedDeviceMotion {
    static let shared = SharedDeviceMotion()

    struct Token: Hashable { fileprivate let id: UUID }

    private let manager = CMMotionManager()
    private var listeners: [UUID: (DeviceMotionSample) -> Void] = [:]

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    /// Starts delivering readings (60 a second, on the main queue). Nil when the device has no motion sensor.
    func start(_ listener: @escaping (DeviceMotionSample) -> Void) -> Token? {
        guard manager.isDeviceMotionAvailable else { return nil }
        let id = UUID()
        listeners[id] = listener
        if listeners.count == 1 {
            manager.deviceMotionUpdateInterval = 1.0 / 60
            // Gravity-referenced, no compass.
            manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
                guard let motion else { return }
                let sample = DeviceMotionSample(rotation: motion.attitude.rotationMatrix, gravity: motion.gravity)
                MainActor.assumeIsolated { self?.deliver(sample) }
            }
        }
        return Token(id: id)
    }

    func stop(_ token: Token) {
        guard listeners.removeValue(forKey: token.id) != nil else { return }
        if listeners.isEmpty { manager.stopDeviceMotionUpdates() }
    }

    private func deliver(_ sample: DeviceMotionSample) {
        for listener in listeners.values { listener(sample) }
    }
}
