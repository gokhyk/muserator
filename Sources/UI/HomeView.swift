import SwiftUI

struct HomeView: View {
    @StateObject private var library = LibraryStore()

    @State private var showingSession = false
    @State private var showingSettings = false
    @State private var selectedComposition: Composition?

    var body: some View {
        NavigationStack {
            Group {
                if library.compositions.isEmpty {
                    emptyState
                } else {
                    compositionList
                }
            }
            .navigationTitle("Compositions")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                newSessionButton
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .fullScreenCover(isPresented: $showingSession) {
            SessionView(library: library)
        }
        .sheet(item: $selectedComposition) { composition in
            PlayerView(composition: composition, midiFileURL: library.midiFileURL(for: composition))
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "No Compositions",
            systemImage: "music.note.list",
            description: Text("Start a session and move your phone to compose.")
        )
    }

    private var compositionList: some View {
        List {
            ForEach(library.compositions.sorted { $0.createdAt > $1.createdAt }) { composition in
                Button {
                    selectedComposition = composition
                } label: {
                    CompositionRow(composition: composition)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        try? library.delete(composition.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var newSessionButton: some View {
        Button {
            showingSession = true
        } label: {
            Label("New Session", systemImage: "waveform")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
        }
        .buttonStyle(.borderedProminent)
        .padding()
        .background(.bar)
    }
}

struct CompositionRow: View {
    let composition: Composition

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(composition.title)
                .font(.headline)
            HStack {
                Text(composition.createdAt.formatted(date: .abbreviated, time: .shortened))
                Spacer()
                Text(Duration.seconds(composition.duration).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    HomeView()
}
