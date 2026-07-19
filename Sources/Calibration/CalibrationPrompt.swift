import Foundation

/// The six guided calibration moves (docs/m4-personalization.md), each with
/// the normalized conditioning target it implies. Targets are in the
/// canonical [0, 1] order: density, velocity, register, articulation, tension.
/// The ridge regression learns feature → target from ~8 s of motion per prompt.
enum CalibrationPrompt: String, CaseIterable, Identifiable {
    case calm
    case energetic
    case reachHigh
    case reachLow
    case choppy
    case flowing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calm: return "Move calmly"
        case .energetic: return "Move with energy"
        case .reachHigh: return "Reach high"
        case .reachLow: return "Reach low"
        case .choppy: return "Make it choppy"
        case .flowing: return "Make it flow"
        }
    }

    var instruction: String {
        switch self {
        case .calm: return "Small, slow, gentle movements — like stirring honey."
        case .energetic: return "Big, fast movements — really go for it."
        case .reachHigh: return "Tilt and raise the phone as high as feels natural."
        case .reachLow: return "Tilt and drop the phone as low as feels natural."
        case .choppy: return "Sharp, jerky stop-and-go movements with quick twists."
        case .flowing: return "Continuous, smooth arcs — no sudden changes."
        }
    }

    var conditioningTarget: [Float] {
        switch self {
        case .calm: return [0.10, 0.15, 0.50, 0.75, 0.05]
        case .energetic: return [0.90, 0.90, 0.50, 0.45, 0.40]
        case .reachHigh: return [0.50, 0.50, 0.95, 0.60, 0.20]
        case .reachLow: return [0.50, 0.50, 0.05, 0.60, 0.20]
        case .choppy: return [0.60, 0.70, 0.50, 0.10, 0.80]
        case .flowing: return [0.40, 0.50, 0.50, 0.95, 0.10]
        }
    }
}
