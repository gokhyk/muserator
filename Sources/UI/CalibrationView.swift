import SwiftUI

/// Guided ~60 s calibration onboarding: one prompt per screen with progress
/// (docs/m4-personalization.md).
struct CalibrationView: View {
    @StateObject private var session = CalibrationSession()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 32) {
            switch session.phase {
            case .intro:
                intro
            case .recording(let promptIndex, let progress):
                recording(promptIndex: promptIndex, progress: progress)
            case .fitting:
                ProgressView("Building your profile…")
            case .done:
                done
            case .failed:
                failed
            }
        }
        .padding()
        .onDisappear { session.cancel() }
    }

    private var intro: some View {
        VStack(spacing: 24) {
            Image(systemName: "figure.wave")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("Calibrate Your Movement")
                .font(.title2.bold())
            Text("Six quick moves, about a minute in total. Hold your phone naturally and follow each prompt — this tunes the instrument to how *you* move.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                session.begin()
            } label: {
                Text("Start")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.borderedProminent)
            Button("Not Now") { dismiss() }
        }
    }

    private func recording(promptIndex: Int, progress: Double) -> some View {
        let prompt = session.prompts[promptIndex]
        return VStack(spacing: 24) {
            Text("\(promptIndex + 1) of \(session.prompts.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: (Double(promptIndex) + progress) / Double(session.prompts.count))
            Spacer()
            Text(prompt.title)
                .font(.largeTitle.bold())
            Text(prompt.instruction)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(.green)
            Spacer()
        }
    }

    private var done: some View {
        VStack(spacing: 24) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("Profile Saved")
                .font(.title2.bold())
            Text("Sessions now adapt to your movement style, and keep learning as you play.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var failed: some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundStyle(.orange)
            Text("Calibration Didn't Take")
                .font(.title2.bold())
            Text("We couldn't capture enough movement. Find a bit more room and try again.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Try Again") { session.begin() }
                .buttonStyle(.borderedProminent)
            Button("Cancel") { dismiss() }
        }
    }
}

#Preview {
    CalibrationView()
}
