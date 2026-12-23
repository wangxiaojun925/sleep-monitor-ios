import Foundation
import AVFoundation
import Combine
import Accelerate

/// 麦克风采集 + 鼾声/梦话/疑似呼吸暂停（音频侧）检测 + 事件片段录音。
///
/// 检测原理（简化版，非医学诊断）：
/// - 用 FFT 计算 500Hz 以下能量占比：低频占主导 → 鼾声；否则 → 梦话/说话。
/// - 单次事件：从检测到声音开始录，最后一次声音后静音 20 秒才结束；单段最长 5 分钟。
/// - 鼾声/梦话结束后继续录“静音段”：静音 ≥10 秒且体动小 → 疑似呼吸暂停（带录音，仅筛查式提醒）。
final class AudioMonitor: ObservableObject {
    @Published var currentLevel: Double = 0   // 当前 RMS（线性，0~1）
    @Published var isRunning = false
    @Published var events: [AudioEvent] = []
    /// 音频会话是否正被系统中断（来电、闹钟、Siri 等）。
    @Published var interruptionActive = false

    /// 供呼吸暂停判定使用的当前体动（0~1），由外部注入。
    var activityProvider: (() -> Double)?

    var onEvent: ((AudioEvent) -> Void)?

    private let engine = AVAudioEngine()
    private var inputFormat: AVAudioFormat?
    private var recordingDirectory: URL?

    // 检测参数（启动后自动校准噪声底，阈值动态更新）
    private var loudThreshold: Double = 0.02
    private var silenceThreshold: Double = 0.006
    private var minEventDuration: TimeInterval = 1.0
    /// 最后一次声音之后再静音多少秒才结束片段（要求 20 秒）
    private var postRoll: TimeInterval = 20.0
    /// 单段录音最长时间（要求 5 分钟），到点自动切段并循环续录
    private var maxSegmentDuration: TimeInterval = 300.0
    private var apneaGap: TimeInterval = 10.0
    private var apneaActivityMax: Double = 0.10
    /// 呼吸暂停静音段最长录多少秒（到点结束本段并按 10 秒门槛判定）
    private var apneaRecordMax: TimeInterval = 60.0
    /// 低频能量占比 ≥ 该值判为鼾声（否则梦话）
    private let snoreLowRatioThreshold: Double = 0.5

    // 噪声底自动校准（启动后前约 3 秒采样环境音量）
    private var noiseFloor: Double = 0.005
    private var calibrationSamples: [Double] = []
    private var calibrated = false

    // 频谱特征累计（用于事件结束时判定鼾声/梦话）
    private var snoreLowRatioSum: Double = 0
    private var snoreFeatureCount: Int = 0
    private var fftSetup: FFTSetup?
    private var fftSize: Int = 0

    // 录音状态机
    private enum RecState {
        case idle
        case recording(kind: AudioEventKind, start: Date, file: AVAudioFile, url: URL)
    }
    private var state: RecState = .idle
    private var lastLoudTime: Date?

    private let stateLock = NSLock()

    /// tap 是否已安装（避免重复安装/移除导致运行时崩溃）
    private var tapInstalled = false
    /// 音频中断监听器
    private var interruptionObserver: NSObjectProtocol?

    func requestPermission(completion: @escaping (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func start(recordingDirectory: URL) throws {
        guard !isRunning else { return }
        self.recordingDirectory = recordingDirectory
        try FileManager.default.createDirectory(at: recordingDirectory, withIntermediateDirectories: true)

        // 每次开始监测都重新校准，适应当前房间的环境噪声
        calibrated = false
        calibrationSamples.removeAll()

        try configureSession()
        try installTapAndStart()
        registerInterruptionObserver()
        isRunning = true
    }

    func stop() {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
            interruptionObserver = nil
        }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        finalizeCurrentRecording(at: Date())
        isRunning = false
        interruptionActive = false
    }

    // MARK: - 会话与引擎

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        // 16kHz 足以记录鼾声/梦话，同时把录音文件体积降到约三分之一
        try? session.setPreferredSampleRate(16000)
        try session.setActive(true)
    }

    private func installTapAndStart() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        inputFormat = format
        if !tapInstalled {
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
                self?.process(buffer: buffer)
            }
            tapInstalled = true
        }
        engine.prepare()
        if !engine.isRunning {
            try engine.start()
        }
    }

    // MARK: - 音频中断自动恢复

    private func registerInterruptionObserver() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }

        switch type {
        case .began:
            interruptionActive = true
            // 收尾进行中的片段，避免中断后继续写入失效的文件句柄
            finalizeCurrentRecording(at: Date())

        case .ended:
            interruptionActive = false
            let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            // 监测场景希望尽量恢复录音；即使系统未给 shouldResume 也尝试一次
            if options.contains(.shouldResume) || isRunning {
                restartAfterInterruption()
            }

        @unknown default:
            break
        }
    }

    private func restartAfterInterruption() {
        do {
            try configureSession()
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
        } catch {
            // 重启失败：重装 tap 再试一次
            if tapInstalled {
                engine.inputNode.removeTap(onBus: 0)
                tapInstalled = false
            }
            engine.stop()
            try? installTapAndStart()
        }
    }

    /// 供外部定时健康检查调用：引擎意外停止时自动重启。
    func ensureRunning() {
        guard isRunning else { return }
        if !engine.isRunning {
            restartAfterInterruption()
        }
    }

    // MARK: - 实时处理（在音频回调线程执行）

    private func process(buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }

        var sumSquares: Float = 0
        for i in 0..<frames {
            let value = channel[i]
            sumSquares += value * value
        }

        let rms = Double(sqrt(sumSquares / Float(frames)))
        let lowRatio = lowFrequencyRatio(buffer: buffer)
        let now = Date()

        DispatchQueue.main.async { [weak self] in
            self?.currentLevel = rms
        }

        handle(rms: rms, lowRatio: lowRatio, now: now, buffer: buffer)
    }

    /// 计算 500Hz 以下能量占比（0~1），用来区分鼾声（低频为主）与梦话（高频更多）。
    private func lowFrequencyRatio(buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n >= 256, n % 2 == 0 else { return 0 }
        let half = n / 2

        if fftSize != n {
            if let old = fftSetup { vDSP_destroy_fftsetup(old) }
            fftSetup = vDSP_create_fftsetup(vDSP_Length(log2(Double(n))), FFTRadix(kFFTRadix2))
            fftSize = n
        }
        guard let setup = fftSetup else { return 0 }

        var result: Double = 0
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realBuf in
            imag.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                channel.withMemoryRebound(to: DSPComplex.self, capacity: half) { complexPtr in
                    vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(half))
                }
                vDSP_fft_zrip(setup, &split, 1, vDSP_Length(log2(Double(n))), FFTDirection(FFT_FORWARD))

                var magnitudes = [Float](repeating: 0, count: half)
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(half))

                let sampleRate = buffer.format.sampleRate
                guard sampleRate > 0 else { return }
                let binWidth = sampleRate / Double(n)
                let cutoffBin = Int(500.0 / binWidth)

                var low: Double = 0
                var total: Double = 0
                for i in 1..<half {
                    let magnitude = Double(magnitudes[i])
                    total += magnitude
                    if i <= cutoffBin { low += magnitude }
                }
                result = total > 0 ? low / total : 0
            }
        }
        return result
    }

    private func handle(rms: Double, lowRatio: Double, now: Date, buffer: AVAudioPCMBuffer) {
        stateLock.lock()
        defer { stateLock.unlock() }

        // 启动后前约 3 秒采样环境噪声底，用中位数自动设定检测阈值
        if !calibrated {
            calibrationSamples.append(rms)
            if calibrationSamples.count >= 72 {
                let sorted = calibrationSamples.sorted()
                noiseFloor = sorted[sorted.count / 2]
                applyThresholds()
                calibrated = true
                calibrationSamples.removeAll()
            }
            return
        }

        let loud = rms > loudThreshold

        // 空闲时缓慢自适应噪声底，适应环境变化（如空调、风扇开关）
        if !loud, case .idle = state {
            noiseFloor = noiseFloor * 0.995 + rms * 0.005
            applyThresholds()
        }

        switch state {
        case .idle:
            if loud {
                startLoudRecording(lowRatio: lowRatio, now: now, buffer: buffer)
            }

        case .recording(let kind, let start, let file, let url):
            do {
                try file.write(from: buffer)
            } catch {
                // 写入失败：立即收尾，避免持续丢音频
                finalizeRecording(start: start, kind: kind, url: url, now: now, startApneaWatch: false)
                return
            }

            if kind == .apnea {
                // 正在录“呼吸暂停静音段”
                handleApneaRecording(start: start, url: url, loud: loud, lowRatio: lowRatio, now: now, buffer: buffer)
                return
            }

            if loud {
                lastLoudTime = now
                snoreLowRatioSum += lowRatio
                snoreFeatureCount += 1
            }

            // 到达单段上限（5 分钟）：切段；若仍在响，立即开始新的一段，循环续录
            if now.timeIntervalSince(start) >= maxSegmentDuration {
                finalizeRecording(start: start, kind: kind, url: url, now: now, startApneaWatch: false)
                if loud {
                    startLoudRecording(lowRatio: lowRatio, now: now, buffer: buffer)
                } else {
                    beginApneaWatch(now: now)
                }
                return
            }

            // 最后一次声音之后再静音 postRoll 秒才结束本段
            // （结束的同时会立即开始录“呼吸暂停静音段”）
            if !loud, let lastLoud = lastLoudTime, now.timeIntervalSince(lastLoud) >= postRoll {
                finalizeRecording(start: start, kind: kind, url: url, now: now)
            }
        }
    }

    /// 根据噪声底计算检测阈值（带上下限保护）。
    private func applyThresholds() {
        loudThreshold = min(max(noiseFloor * 4.0, 0.008), 0.06)
        silenceThreshold = min(max(noiseFloor * 1.5, 0.003), 0.02)
    }

    /// 开始一段鼾声/梦话录音（首帧写入）。
    private func startLoudRecording(lowRatio: Double, now: Date, buffer: AVAudioPCMBuffer) {
        lastLoudTime = now
        snoreLowRatioSum = 0
        snoreFeatureCount = 0
        guard let file = makeFile(now: now) else { return }
        do {
            try file.write(from: buffer)
            state = .recording(kind: lowRatio >= snoreLowRatioThreshold ? .snore : .talk,
                               start: now, file: file, url: file.url)
            snoreLowRatioSum = lowRatio
            snoreFeatureCount = 1
        } catch {
            // 首帧写入失败：放弃该片段，避免产生空文件
            try? FileManager.default.removeItem(at: file.url)
        }
    }

    /// 开始录“呼吸暂停静音段”（从鼾声/梦话录音结束那一刻起）。
    private func beginApneaWatch(now: Date) {
        guard let file = makeFile(now: now) else { return }
        state = .recording(kind: .apnea, start: now, file: file, url: file.url)
    }

    /// 静音段录音处理：声音回来 / 体动 / 到上限 → 收尾判定。
    private func handleApneaRecording(start: Date, url: URL, loud: Bool, lowRatio: Double,
                                      now: Date, buffer: AVAudioPCMBuffer) {
        if loud {
            // 声音回来了：静音段到此为止（≥10 秒才算呼吸暂停），并立即开始新的鼾声/梦话录音
            finalizeApneaSegment(start: start, url: url, now: now)
            startLoudRecording(lowRatio: lowRatio, now: now, buffer: buffer)
            return
        }

        let activity = activityProvider?() ?? 0
        if activity >= apneaActivityMax {
            // 体动明显 → 不是呼吸暂停，放弃本段
            try? FileManager.default.removeItem(at: url)
            state = .idle
            lastLoudTime = nil
            return
        }

        if now.timeIntervalSince(start) >= apneaRecordMax {
            // 静音已到上限（60 秒）→ 按 10 秒门槛判定后结束
            finalizeApneaSegment(start: start, url: url, now: now)
        }
    }

    private func finalizeApneaSegment(start: Date, url: URL, now: Date) {
        let duration = now.timeIntervalSince(start)
        if duration >= apneaGap {
            let event = AudioEvent(
                kind: .apnea,
                start: start,
                duration: duration,
                recordingURL: url,
                peakLevel: 0,
                confidence: 0.4
            )
            emit(event)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
        state = .idle
        lastLoudTime = nil
        snoreLowRatioSum = 0
        snoreFeatureCount = 0
    }

    private func finalizeRecording(start: Date, kind: AudioEventKind, url: URL, now: Date, startApneaWatch: Bool = true) {
        let duration = now.timeIntervalSince(start)
        if duration >= minEventDuration {
            let finalKind = resolvedKind(fallback: kind)
            let event = AudioEvent(
                kind: finalKind,
                start: start,
                duration: duration,
                recordingURL: url,
                peakLevel: 0,
                confidence: 0.5
            )
            emit(event)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
        state = .idle
        lastLoudTime = nil
        snoreLowRatioSum = 0
        snoreFeatureCount = 0

        // 鼾声/梦话结束后紧接着录“呼吸暂停静音段”，结束后统一判定
        if startApneaWatch {
            beginApneaWatch(now: now)
        }
    }

    /// 用整段录音累计的低频能量占比判定：低频占主导 → 鼾声，否则 → 梦话。
    private func resolvedKind(fallback: AudioEventKind) -> AudioEventKind {
        guard snoreFeatureCount > 0 else { return fallback }
        let average = snoreLowRatioSum / Double(snoreFeatureCount)
        return average >= snoreLowRatioThreshold ? .snore : .talk
    }

    private func finalizeCurrentRecording(at now: Date) {
        stateLock.lock()
        defer { stateLock.unlock() }
        if case .recording(let kind, let start, _, let url) = state {
            if kind == .apnea {
                finalizeApneaSegment(start: start, url: url, now: now)
            } else {
                finalizeRecording(start: start, kind: kind, url: url, now: now, startApneaWatch: false)
            }
        }
    }

    private func makeFile(now: Date) -> AVAudioFile? {
        guard let directory = recordingDirectory,
              let format = inputFormat else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        let name = "clip_\(formatter.string(from: now)).caf"
        let url = directory.appendingPathComponent(name)
        // 使用与 tap 相同的原生格式写入，保证 buffer 与文件 processingFormat 一致。
        return try? AVAudioFile(forWriting: url, settings: format.settings)
    }

    private func emit(_ event: AudioEvent) {
        // 主线程同步追加，确保 stop() 收尾的最后一个事件能立即被会话保存读取；
        // 音频线程则切回主线程，保证 @Published 在主线程更新。
        if Thread.isMainThread {
            events.append(event)
            onEvent?(event)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.events.append(event)
                self.onEvent?(event)
            }
        }
    }

    deinit {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
