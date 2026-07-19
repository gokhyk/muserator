import Foundation

/// Coordinates the full pipeline for the session screen:
/// motion → mapping → generation → MIDI bus → audio, plus the small
/// slice of published state the SwiftUI view observes.
///
/// Threading: motion queue (100 Hz, inside MotionFeatureExtractor) → control
/// queue (30 Hz, feature callback) → generationQueue (this class) → audio
/// scheduling queue (inside SoundEngine). Only immutable snapshots cross
/// queue boundaries; @Published mutations are always dispatched to main.
final class SessionEngine: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var energyLevel: Float = 0
    @Published private(set) var lastNotes: [NoteEvent] = []
    @Published private(set) var latencyMs: Double = 0

    var key: MusicalKey = .cMajor
    var tempoBPM: Double = 100
    var instrumentID = "gm.acoustic-grand"

    /// Set by stop(); the save sheet reads it and calls clearLastRecording()
    /// after keeping or discarding.
    @Published private(set) var lastRecording: RecordedSession?

    private let motionExtractor: MotionFeatureExtracting
    /// Chosen per session: personalized when a UserProfile exists (M4).
    private var mapper: GestureMapping = GestureMapper()
    /// Chosen per session from GeneratorFlag (rules vs Core ML model).
    private var generator: NoteGenerator = RuleBasedGenerator()
    private let musicalityGuard: MusicalityGuarding = MusicalityGuard()
    private let soundEngine: SoundEngine
    private let recorder: CompositionRecording
    private let profileStore: UserProfileStoring

    private var generationTimer: DispatchSourceTimer?
    private let generationQueue = DispatchQueue(label: "com.gesturecomposer.generation")

    private let conditioningLock = NSLock()
    private var latestConditioning = ConditioningVector(
        noteDensity: 2, velocity: 80, registerCenter: 60, articulation: 0.6, tension: 0
    )
    private var latestMotionTimestamp: TimeInterval = 0

    private static let lookaheadBeats = 1.0
    private static let generationTickInterval = 0.05
    private static let maxLastNotes = 8

    // M4 continuous adaptation: session feature samples for the EMA range
    // update (30 Hz → ~33 min at this cap; guarded by conditioningLock).
    private var adaptationSamples: [[Float]] = []
    private static let maxAdaptationSamples = 60_000
    private static let minAdaptationSamples = 100
    private static let adaptationAlpha: Float = 0.02

    init(motionExtractor: MotionFeatureExtracting = MotionFeatureExtractor(),
         soundEngine: SoundEngine = SamplerAudioEngine(),
         recorder: CompositionRecording = CompositionRecorder(),
         profileStore: UserProfileStoring = UserProfileStore()) {
        self.motionExtractor = motionExtractor
        self.soundEngine = soundEngine
        self.recorder = recorder
        self.profileStore = profileStore
    }

    func start() {
        guard !isRunning else { return }

        do {
            try soundEngine.start()
        } catch {
            #if DEBUG
            print("SessionEngine: soundEngine.start() failed: \(error)")
            #endif
            return
        }

        lastRecording = nil
        mapper = profileStore.load().map { PersonalizedGestureMapper(profile: $0) } ?? GestureMapper()
        conditioningLock.lock()
        adaptationSamples.removeAll()
        conditioningLock.unlock()
        recorder.begin(key: key, tempoBPM: tempoBPM, instrumentID: instrumentID)
        musicalityGuard.reset(key: key, seed: nil)
        let bus = MIDIEventBus(musicalityGuard: musicalityGuard, soundEngine: soundEngine, recorder: recorder)
        let clock = BeatClock(tempoBPM: tempoBPM, startHostTime: mach_absolute_time())
        generator = GeneratorFlag.current.makeGenerator(tempoBPM: tempoBPM)
        generator.reset(key: key, seed: nil)

        motionExtractor.onFeatureVector = { [weak self] features in
            self?.handleFeatures(features)
        }
        motionExtractor.start()

        let timer = DispatchSource.makeTimerSource(queue: generationQueue)
        timer.schedule(deadline: .now(), repeating: Self.generationTickInterval)
        timer.setEventHandler { [weak self] in
            self?.tickGeneration(bus: bus, clock: clock)
        }
        timer.resume()
        generationTimer = timer

        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        motionExtractor.stop()
        motionExtractor.onFeatureVector = nil
        generationTimer?.cancel()
        generationTimer = nil
        soundEngine.stop()
        lastRecording = recorder.finish()
        adaptProfile()
        isRunning = false
    }

    func clearLastRecording() {
        lastRecording = nil
    }

    /// M4 continuous adaptation: nudge the profile's feature ranges toward
    /// this session's observed 5th–95th percentiles (EMA, alpha 0.02) so the
    /// mapping tracks the user over time. No profile → nothing to adapt.
    private func adaptProfile() {
        guard var profile = profileStore.load() else { return }

        conditioningLock.lock()
        let samples = adaptationSamples
        adaptationSamples.removeAll()
        conditioningLock.unlock()
        guard samples.count >= Self.minAdaptationSamples else { return }

        for (index, feature) in MappedFeature.allCases.enumerated() {
            guard let oldRange = profile.featureRanges[feature.rawValue] else { continue }
            let values = samples.map { $0[index] }.sorted()
            let low = values[Int(Double(values.count - 1) * 0.05)]
            let high = values[Int(Double(values.count - 1) * 0.95)]

            let alpha = Self.adaptationAlpha
            let newLow = oldRange.lowerBound * (1 - alpha) + low * alpha
            let newHigh = oldRange.upperBound * (1 - alpha) + high * alpha
            profile.featureRanges[feature.rawValue] = newLow...max(newHigh, newLow)
        }

        do {
            try profileStore.save(profile)
        } catch {
            #if DEBUG
            print("SessionEngine: failed to save adapted profile: \(error)")
            #endif
        }
    }

    /// Called on the control queue (30 Hz), inside MotionFeatureExtractor.
    private func handleFeatures(_ features: MotionFeatureVector) {
        let conditioning = mapper.map(features)

        conditioningLock.lock()
        latestConditioning = conditioning
        latestMotionTimestamp = features.timestamp
        if adaptationSamples.count < Self.maxAdaptationSamples {
            adaptationSamples.append(MappedFeature.allCases.map { $0.value(from: features) })
        }
        conditioningLock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.energyLevel = features.energy
        }
    }

    /// Called on generationQueue.
    private func tickGeneration(bus: MIDIEventBus, clock: BeatClock) {
        conditioningLock.lock()
        let conditioning = latestConditioning
        let motionTimestamp = latestMotionTimestamp
        conditioningLock.unlock()

        let targetBeat = clock.currentBeat() + Self.lookaheadBeats
        let events = generator.nextEvents(until: targetBeat, conditioning: conditioning)
        guard !events.isEmpty else { return }

        bus.schedule(events, conditioning: conditioning, beatClock: clock)

        guard let last = events.last else { return }
        let scheduleSeconds = clock.secondsSinceBoot(forHostTime: clock.hostTime(forBeat: last.startBeat))
        let latency = (scheduleSeconds - motionTimestamp) * 1000

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.latencyMs = latency
            self.lastNotes.append(contentsOf: events)
            if self.lastNotes.count > Self.maxLastNotes {
                self.lastNotes.removeFirst(self.lastNotes.count - Self.maxLastNotes)
            }
        }
    }
}
