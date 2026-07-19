import Foundation

/// A/B feature flag selecting the note generator (M3 exit criteria requires
/// comparing model output against rules). Persisted in UserDefaults, exposed
/// as a debug settings toggle in SessionView.
enum GeneratorFlag: String, CaseIterable, Identifiable {
    case coreML
    case ruleBased

    var id: String { rawValue }

    var label: String {
        switch self {
        case .coreML: return "Model"
        case .ruleBased: return "Rules"
        }
    }

    static let defaultsKey = "com.gesturecomposer.generatorFlag"

    static var current: GeneratorFlag {
        get {
            UserDefaults.standard.string(forKey: defaultsKey)
                .flatMap(GeneratorFlag.init(rawValue:)) ?? .coreML
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    /// CoreML silently degrades to rules if the bundled model can't load —
    /// a session must always be able to start. Tempo anchors the model's
    /// seconds-based time bins to musical beats.
    func makeGenerator(tempoBPM: Double = 120) -> NoteGenerator {
        switch self {
        case .ruleBased:
            return RuleBasedGenerator()
        case .coreML:
            return CoreMLGenerator(tempoBPM: tempoBPM) ?? RuleBasedGenerator()
        }
    }
}
