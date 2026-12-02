import Foundation

/// 仅基于体动（加速度计）的睡眠分期启发式算法。
///
/// 说明：手机侧没有心率/血氧/眼动信号，本算法只能可靠区分「清醒 / 浅睡 / 深睡」；
/// REM 用「低体动 + 局部方差升高」近似估计，精度有限，仅作参考（详见 README）。
/// 阈值均为经验值，真机部署前需要标定。
struct SleepStageClassifier {
    var awakeThreshold: Double = 0.18
    var deepThreshold: Double = 0.06
    var remVarianceThreshold: Double = 0.004
    var smoothWindow: Int = 3

    func classify(_ epochs: [SleepEpoch]) -> [SleepEpoch] {
        guard epochs.count >= 3 else {
            return epochs.map { epoch in
                var e = epoch
                e.stage = epoch.activity > awakeThreshold ? .awake : .light
                return e
            }
        }

        let raw = epochs.map(\.activity)
        let smoothed = smooth(raw)

        var result = epochs
        for i in result.indices {
            let activity = smoothed[i]
            let stage: SleepStage
            if activity > awakeThreshold {
                stage = .awake
            } else if activity < deepThreshold {
                stage = .deep
            } else {
                // 介于浅睡与深睡之间：用局部方差近似 REM（REM 存在间歇性微动）。
                let variance = localVariance(raw, around: i)
                stage = variance > remVarianceThreshold ? .rem : .light
            }
            result[i].stage = stage
        }
        return result
    }

    private func smooth(_ values: [Double]) -> [Double] {
        values.indices.map { i in
            let lo = max(0, i - smoothWindow)
            let hi = min(values.count - 1, i + smoothWindow)
            let segment = values[lo...hi]
            return segment.reduce(0, +) / Double(segment.count)
        }
    }

    private func localVariance(_ values: [Double], around i: Int) -> Double {
        let lo = max(0, i - smoothWindow)
        let hi = min(values.count - 1, i + smoothWindow)
        let segment = Array(values[lo...hi])
        guard !segment.isEmpty else { return 0 }
        let mean = segment.reduce(0, +) / Double(segment.count)
        return segment.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(segment.count)
    }
}
