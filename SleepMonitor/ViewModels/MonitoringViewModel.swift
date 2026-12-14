import Foundation
import Combine

/// 一次睡眠监测的完整流程控制：启动/停止采集、生成分期、评分、落库。
/// 监测过程中每 30 秒把草稿写入磁盘，App 被系统终止后可恢复或生成报告。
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
    /// 发现未结束的监测草稿（App 曾被系统终止），供首页提示恢复
    @Published var pendingDraft: MonitoringDraft?

    let motion = MotionCollector()
    let audio = AudioMonitor()

    private let recordingManager = RecordingManager(directory: StoragePaths.recordingsDirectory)
    private let classifier = SleepStageClassifier()
    private let scorer = QualityScorer()
    private let store = SleepSessionStore.shared
    private let draftStore = MonitoringDraftStore()

    private var sessionStart: Date?
    private var timer: Timer?
    private var tickCount = 0
    private var cancellables = Set<AnyCancellable>()
    /// 恢复出来的历史事件（resume 后与新事件合并）
    private var restoredEvents: [AudioEvent] = []
    /// 恢复出来的历史分期（resume 后与新采集合并）
    private var restoredEpochs: [SleepEpoch] = []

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

        // 检查上次是否有未结束的监测（App 被系统终止的情况）
        pendingDraft = draftStore.load()
    }

    // MARK: - 开始 / 停止

    func startMonitoring() {
        guard !isMonitoring else { return }
        if pendingDraft != nil {
            errorMessage = "请先处理上面未结束的监测（恢复或结束）。"
            return
        }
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
        restoredEvents = []
        restoredEpochs = []
        elapsed = 0
        audioInterrupted = false
        tickCount = 0
        pendingDraft = nil
        draftStore.clear()

        do {
            try audio.start(recordingDirectory: StoragePaths.recordingsDirectory)
        } catch {
            errorMessage = "音频启动失败：\(error.localizedDescription)"
            return
        }
        motion.start()

        isMonitoring = true
        startTimer()
        persistDraft()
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

        // 合并恢复的数据 + 本次采集的数据，再分期
        var built = currentEpochs()
        built = classifier.classify(built)

        let events = restoredEvents + audio.events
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
        draftStore.clear()

        epochs = built
        isMonitoring = false
        audioInterrupted = false
        sessionStart = nil
        restoredEvents = []
        restoredEpochs = []
    }

    // MARK: - 草稿恢复

    /// 恢复未结束的监测并继续采集。
    func resumeDraft() {
        guard let draft = pendingDraft else { return }
        pendingDraft = nil
        errorMessage = nil

        restoredEpochs = draft.epochs
        restoredEvents = draft.events
        sessionStart = draft.sessionStart
        epochs = draft.epochs
        audioEvents = draft.events
        elapsed = Date().timeIntervalSince(draft.sessionStart)
        tickCount = 0
        audioInterrupted = false

        do {
            try audio.start(recordingDirectory: StoragePaths.recordingsDirectory)
        } catch {
            errorMessage = "恢复失败：\(error.localizedDescription)"
            pendingDraft = draft   // 放回去，让用户还能选择结束
            return
        }
        motion.start()
        isMonitoring = true
        startTimer()
        persistDraft()
    }

    /// 用草稿里已保存的数据直接生成报告。
    func finalizeDraft() {
        guard let draft = pendingDraft else { return }
        pendingDraft = nil

        guard !draft.epochs.isEmpty else {
            draftStore.clear()
            return
        }

        let built = classifier.classify(draft.epochs)
        let end = max(draft.lastUpdate, draft.sessionStart.addingTimeInterval(1))
        var session = SleepSession(
            startDate: draft.sessionStart,
            endDate: end,
            epochs: built,
            audioEvents: draft.events
        )
        let result = scorer.score(session: session)
        session.qualityScore = result.score
        session.qualityFactors = result.factors

        store.add(session)
        recordingManager.purgeExpired()
        draftStore.clear()
    }

    /// 丢弃未结束的监测草稿。
    func discardDraft() {
        pendingDraft = nil
        draftStore.clear()
    }

    // MARK: - 定时与落盘

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, let start = self.sessionStart else { return }
            self.elapsed = Date().timeIntervalSince(start)
            // 每 60 秒做一次音频引擎健康检查，引擎意外停止时自动拉起。
            self.tickCount += 1
            if self.tickCount % 60 == 0 {
                self.audio.ensureRunning()
            }
            // 每 30 秒把监测草稿写入磁盘，防止 App 被系统终止后丢失数据。
            if self.tickCount % 30 == 0 {
                self.persistDraft()
            }
        }
    }

    /// 立即把当前监测进度写入磁盘（进入后台时也会调用）。
    func persistDraft() {
        guard isMonitoring, let start = sessionStart else { return }
        let draft = MonitoringDraft(
            sessionStart: start,
            epochs: currentEpochs(),
            events: restoredEvents + audio.events,
            lastUpdate: Date()
        )
        draftStore.save(draft)
    }

    /// 已采集的分期 = 恢复的历史分期 + 本次新采集的分期（按时间去重）
    private func currentEpochs() -> [SleepEpoch] {
        guard let start = sessionStart else { return restoredEpochs }
        var all = restoredEpochs
        var known = Set(all.map { $0.start.timeIntervalSince1970 })
        for epoch in motion.buildEpochs(start: start) {
            let key = epoch.start.timeIntervalSince1970
            if !known.contains(key) {
                all.append(epoch)
                known.insert(key)
            }
        }
        all.sort { $0.start < $1.start }
        return all
    }
}
