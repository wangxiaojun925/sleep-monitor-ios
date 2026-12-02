import Foundation

/// 一整晚的睡眠会话。
struct SleepSession: Codable, Identifiable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    var epochs: [SleepEpoch]
    var audioEvents: [AudioEvent]
    /// 0~100 的综合质量分。
    var qualityScore: Int?
    /// 各维度子分（0~1），键为中文维度名。
    var qualityFactors: [String: Double]

    init(id: UUID = UUID(),
         startDate: Date,
         endDate: Date,
         epochs: [SleepEpoch] = [],
         audioEvents: [AudioEvent] = [],
         qualityScore: Int? = nil,
         qualityFactors: [String: Double] = [:]) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.epochs = epochs
        self.audioEvents = audioEvents
        self.qualityScore = qualityScore
        self.qualityFactors = qualityFactors
    }

    /// 在床上总时长。
    var timeInBed: TimeInterval { endDate.timeIntervalSince(startDate) }

    /// 实际睡眠总时长（清醒与未知阶段除外）。
    var totalSleep: TimeInterval {
        epochs.filter { $0.stage != .awake && $0.stage != .unknown }
              .reduce(0) { $0 + $1.duration }
    }

    /// 各睡眠阶段时长。
    var stageDurations: [SleepStage: TimeInterval] {
        var result: [SleepStage: TimeInterval] = [:]
        for e in epochs {
            result[e.stage, default: 0] += e.duration
        }
        return result
    }

    /// 睡眠效率（睡眠时长 / 在床上时长）。
    var sleepEfficiency: Double {
        guard timeInBed > 0 else { return 0 }
        return totalSleep / timeInBed
    }

    /// 夜间觉醒次数（由睡眠转入清醒的次数）。
    var awakenings: Int {
        var count = 0
        var wasAsleep = false
        for e in epochs {
            let asleep = e.stage != .awake && e.stage != .unknown
            if wasAsleep && !asleep { count += 1 }
            wasAsleep = asleep
        }
        return count
    }

    var apneaEventCount: Int {
        audioEvents.filter { $0.kind == .apnea }.count
    }
}
