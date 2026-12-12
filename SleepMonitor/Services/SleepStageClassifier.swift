import Foundation

/// 基于体动（加速度计）的睡眠分期启发式算法。
///
/// 手机侧没有心率/眼动信号，且夜间体动幅度整体很小、不同手机差异很大，
/// 因此不使用固定阈值，而是按「当晚活动量排名」做相对划分，
/// 保证清醒/浅睡/深睡/REM 都有合理占比（精度有限，仅作参考）：
///   - 清醒：活动量最高的约 8%
///   - REM ：次高的约 18%
///   - 浅睡：中间的约 40%
///   - 深睡：最低的约 34%
struct SleepStageClassifier {
    var smoothWindow: Int = 4

    func classify(_ epochs: [SleepEpoch]) -> [SleepEpoch] {
        guard epochs.count >= 6 else {
            return epochs.map { epoch in
                var e = epoch
                e.stage = epoch.activity > 0.08 ? .awake : .light
                return e
            }
        }

        let raw = epochs.map(\.activity)
        let smoothed = smooth(raw)

        // 按活动量从低到高排名，再按排名分配阶段。
        // 这样即使整晚体动都很小、数值几乎相等，也能得到合理的四阶段分布。
        let order = smoothed.indices.sorted { smoothed[$0] < smoothed[$1] }
        let n = order.count
        let awakeStart = Int(Double(n) * 0.92)
        let remStart = Int(Double(n) * 0.74)
        let lightStart = Int(Double(n) * 0.34)

        var result = epochs
        for (rank, index) in order.enumerated() {
            let stage: SleepStage
            if rank >= awakeStart {
                stage = .awake
            } else if rank >= remStart {
                stage = .rem
            } else if rank >= lightStart {
                stage = .light
            } else {
                stage = .deep
            }
            result[index].stage = stage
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
}
