import Foundation

/// Fits a UserProfile from calibration recordings:
///
/// 1. Per-feature normalization ranges: 5th–95th percentile across all
///    recorded MotionFeatureVectors, so outliers don't stretch the range.
/// 2. Ridge regression from range-normalized features (+ bias) to the
///    normalized conditioning targets implied by each prompt.
///
/// Plain Swift (the matrices are 5×5 — Gaussian elimination is plenty; no
/// Core ML here per the M4 spec). Returns nil only when there isn't enough
/// data to fit at all; degenerate-but-fittable data is the mapper's problem
/// (it falls back toward defaults per feature).
struct ProfileFitter: ProfileFitting {
    static let ridgeLambda = 0.1
    /// ~1 s of 30 Hz samples; below this a prompt recording is unusable.
    static let minimumSamplesPerPrompt = 30
    static let percentileLow = 0.05
    static let percentileHigh = 0.95

    func fit(_ recordings: [CalibrationPrompt: [MotionFeatureVector]]) -> UserProfile? {
        let usable = recordings.filter { $0.value.count >= Self.minimumSamplesPerPrompt }
        guard usable.count == CalibrationPrompt.allCases.count else { return nil }

        let features = MappedFeature.allCases
        let allSamples = usable.values.flatMap { $0 }

        // 1. Percentile ranges.
        var ranges: [String: ClosedRange<Float>] = [:]
        for feature in features {
            let values = allSamples.map { feature.value(from: $0) }.sorted()
            let low = percentile(values, Self.percentileLow)
            let high = percentile(values, Self.percentileHigh)
            ranges[feature.rawValue] = low...max(high, low)
        }

        // 2. Ridge regression on normalized features + bias.
        let columnCount = features.count + 1
        var rows: [[Double]] = []
        var targets: [[Double]] = []
        for (prompt, samples) in usable {
            let target = prompt.conditioningTarget.map(Double.init)
            for sample in samples {
                var row = features.map { feature -> Double in
                    let range = ranges[feature.rawValue]!
                    let width = range.upperBound - range.lowerBound
                    guard width >= feature.minimumUsableWidth else { return 0.5 }
                    let normalized = (feature.value(from: sample) - range.lowerBound) / width
                    return Double(clamp(normalized, 0, 1))
                }
                row.append(1.0) // bias
                rows.append(row)
                targets.append(target)
            }
        }

        // A = XᵀX + λI, b_j = XᵀY_j; solve A·w_j = b_j per output.
        var gram = [[Double]](repeating: [Double](repeating: 0, count: columnCount), count: columnCount)
        for row in rows {
            for i in 0..<columnCount {
                for j in 0..<columnCount {
                    gram[i][j] += row[i] * row[j]
                }
            }
        }
        for i in 0..<columnCount {
            gram[i][i] += Self.ridgeLambda * Double(rows.count) / Double(columnCount)
        }

        let outputCount = CalibrationPrompt.calm.conditioningTarget.count
        var weights: [[Float]] = []
        for output in 0..<outputCount {
            var rhs = [Double](repeating: 0, count: columnCount)
            for (row, target) in zip(rows, targets) {
                for i in 0..<columnCount {
                    rhs[i] += row[i] * target[output]
                }
            }
            guard let solution = Self.solve(gram, rhs), solution.allSatisfy({ $0.isFinite }) else {
                return nil
            }
            weights.append(solution.map(Float.init))
        }

        return UserProfile(featureRanges: ranges, mappingWeights: weights, calibrationDate: Date())
    }

    private func percentile(_ sorted: [Float], _ p: Double) -> Float {
        guard !sorted.isEmpty else { return 0 }
        let index = Int((Double(sorted.count - 1) * p).rounded())
        return sorted[max(0, min(index, sorted.count - 1))]
    }

    /// Gaussian elimination with partial pivoting. Returns nil on a singular
    /// matrix (cannot happen with λ > 0, but belt and braces).
    static func solve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        let n = rhs.count
        var a = matrix
        var b = rhs

        for pivot in 0..<n {
            var maxRow = pivot
            for row in (pivot + 1)..<n where abs(a[row][pivot]) > abs(a[maxRow][pivot]) {
                maxRow = row
            }
            if maxRow != pivot {
                a.swapAt(pivot, maxRow)
                b.swapAt(pivot, maxRow)
            }
            let pivotValue = a[pivot][pivot]
            guard abs(pivotValue) > 1e-12 else { return nil }

            for row in (pivot + 1)..<n {
                let factor = a[row][pivot] / pivotValue
                for column in pivot..<n {
                    a[row][column] -= factor * a[pivot][column]
                }
                b[row] -= factor * b[pivot]
            }
        }

        var solution = [Double](repeating: 0, count: n)
        for row in stride(from: n - 1, through: 0, by: -1) {
            var sum = b[row]
            for column in (row + 1)..<n {
                sum -= a[row][column] * solution[column]
            }
            solution[row] = sum / a[row][row]
        }
        return solution
    }
}
