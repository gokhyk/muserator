import AVFoundation

/// AVAudioEngine + AVAudioUnitSampler. Note on/off calls are dispatched from
/// a dedicated high-priority queue that blocks on mach_wait_until until the
/// target host time, then fires — this keeps precise timing off the actual
/// CoreAudio render thread, which AVAudioEngine still owns and this class
/// never touches directly.
final class SamplerAudioEngine: SoundEngine {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private let schedulingQueue = DispatchQueue(label: "com.gesturecomposer.audio.scheduling", qos: .userInteractive)

    func start() throws {
        try configureAudioSession()

        let reverb = AVAudioUnitReverb()
        engine.attach(sampler)
        engine.attach(reverb)
        engine.connect(sampler, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 15

        loadInstrument()
        try engine.start()
    }

    func stop() {
        engine.stop()
    }

    func scheduleNoteOn(pitch: UInt8, velocity: UInt8, atHostTime hostTime: UInt64) {
        fire(atHostTime: hostTime) { [sampler] in
            sampler.startNote(pitch, withVelocity: velocity, onChannel: 0)
        }
    }

    func scheduleNoteOff(pitch: UInt8, atHostTime hostTime: UInt64) {
        fire(atHostTime: hostTime) { [sampler] in
            sampler.stopNote(pitch, onChannel: 0)
        }
    }

    private func fire(atHostTime hostTime: UInt64, action: @escaping () -> Void) {
        schedulingQueue.async {
            mach_wait_until(hostTime)
            action()
        }
    }

    private func configureAudioSession() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        #endif
    }

    /// Loads a bundled GM SoundFont if one is present. Without one,
    /// AVAudioUnitSampler still plays its built-in default patch — there is
    /// no system-provided soundbank path on iOS (that trick only exists on
    /// macOS), so this must never be treated as a hard failure.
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
            print("SamplerAudioEngine: failed to load bundled GMPiano.sf2: \(error)")
            #endif
        }
    }
}
