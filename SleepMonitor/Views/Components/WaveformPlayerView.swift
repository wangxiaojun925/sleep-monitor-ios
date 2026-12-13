import SwiftUI

/// 自包含的录音播放器：内部管理播放状态（用于事件详情弹窗）。
struct WaveformPlayerView: View {
    let url: URL
    @StateObject private var player = AudioPlaybackController()

    var body: some View {
        WaveformPlayerContent(player: player, url: url)
            .onAppear { player.load(url: url) }
            .onDisappear { player.stop() }
    }
}

/// 波形 + 进度 + 拖动定位，使用外部传入的播放器（列表里共用同一个播放器）。
struct WaveformPlayerContent: View {
    @ObservedObject var player: AudioPlaybackController
    let url: URL
    /// 是否显示自带播放按钮（列表行的按钮在最外层，可设为 false）
    var showsPlayButton: Bool = true

    /// 拖动中的临时进度（0~1），nil 表示未拖动
    @State private var dragProgress: Double?

    private var progress: Double {
        if let dragProgress { return dragProgress }
        guard player.duration > 0 else { return 0 }
        return min(max(player.currentTime / player.duration, 0), 1)
    }

    private var isThisClip: Bool { player.currentURL == url }

    var body: some View {
        VStack(spacing: 8) {
            waveformView
            HStack(spacing: 10) {
                if showsPlayButton {
                    Button {
                        toggle()
                    } label: {
                        Image(systemName: player.isPlaying && isThisClip ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 30))
                    }
                    .buttonStyle(.plain)
                }
                Text(timeText(player.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(timeText(player.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func toggle() {
        if isThisClip {
            if player.isPlaying { player.pause() } else { player.play() }
        } else {
            player.load(url: url)
            player.play()
        }
    }

    private var waveformView: some View {
        GeometryReader { geo in
            ZStack {
                if player.waveform.isEmpty {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.12))
                        .overlay(
                            Text(player.isLoading && isThisClip ? "加载音纹…" : "无音频数据")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        )
                } else {
                    Canvas { context, size in
                        drawBars(context: context, size: size)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isThisClip, geo.size.width > 0 else { return }
                        dragProgress = min(max(value.location.x / geo.size.width, 0), 1)
                    }
                    .onEnded { value in
                        guard isThisClip, geo.size.width > 0 else { return }
                        let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                        player.seek(to: ratio * player.duration)
                        dragProgress = nil
                    }
            )
        }
        .frame(height: 44)
    }

    private func drawBars(context: GraphicsContext, size: CGSize) {
        let samples = player.waveform
        guard !samples.isEmpty, size.width > 0 else { return }
        let count = samples.count
        let barWidth = size.width / CGFloat(count)
        let midY = size.height / 2
        let playedWidth = progress * size.width

        for (index, sample) in samples.enumerated() {
            let x = CGFloat(index) * barWidth
            let height = max(1.5, CGFloat(sample) * (size.height - 6))
            let rect = CGRect(x: x + 0.5, y: midY - height / 2, width: max(1, barWidth - 1), height: height)
            let played = (x + barWidth / 2) <= playedWidth
            let color: Color = played ? .accentColor : Color.secondary.opacity(0.35)
            context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
        }

        // 播放头
        var head = Path()
        head.move(to: CGPoint(x: playedWidth, y: 0))
        head.addLine(to: CGPoint(x: playedWidth, y: size.height))
        context.stroke(head, with: .color(.accentColor), lineWidth: 1.5)
    }

    private func timeText(_ t: TimeInterval) -> String {
        let total = max(0, Int(t.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
