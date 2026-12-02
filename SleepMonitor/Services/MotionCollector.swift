import Foundation
import CoreMotion
import Combine

/// 通过加速度计采集体动，并将原始采样聚合为固定时长的 epoch。
final class MotionCollector: ObservableObject {
    @Published var currentActivity: Double = 0

    private let motionManager = CMMotionManager()
    private let sampleRate: Double = 50
    private var samples: [(time: Date, value: Double)] = []

    var isAvailable: Bool { motionManager.isAccelerometerAvailable }

    func start() {
        guard motionManager.isAccelerometerAvailable else { return }
        samples.removeAll()
        motionManager.accelerometerUpdateInterval = 1.0 / sampleRate
        motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let a = data?.acceleration else { return }
            // 去除重力分量：|合加速度 - 1g| 即为体动强度。
            let magnitude = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            let activity = abs(magnitude - 1.0)
            let normalized = min(activity / 1.5, 1.0)
            self.samples.append((Date(), normalized))
            self.currentActivity = normalized
        }
    }

    func stop() {
        motionManager.stopAccelerometerUpdates()
    }

    /// 将采样按 epoch 时长分桶，返回每桶的平均体动。
    /// - Parameters:
    ///   - start: 会话开始时间（用于对齐桶边界）。
    ///   - epochDuration: 每个 epoch 的时长（秒），默认 30 秒。
    func buildEpochs(start: Date, epochDuration: TimeInterval = 30) -> [SleepEpoch] {
        guard !samples.isEmpty else { return [] }
        var buckets: [Int: [Double]] = [:]
        for sample in samples {
            let offset = sample.time.timeIntervalSince(start)
            guard offset >= 0 else { continue }
            let index = Int(offset / epochDuration)
            buckets[index, default: []].append(sample.value)
        }
        return buckets.keys.sorted().map { index in
            let values = buckets[index]!
            let mean = values.reduce(0, +) / Double(values.count)
            return SleepEpoch(
                start: start.addingTimeInterval(Double(index) * epochDuration),
                duration: epochDuration,
                activity: mean,
                stage: .unknown
            )
        }
    }
}
