import AVFoundation

enum SamplerAudioEngineError: Error {
    case instrumentLoadFailed
}

/// AVAudioEngine + AVAudioUnitSampler. Note on/off calls are dispatched from
/// a dedicated high-priority queue that blocks on mach_wait_until until the
/// target host time, then fires — this keeps precise timing off the actual
/// CoreAudio render thread, which AVAudioEngine still owns and this class
/// never touches directly.
final class SamplerAudioEngine: SoundEngine {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private let schedulingQueue = DispatchQueue(label: "com.gesturecomposer.audio.scheduling", qos: .userInteractive)

    private static let builtInDLSPath = "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls"

    func start() throws {
        try configureAudioSession()

        let reverb = AVAudioUnitReverb()
        engine.attach(sampler)
        engine.attach(reverb)
        engine.connect(sampler, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 15

        try loadInstrument()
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

    private func loadInstrument() throws {
        let bankMSB = UInt8(kAUSampler_DefaultMelodicBankMSB)
        let bankLSB = UInt8(kAUSampler_DefaultBankLSB)

        if let bundledURL = Bundle.main.url(forResource: "GMPiano", withExtension: "sf2") {
            try sampler.loadSoundBankInstrument(at: bundledURL, program: 0, bankMSB: bankMSB, bankLSB: bankLSB)
            return
        }

        let dlsURL = URL(fileURLWithPath: Self.builtInDLSPath)
        guard FileManager.default.fileExists(atPath: dlsURL.path) else {
            throw SamplerAudioEngineError.instrumentLoadFailed
        }
        try sampler.loadSoundBankInstrument(at: dlsURL, program: 0, bankMSB: bankMSB, bankLSB: bankLSB)
    }
}
