import Foundation
import Combine

/// 一次睡眠监测的完整流程控制：启动/停止采集、生成分期、评分、落库。
final class MonitoringViewModel: ObservableObject {
    @Published var isMonitoring = false
    @Published var elapsed: TimeInterval = 0
    @Published var currentActivity: Double = 0
    @Published var currentAudioLevel: Double = 0
    @Published var epochs: [SleepEpoch] = []
    @Published var audioEvents: [AudioEvent] = []
    /// 音频是否正被系统中断（来电/闹钟等），界面据此提示。
    @Published var audioInterrupted = false
    @Published var errorMessage: String?

    let motion = MotionCollector()
    let audio = AudioMonitor()

    private let recordingManager = RecordingManager(directory: StoragePaths.recordingsDirectory)
    private let classifier = SleepStageClassifier()
    private let scorer = QualityScorer()
    private let store = SleepSessionStore.shared

    private var sessionStart: Date?
    private var timer: Timer?
    private var tickCount = 0
    private var cancellables = Set<AnyCancellable>()

    init() {
        // 启动即清理过期录音，落实 7 天循环删除。
        recordingManager.purgeExpired()

        // 将体动注入音频检测，用于呼吸暂停判定（仅静止时评估）。
        audio.activityProvider = { [weak self] in self?.currentActivity ?? 0 }

        motion.$currentActivity
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.currentActivity = value }
            .store(in: &cancellables)

        audio.$currentLevel
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.currentAudioLevel = value }
            .store(in: &cancellables)

        audio.$events
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.audioEvents = value }
            .store(in: &cancellables)

        audio.$interruptionActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.audioInterrupted = value }
            .store(in: &cancellables)
    }

    func startMonitoring() {
        guard !isMonitoring else { return }
        errorMessage = nil

        audio.requestPermission { [weak self] micGranted in
            guard let self else { return }
            guard micGranted else {
                self.errorMessage = "未获得麦克风权限，请在系统设置中开启后再试。"
                return
            }
            self.begin()
        }
    }

    private func begin() {
        let start = Date()
        sessionStart = start
        epochs = []
        audioEvents = []
        elapsed = 0
        audioInterrupted = false
        tickCount = 0

        do {
            try audio.start(recordingDirectory: StoragePaths.recordingsDirectory)
        } catch {
            errorMessage = "音频启动失败：\(error.localizedDescription)"
            return
        }
        motion.start()

        isMonitoring = true
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, let start = self.sessionStart else { return }
            self.elapsed = Date().timeIntervalSince(start)
            // 每 60 秒做一次音频引擎健康检查，引擎意外停止时自动拉起。
            self.tickCount += 1
            if self.tickCount % 60 == 0 {
                self.audio.ensureRunning()
            }
        }
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        let end = Date()
        timer?.invalidate()
        timer = nil
        motion.stop()
        audio.stop()

        guard let start = sessionStart else {
            isMonitoring = false
            return
        }

        // 生成 epoch 并分期。
        var built = motion.buildEpochs(start: start)
        built = classifier.classify(built)

        // 直接读取 audio.events（stop() 已同步收尾最后一个事件），避免异步竞态。
        let events = audio.events
        audioEvents = events

        var session = SleepSession(
            startDate: start,
            endDate: end,
            epochs: built,
            audioEvents: events
        )
        let result = scorer.score(session: session)
        session.qualityScore = result.score
        session.qualityFactors = result.factors

        store.add(session)
        recordingManager.purgeExpired()

        epochs = built
        isMonitoring = false
        audioInterrupted = false
        sessionStart = nil
    }
}
