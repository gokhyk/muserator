import Foundation

/// Orchestrates the guided calibration flow: for each prompt, records ~8 s of
/// MotionFeatureVectors from the shared M1 extractor, then fits and persists
/// a UserProfile. The timer here paces UI screens, not audio — the "no UI
/// timers" constraint concerns note scheduling only.
final class CalibrationSession: ObservableObject {
    enum Phase: Equatable {
        case intro
        case recording(promptIndex: Int, progress: Double)
        case fitting
        case done
        case failed
    }

    static let secondsPerPrompt: TimeInterval = 8

    @Published private(set) var phase: Phase = .intro

    let prompts = CalibrationPrompt.allCases

    private let motionExtractor: MotionFeatureExtracting
    private let fitter: ProfileFitting
    private let store: UserProfileStoring

    private var recordings: [CalibrationPrompt: [MotionFeatureVector]] = [:]
    private var currentPromptIndex = 0
    private var promptStart = Date()
    private var progressTimer: Timer?
    private let recordingLock = NSLock()

    init(motionExtractor: MotionFeatureExtracting = MotionFeatureExtractor(),
         fitter: ProfileFitting = ProfileFitter(),
         store: UserProfileStoring = UserProfileStore()) {
        self.motionExtractor = motionExtractor
        self.fitter = fitter
        self.store = store
    }

    func begin() {
        guard phase == .intro || phase == .failed else { return }
        recordings = [:]
        currentPromptIndex = 0

        motionExtractor.onFeatureVector = { [weak self] features in
            self?.record(features)
        }
        motionExtractor.start()
        startPrompt(0)
    }

    func cancel() {
        stopTimer()
        motionExtractor.stop()
        motionExtractor.onFeatureVector = nil
    }

    // MARK: - Flow

    private func startPrompt(_ index: Int) {
        currentPromptIndex = index
        promptStart = Date()
        phase = .recording(promptIndex: index, progress: 0)

        stopTimer()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    private func tick() {
        let elapsed = Date().timeIntervalSince(promptStart)
        let progress = min(elapsed / Self.secondsPerPrompt, 1)
        if progress < 1 {
            phase = .recording(promptIndex: currentPromptIndex, progress: progress)
        } else if currentPromptIndex + 1 < prompts.count {
            startPrompt(currentPromptIndex + 1)
        } else {
            finish()
        }
    }

    private func finish() {
        stopTimer()
        motionExtractor.stop()
        motionExtractor.onFeatureVector = nil
        phase = .fitting

        recordingLock.lock()
        let recorded = recordings
        recordingLock.unlock()

        // Fitting is cheap (~1.4k samples, 5×5 solve) but keep it off main.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let profile = self.fitter.fit(recorded)
            DispatchQueue.main.async {
                if let profile {
                    do {
                        try self.store.save(profile)
                        self.phase = .done
                    } catch {
                        self.phase = .failed
                    }
                } else {
                    self.phase = .failed
                }
            }
        }
    }

    /// Called on the extractor's control queue.
    private func record(_ features: MotionFeatureVector) {
        recordingLock.lock()
        let prompt = prompts[min(currentPromptIndex, prompts.count - 1)]
        recordings[prompt, default: []].append(features)
        recordingLock.unlock()
    }

    private func stopTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }
}
