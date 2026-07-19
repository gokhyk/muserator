import SwiftUI

/// Personalization settings (M4): recalibrate or reset to defaults.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var profile: UserProfile?
    @State private var showingCalibration = false
    @State private var confirmingReset = false

    private let store = UserProfileStore()

    var body: some View {
        NavigationStack {
            Form {
                Section("Personalization") {
                    if let date = profile?.calibrationDate {
                        LabeledContent("Calibrated", value: date.formatted(date: .abbreviated, time: .shortened))
                    } else {
                        Text("Not calibrated — sessions use the default mapping.")
                            .foregroundStyle(.secondary)
                    }
                    Button(profile == nil ? "Calibrate" : "Recalibrate") {
                        showingCalibration = true
                    }
                    if profile != nil {
                        Button("Reset to Defaults", role: .destructive) {
                            confirmingReset = true
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: $showingCalibration, onDismiss: reload) {
            CalibrationView()
        }
        .confirmationDialog("Remove your movement profile?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset to Defaults", role: .destructive) {
                try? store.delete()
                reload()
            }
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        profile = store.load()
    }
}
