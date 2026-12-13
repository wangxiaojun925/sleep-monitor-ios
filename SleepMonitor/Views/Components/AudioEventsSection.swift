import SwiftUI

/// 声音事件列表（鼾声/梦话/呼吸暂停）：播放按钮常显，点一下直接播放。
struct AudioEventsSection: View {
    let events: [AudioEvent]
    @StateObject private var player = AudioPlaybackController()
    /// 当前展开波形面板的事件（播放时自动展开）
    @State private var expandedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("声音事件")
                .font(.headline)

            if events.isEmpty {
                Text("本晚未检测到明显声音事件")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Button {
                                toggleExpanded(event: event)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: event.kind.systemImage)
                                        .foregroundStyle(kindColor(event.kind))
                                        .frame(width: 28)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.kind.displayName)
                                            .font(.subheadline.bold())
                                        Text("\(event.start.timeString) · 持续 \(event.duration.formattedDuration)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            // 播放按钮常显：点一下直接播放/暂停
                            if let url = event.recordingURL {
                                Button {
                                    togglePlayback(event: event, url: url)
                                } label: {
                                    Image(systemName: isPlaying(event) ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(isPlaying(event) ? Color.accentColor : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if expandedID == event.id, let url = event.recordingURL {
                            WaveformPlayerContent(player: player, url: url, showsPlayButton: false)
                                .padding(.leading, 40)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if events.contains(where: { $0.kind == .apnea }) {
                Text("呼吸暂停仅为筛查式提醒，不能作为医学诊断依据。若频繁出现，请咨询医生。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .onDisappear { player.stop() }
    }

    // MARK: - 播放

    private func isPlaying(_ event: AudioEvent) -> Bool {
        guard let url = event.recordingURL else { return false }
        return player.currentURL == url && player.isPlaying
    }

    private func togglePlayback(event: AudioEvent, url: URL) {
        if player.currentURL == url {
            if player.isPlaying {
                player.pause()
            } else {
                player.play()
            }
        } else {
            player.load(url: url)
            player.play()
        }
        // 播放时自动展开该事件的波形面板
        withAnimation(.easeInOut(duration: 0.2)) {
            expandedID = event.id
        }
    }

    private func toggleExpanded(event: AudioEvent) {
        guard let url = event.recordingURL else { return }
        let willExpand = (expandedID != event.id)
        if willExpand {
            player.load(url: url)   // 预载波形（不自动播放）
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            expandedID = willExpand ? event.id : nil
        }
    }

    private func kindColor(_ kind: AudioEventKind) -> Color {
        switch kind {
        case .snore: return .blue
        case .talk: return .purple
        case .apnea: return .orange
        }
    }
}
