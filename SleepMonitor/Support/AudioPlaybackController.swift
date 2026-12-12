import Foundation
import AVFoundation
import Combine

/// 录音片段播放器：播放/暂停、拖动定位、音纹波形数据。
final class AudioPlaybackController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    /// 归一化到 0~1 的波形峰值（用于画音纹）
    @Published var waveform: [Double] = []
    @Published var currentURL: URL?
    @Published var isLoading = false

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?

    // MARK: - 加载

    func load(url: URL) {
        guard currentURL != url else { return }
        stop()
        currentURL = url
        isLoading = true
        waveform = []
        duration = 0
        currentTime = 0

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fileDuration = Self.computeDuration(url: url)
            let samples = Self.computeWaveform(url: url, buckets: 90)
            DispatchQueue.main.async {
                guard let self else { return }
                self.duration = fileDuration
                self.waveform = samples
                self.isLoading = false
            }
        }
    }

    // MARK: - 播放控制

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard let url = currentURL else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)

        if player == nil {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.delegate = self
            if let d = player?.duration, d > 0 { duration = d }
        }
        guard let player else { return }
        if player.currentTime >= player.duration - 0.01 {
            player.currentTime = 0
            currentTime = 0
        }
        player.play()
        isPlaying = true
        startProgressTimer()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopProgressTimer()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let target = min(max(time, 0), max(player.duration, 0))
        player.currentTime = target
        currentTime = target
    }

    func stop() {
        stopProgressTimer()
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        currentTime = duration
        stopProgressTimer()
    }

    // MARK: - 私有

    private func startProgressTimer() {
        stopProgressTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let player = self.player, player.isPlaying else { return }
            self.currentTime = player.currentTime
        }
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private static func computeDuration(url: URL) -> TimeInterval {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        let rate = file.processingFormat.sampleRate
        guard rate > 0 else { return 0 }
        return Double(file.length) / rate
    }

    /// 把音频解码成固定数量的归一化峰值，用于绘制音纹。
    private static func computeWaveform(url: URL, buckets: Int) -> [Double] {
        guard let file = try? AVAudioFile(forReading: url) else { return [] }
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { return [] }
        do { try file.read(into: buffer) } catch { return [] }
        guard let channel = buffer.floatChannelData?[0] else { return [] }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return [] }

        let chunk = max(1, count / buckets)
        var peaks = [Double](repeating: 0, count: buckets)
        var maxPeak: Double = 0.000001
        for b in 0..<buckets {
            let start = b * chunk
            let end = min(start + chunk, count)
            guard start < end else { continue }
            var peak: Float = 0
            var i = start
            while i < end {
                let v = abs(channel[i])
                if v > peak { peak = v }
                i += 1
            }
            let value = Double(peak)
            peaks[b] = value
            if value > maxPeak { maxPeak = value }
        }
        return peaks.map { min($0 / maxPeak, 1.0) }
    }
}
