import Foundation
import AVFoundation
import Combine

/// 极简录音片段播放器（用于回放鼾声/梦话片段）。
final class AudioPlaybackController: ObservableObject {
    @Published var isPlaying = false
    @Published var currentURL: URL?

    private var player: AVAudioPlayer?

    func toggle(url: URL) {
        if currentURL == url && isPlaying {
            stop()
            return
        }
        play(url: url)
    }

    func play(url: URL) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.play()
            player = p
            currentURL = url
            isPlaying = true
        } catch {
            isPlaying = false
        }
    }

    func stop() {
        player?.stop()
        player = nil
        currentURL = nil
        isPlaying = false
    }
}
