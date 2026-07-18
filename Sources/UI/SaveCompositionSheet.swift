import SwiftUI

/// Presented after Stop: keep the just-recorded session (with an editable
/// title, auto-named "Session <date>") or discard it.
struct SaveCompositionSheet: View {
    let recording: RecordedSession
    let library: LibraryStore
    let onDone: () -> Void

    @State private var title = "Session \(Date().formatted(date: .abbreviated, time: .shortened))"
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Title", text: $title)
                }
                Section {
                    LabeledContent("Duration", value: Duration.seconds(recording.durationSeconds)
                        .formatted(.time(pattern: .minuteSecond)))
                    LabeledContent("Notes", value: "\(recording.noteCount)")
                    LabeledContent("Tempo", value: "\(Int(recording.tempoBPM)) BPM")
                }
                if saveFailed {
                    Section {
                        Text("Saving failed. Try again or discard.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Save Composition")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive, action: onDone)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Keep", action: keep)
                        .bold()
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func keep() {
        do {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            try library.add(recording, title: trimmed.isEmpty ? "Untitled Session" : trimmed)
            onDone()
        } catch {
            saveFailed = true
        }
    }
}
