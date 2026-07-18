import SwiftUI

/// Player sheet for a saved composition: transport (play/pause), progress
/// bar with scrubbing, and .mid export via ShareLink.
struct PlayerView: View {
    let composition: Composition
    let midiFileURL: URL

    @StateObject private var player = CompositionPlayer()
    @State private var loadFailed = false

    var body: some View {
        VStack(spacing: 24) {
            header

            if loadFailed {
                ContentUnavailableView(
                    "Playback Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text("This composition's MIDI file could not be loaded.")
                )
            } else {
                progressBar
                transportButton
            }

            Spacer()

            ShareLink(item: midiFileURL) {
                Label("Share MIDI File", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .presentationDetents([.medium])
        .onAppear(perform: loadComposition)
        .onDisappear { player.pause() }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(composition.title)
                .font(.title3.bold())
            Text("\(composition.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(Int(composition.tempoBPM)) BPM")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top)
    }

    private var progressBar: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { player.currentPosition },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(player.duration, 0.01)
            )
            HStack {
                Text(formatted(player.currentPosition))
                Spacer()
                Text(formatted(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var transportButton: some View {
        Button {
            player.isPlaying ? player.pause() : player.play()
        } label: {
            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: 56))
        }
    }

    private func loadComposition() {
        do {
            try player.load(midiFileURL: midiFileURL)
        } catch {
            loadFailed = true
        }
    }

    private func formatted(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
