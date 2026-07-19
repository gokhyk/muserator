import SwiftUI

struct SessionView: View {
    let library: LibraryStore

    @StateObject private var engine = SessionEngine()
    @Environment(\.dismiss) private var dismiss

    @State private var selectedKey: MusicalKey = .cMajor
    @State private var tempoBPM: Double = 100
    #if DEBUG
    @AppStorage(GeneratorFlag.defaultsKey) private var generatorFlagRaw = GeneratorFlag.coreML.rawValue
    #endif

    private let hapticGenerator = UIImpactFeedbackGenerator(style: .medium)

    var body: some View {
        VStack(spacing: 24) {
            topBar

            preRollControls
                .disabled(engine.isRunning)

            energyBar

            lastNotesStrip

            Spacer()

            startStopButton

            #if DEBUG
            latencyOverlay
            #endif
        }
        .padding()
        .sheet(isPresented: saveSheetPresented) {
            if let recording = engine.lastRecording {
                SaveCompositionSheet(recording: recording, library: library) {
                    engine.clearLastRecording()
                }
            }
        }
    }

    /// Presented whenever stop() produced a recording with at least one note.
    private var saveSheetPresented: Binding<Bool> {
        Binding(
            get: { (engine.lastRecording?.noteCount ?? 0) > 0 },
            set: { if !$0 { engine.clearLastRecording() } }
        )
    }

    private var topBar: some View {
        ZStack {
            Text("GestureComposer")
                .font(.title2.bold())
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .disabled(engine.isRunning)
            }
        }
    }

    private var preRollControls: some View {
        VStack(spacing: 16) {
            Picker("Key", selection: $selectedKey) {
                Text("C Major").tag(MusicalKey.cMajor)
                Text("A Minor").tag(MusicalKey.aMinor)
                Text("C Pentatonic").tag(MusicalKey.cPentatonic)
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading) {
                Text("Tempo: \(Int(tempoBPM)) BPM")
                    .font(.caption)
                Slider(value: $tempoBPM, in: 60...160, step: 1)
            }

            #if DEBUG
            // A/B toggle for the M3 exit criteria: model vs rules.
            Picker("Generator", selection: $generatorFlagRaw) {
                ForEach(GeneratorFlag.allCases) { flag in
                    Text(flag.label).tag(flag.rawValue)
                }
            }
            .pickerStyle(.segmented)
            #endif
        }
    }

    private var energyBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Energy")
                .font(.caption)
                .foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(.quaternary)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(.tint)
                        .frame(width: proxy.size.width * CGFloat(engine.energyLevel))
                }
            }
            .frame(height: 12)
        }
    }

    private var lastNotesStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Last notes")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Array(engine.lastNotes.suffix(8).enumerated()), id: \.offset) { _, note in
                    Text("\(note.pitch)")
                        .font(.caption.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: Capsule())
                }
            }
            .frame(minHeight: 24)
        }
    }

    private var startStopButton: some View {
        Button(action: toggleSession) {
            Text(engine.isRunning ? "Stop" : "Start")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
        }
        .buttonStyle(.borderedProminent)
        .tint(engine.isRunning ? .red : .accentColor)
    }

    #if DEBUG
    private var latencyOverlay: some View {
        Text(String(format: "motion→schedule latency: %.1f ms", engine.latencyMs))
            .font(.caption2.monospaced())
            .foregroundStyle(.secondary)
    }
    #endif

    private func toggleSession() {
        hapticGenerator.impactOccurred()
        if engine.isRunning {
            engine.stop()
        } else {
            engine.key = selectedKey
            engine.tempoBPM = tempoBPM
            engine.start()
        }
    }
}

#Preview {
    SessionView(library: LibraryStore(directory: FileManager.default.temporaryDirectory))
}
