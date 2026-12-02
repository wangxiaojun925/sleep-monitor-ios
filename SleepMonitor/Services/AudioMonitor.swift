import Foundation
import AVFoundation
import Combine

/// 麦克风采集 + 鼾声/梦话/疑似呼吸暂停（音频侧）检测 + 事件片段录音。
///
/// 检测原理（简化版，非医学诊断）：
/// - 响度超过阈值且零交叉率（ZCR）较低 → 判为鼾声（低频、规律）。
/// - 响度超过阈值且 ZCR 较高 → 判为梦话/说话（高频、多变）。
/// - 入睡静止状态下，声音消失超过约 10 秒 → 疑似呼吸暂停（仅筛查式提醒）。
final class AudioMonitor: ObservableObject {
    @Published var currentLevel: Double = 0   // 当前 RMS（线性，0~1）
    @Published var isRunning = false
    @Published var events: [AudioEvent] = []

    /// 供呼吸暂停判定使用的当前体动（0~1），由外部注入。
    var activityProvider: (() -> Double)?

    var onEvent: ((AudioEvent) -> Void)?

    private let engine = AVAudioEngine()
    private var inputFormat: AVAudioFormat?
    private var recordingDirectory: URL?

    // 检测参数（经验值，可按需标定）
    private var loudThreshold: Double = 0.04
    private var silenceThreshold: Double = 0.008
    private var minEventDuration: TimeInterval = 1.0
    private var postRoll: TimeInterval = 1.5
    private var apneaGap: TimeInterval = 10.0
    private var apneaActivityMax: Double = 0.10
    private let snoreZCRThreshold: Double = 0.02

    // 录音状态机
    private enum RecState {
        case idle
        case recording(kind: AudioEventKind, start: Date, file: AVAudioFile, url: URL)
    }
    private var state: RecState = .idle
    private var lastLoudTime: Date?

    // 呼吸暂停（静默间隙）跟踪
    private var lastLoudEnd: Date?
    private var apneaFlagged = false

    private let stateLock = NSLock()

    func requestPermission(completion: @escaping (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func start(recordingDirectory: URL) throws {
        self.recordingDirectory = recordingDirectory
        try FileManager.default.createDirectory(at: recordingDirectory, withIntermediateDirectories: true)

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        inputFormat = format
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            self?.process(buffer: buffer)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        finalizeCurrentRecording(at: Date())
        isRunning = false
    }

    // MARK: - 实时处理（在音频回调线程执行）

    private func process(buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }

        var sumSquares: Float = 0
        var crossings = 0
        var prev: Float = 0
        for i in 0..<frames {
            let value = channel[i]
            sumSquares += value * value
            if i > 0, (prev < 0 && value >= 0) || (prev >= 0 && value < 0) {
                crossings += 1
            }
            prev = value
        }

        let rms = Double(sqrt(sumSquares / Float(frames)))
        let zcr = Double(crossings) / Double(frames)
        let now = Date()

        DispatchQueue.main.async { [weak self] in
            self?.currentLevel = rms
        }

        handle(rms: rms, zcr: zcr, now: now, buffer: buffer)
    }

    private func handle(rms: Double, zcr: Double, now: Date, buffer: AVAudioPCMBuffer) {
        stateLock.lock()
        defer { stateLock.unlock() }

        let loud = rms > loudThreshold
        let silent = rms < silenceThreshold

        switch state {
        case .idle:
            if loud {
                lastLoudEnd = nil
                apneaFlagged = false
                lastLoudTime = now
                let kind: AudioEventKind = zcr < snoreZCRThreshold ? .snore : .talk
                if let file = makeFile(now: now) {
                    try? file.write(from: buffer)
                    state = .recording(kind: kind, start: now, file: file, url: file.url)
                }
            } else {
                trackApnea(now: now)
            }

        case .recording(let kind, let start, let file, let url):
            try? file.write(from: buffer)
            if loud {
                lastLoudTime = now
            } else if let lastLoud = lastLoudTime, now.timeIntervalSince(lastLoud) >= postRoll {
                finalizeRecording(start: start, kind: kind, url: url, now: now)
            }
        }
    }

    private func trackApnea(now: Date) {
        // 仅在体动较小（可能已入睡）时评估呼吸声中断。
        guard let provider = activityProvider, provider() < apneaActivityMax else {
            lastLoudEnd = nil
            apneaFlagged = false
            return
        }
        guard let last = lastLoudEnd else { return }
        if now.timeIntervalSince(last) >= apneaGap, !apneaFlagged {
            apneaFlagged = true
            let event = AudioEvent(
                kind: .apnea,
                start: last,
                duration: now.timeIntervalSince(last),
                recordingURL: nil,
                peakLevel: 0,
                confidence: 0.4
            )
            emit(event)
        }
    }

    private func finalizeRecording(start: Date, kind: AudioEventKind, url: URL, now: Date) {
        let duration = now.timeIntervalSince(start)
        if duration >= minEventDuration {
            let event = AudioEvent(
                kind: kind,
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
        lastLoudEnd = now
        apneaFlagged = false
        state = .idle
        lastLoudTime = nil
    }

    private func finalizeCurrentRecording(at now: Date) {
        stateLock.lock()
        defer { stateLock.unlock() }
        if case .recording(let kind, let start, _, let url) = state {
            finalizeRecording(start: start, kind: kind, url: url, now: now)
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
}
