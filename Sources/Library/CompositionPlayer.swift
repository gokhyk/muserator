import AVFoundation

/// Playback for saved compositions via AVAudioSequencer driving the exact
/// same node chain as the live SamplerAudioEngine (sampler → reverb → mixer,
/// same instrument-loading rules), so playback matches what the user heard.
///
/// Deviation from docs/m2-compositions.md: AVMIDIPlayer requires a bundled
/// SoundFont on iOS and this project ships none — it would be silent on
/// device while the live sampler plays its built-in default patch. The
/// sequencer route uses whatever the live engine uses, bundled font or not.
///
/// The progress timer only drives the UI progress bar; note timing is
/// entirely inside AVAudioSequencer/CoreAudio, so the "no UI timers for
/// notes" constraint is untouched.
final class CompositionPlayer: ObservableObject, CompositionPlaying {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentPosition: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0

    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var sequencer: AVAudioSequencer?
    private var progressTimer: Timer?

    init() {
        let reverb = AVAudioUnitReverb()
        engine.attach(sampler)
        engine.attach(reverb)
        engine.connect(sampler, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 15
        loadInstrument()
    }

    deinit {
        progressTimer?.invalidate()
        sequencer?.stop()
        engine.stop()
    }

    func load(midiFileURL: URL) throws {
        pause()
        let sequencer = AVAudioSequencer(audioEngine: engine)
        try sequencer.load(from: midiFileURL, options: [])
        self.sequencer = sequencer
        duration = sequencer.tracks.map(\.lengthInSeconds).max() ?? 0
        currentPosition = 0
        isPlaying = false
    }

    func play() {
        guard let sequencer, !isPlaying else { return }
        do {
            try configureAudioSession()
            if !engine.isRunning {
                try engine.start()
            }
            if sequencer.currentPositionInSeconds >= duration {
                sequencer.currentPositionInSeconds = 0
            }
            sequencer.prepareToPlay()
            try sequencer.start()
        } catch {
            #if DEBUG
            print("CompositionPlayer: failed to start playback: \(error)")
            #endif
            return
        }
        isPlaying = true
        startProgressTimer()
    }

    func pause() {
        guard let sequencer else { return }
        sequencer.stop() // position is preserved
        isPlaying = false
        stopProgressTimer()
        currentPosition = min(sequencer.currentPositionInSeconds, duration)
    }

    func seek(to position: TimeInterval) {
        guard let sequencer else { return }
        let clamped = max(0, min(position, duration))
        sequencer.currentPositionInSeconds = clamped
        currentPosition = clamped
    }

    // MARK: - Private

    private func playbackFinished() {
        sequencer?.stop()
        isPlaying = false
        stopProgressTimer()
        currentPosition = duration
    }

    private func startProgressTimer() {
        stopProgressTimer()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self, let sequencer = self.sequencer else { return }
            let position = sequencer.currentPositionInSeconds
            if position >= self.duration {
                self.playbackFinished()
            } else {
                self.currentPosition = position
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func configureAudioSession() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        #endif
    }

    /// Same rules as SamplerAudioEngine.loadInstrument(): a bundled GM
    /// SoundFont if present, otherwise the sampler's built-in default patch.
    private func loadInstrument() {
        guard let bundledURL = Bundle.main.url(forResource: "GMPiano", withExtension: "sf2") else { return }
        do {
            try sampler.loadSoundBankInstrument(
                at: bundledURL,
                program: 0,
                bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB),
                bankLSB: UInt8(kAUSampler_DefaultBankLSB)
            )
        } catch {
            #if DEBUG
            print("CompositionPlayer: failed to load bundled GMPiano.sf2: \(error)")
            #endif
        }
    }
}
