import Foundation

/// 一个固定时长的监测片段（epoch），承载该时段的平均体动与判定出的睡眠阶段。
struct SleepEpoch: Codable, Identifiable {
    let id: UUID
    let start: Date
    let duration: TimeInterval
    /// 归一化体动（0~1），值越大代表动作越剧烈。
    let activity: Double
    var stage: SleepStage

    var end: Date { start.addingTimeInterval(duration) }

    init(id: UUID = UUID(), start: Date, duration: TimeInterval, activity: Double, stage: SleepStage = .unknown) {
        self.id = id
        self.start = start
        self.duration = duration
        self.activity = activity
        self.stage = stage
    }
}
