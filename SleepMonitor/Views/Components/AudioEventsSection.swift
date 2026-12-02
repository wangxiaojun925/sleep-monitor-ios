import SwiftUI

/// 声音事件列表（鼾声/梦话/呼吸暂停），支持回放录音片段。
struct AudioEventsSection: View {
    let events: [AudioEvent]
    @StateObject private var player = AudioPlaybackController()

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
                    HStack(spacing: 12) {
                        Image(systemName: event.kind.systemImage)
                            .foregroundStyle(kindColor(event.kind))
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.kind.displayName)
                                .font(.subheadline.bold())
                            Text("\(event.start.timeString) · 持续 \(Int(event.duration)) 秒")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let url = event.recordingURL {
                            Button {
                                player.toggle(url: url)
                            } label: {
                                Image(systemName: player.currentURL == url && player.isPlaying
                                      ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.title2)
                            }
                        }
                    }
                    .padding(.vertical, 6)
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
    }

    private func kindColor(_ kind: AudioEventKind) -> Color {
        switch kind {
        case .snore: return .blue
        case .talk: return .purple
        case .apnea: return .orange
        }
    }
}
