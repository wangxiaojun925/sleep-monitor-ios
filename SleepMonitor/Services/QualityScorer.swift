import Foundation

/// 综合睡眠质量评分（0~100）。
struct QualityScorer {
    /// 返回综合分与各维度子分（0~1）。
    func score(session: SleepSession) -> (score: Int, factors: [String: Double]) {
        let totalSleepHours = session.totalSleep / 3600
        let duration = clamp(durationScore(hours: totalSleepHours))
        let efficiency = clamp(efficiencyScore(eff: session.sleepEfficiency))
        let deep = clamp(deepScore(session: session))
        let continuity = clamp(continuityScore(awakenings: session.awakenings))

        // 每个疑似呼吸暂停事件扣 3%，最多扣 25%。
        let apneaPenalty = min(Double(session.apneaEventCount) * 0.03, 0.25)

        let weighted = duration * 0.30 + efficiency * 0.25 + deep * 0.25 + continuity * 0.20
        let final = max(0, min(1, weighted - apneaPenalty))

        return (Int(round(final * 100)),
                ["时长": duration,
                 "效率": efficiency,
                 "深睡": deep,
                 "连续性": continuity])
    }

    private func durationScore(hours: Double) -> Double {
        switch hours {
        case 7...9: return 1.0
        case 6..<7, 9...10: return 0.8
        case 5..<6, 10...11: return 0.6
        case 4..<5: return 0.4
        default: return hours > 11 ? 0.3 : 0.2
        }
    }

    private func efficiencyScore(eff: Double) -> Double {
        eff >= 0.85 ? 1.0 : max(0, eff / 0.85)
    }

    private func deepScore(session: SleepSession) -> Double {
        let deep = session.stageDurations[.deep] ?? 0
        let total = session.totalSleep
        guard total > 0 else { return 0 }
        let ratio = deep / total
        return ratio >= 0.15 ? 1.0 : ratio / 0.15
    }

    private func continuityScore(awakenings: Int) -> Double {
        switch awakenings {
        case 0...1: return 1.0
        case 2: return 0.85
        case 3: return 0.7
        case 4: return 0.55
        default: return 0.4
        }
    }

    private func clamp(_ value: Double) -> Double {
        max(0, min(1, value))
    }
}
