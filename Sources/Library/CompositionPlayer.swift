import AVFoundation

/// AVMIDIPlayer-based playback for saved compositions, using the same bundled
/// SoundFont as the live SamplerAudioEngine so playback matches what the user
/// heard. (Without a bundled bank, AVMIDIPlayer falls back to its default
/// patch — same behavior as the live engine.)
///
/// The progress timer only drives the UI progress bar; playback timing itself
/// is entirely inside AVMIDIPlayer, so the "no UI timers for notes" constraint
/// is untouched.
final class CompositionPlayer: ObservableObject, CompositionPlaying {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentPosition: TimeInterval = 0

    var duration: TimeInterval { player?.duration ?? 0 }

    private var player: AVMIDIPlayer?
    private var progressTimer: Timer?

    func load(midiFileURL: URL) throws {
        stopProgressTimer()
        let soundBankURL = Bundle.main.url(forResource: "GMPiano", withExtension: "sf2")
        let player = try AVMIDIPlayer(contentsOf: midiFileURL, soundBankURL: soundBankURL)
        player.prepareToPlay()
        self.player = player
        currentPosition = 0
        isPlaying = false
    }

    func play() {
        guard let player, !isPlaying else { return }
        if player.currentPosition >= player.duration {
            player.currentPosition = 0
        }
        player.play { [weak self] in
            DispatchQueue.main.async { self?.playbackFinished() }
        }
        isPlaying = true
        startProgressTimer()
    }

    func pause() {
        guard let player, isPlaying else { return }
        player.stop() // AVMIDIPlayer.stop() pauses; currentPosition is preserved
        isPlaying = false
        stopProgressTimer()
        currentPosition = player.currentPosition
    }

    func seek(to position: TimeInterval) {
        guard let player else { return }
        player.currentPosition = max(0, min(position, player.duration))
        currentPosition = player.currentPosition
    }

    deinit {
        progressTimer?.invalidate()
    }

    private func playbackFinished() {
        isPlaying = false
        stopProgressTimer()
        currentPosition = duration
    }

    private func startProgressTimer() {
        stopProgressTimer()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self, let player = self.player else { return }
            self.currentPosition = player.currentPosition
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }
}
