import CoreMotion
import Foundation

/// Drives CMMotionManager at 100 Hz on a dedicated queue, low-pass filters
/// the raw signals, keeps a 1s ring buffer, and emits MotionFeatureVector at
/// 30 Hz on a separate control queue. Never touches the audio thread.
final class MotionFeatureExtractor: MotionFeatureExtracting {
    var onFeatureVector: ((MotionFeatureVector) -> Void)?

    private let motionManager = CMMotionManager()
    private let motionQueue = OperationQueue()
    private let controlQueue = DispatchQueue(label: "com.gesturecomposer.motion.control")

    private let sampleRate: Double = 100
    private let controlRate: Double = 30
    private let bufferCapacity: Int

    private var buffer: [MotionSample] = []
    private let bufferLock = NSLock()

    private var lowPassX = OnePoleLowPassFilter()
    private var lowPassY = OnePoleLowPassFilter()
    private var lowPassZ = OnePoleLowPassFilter()

    private var controlTimer: DispatchSourceTimer?

    init() {
        motionQueue.name = "com.gesturecomposer.motion.sensor"
        motionQueue.maxConcurrentOperationCount = 1
        bufferCapacity = Int(sampleRate * 1.0)
    }

    func start() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / sampleRate

        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: motionQueue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.ingest(motion)
        }

        let timer = DispatchSource.makeTimerSource(queue: controlQueue)
        timer.schedule(deadline: .now(), repeating: 1.0 / controlRate)
        timer.setEventHandler { [weak self] in
            self?.emitFeatures()
        }
        timer.resume()
        controlTimer = timer
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
        controlTimer?.cancel()
        controlTimer = nil
        bufferLock.lock()
        buffer.removeAll()
        bufferLock.unlock()
    }

    private func ingest(_ motion: CMDeviceMotion) {
        let filteredX = lowPassX.filter(motion.userAcceleration.x)
        let filteredY = lowPassY.filter(motion.userAcceleration.y)
        let filteredZ = lowPassZ.filter(motion.userAcceleration.z)

        let sample = MotionSample(
            accelerationX: filteredX,
            accelerationY: filteredY,
            accelerationZ: filteredZ,
            pitch: motion.attitude.pitch,
            yawRate: motion.rotationRate.z,
            timestamp: motion.timestamp
        )

        bufferLock.lock()
        buffer.append(sample)
        if buffer.count > bufferCapacity {
            buffer.removeFirst(buffer.count - bufferCapacity)
        }
        bufferLock.unlock()
    }

    private func emitFeatures() {
        bufferLock.lock()
        let snapshot = buffer
        bufferLock.unlock()

        guard let features = MotionFeatureComputer.computeFeatures(window: snapshot) else { return }
        onFeatureVector?(features)
    }
}
