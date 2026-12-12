import SwiftUI
import Charts

/// 睡眠分期图（hypnogram）：横轴为时间，纵轴为睡眠阶段；
/// 叠加鼾声/呼吸暂停事件标记，点击曲线上的标记可查看事件时长与时间。
struct HypnogramChart: View {
    let epochs: [SleepEpoch]
    var events: [AudioEvent] = []

    @State private var selectedEvent: AudioEvent?

    /// 曲线上只标注鼾声与呼吸暂停（梦话保留在事件列表中）
    private var markerEvents: [AudioEvent] {
        events.filter { $0.kind == .snore || $0.kind == .apnea }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("睡眠分期")
                .font(.headline)
            if epochs.isEmpty {
                Text("无数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart {
                    ForEach(epochs) { epoch in
                        BarMark(
                            xStart: .value("开始", epoch.start),
                            xEnd: .value("结束", epoch.end),
                            y: .value("阶段", epoch.stage.rank)
                        )
                        .foregroundStyle(Color(hex: epoch.stage.colorHex))
                    }
                    ForEach(markerEvents) { event in
                        RuleMark(x: .value("事件", event.start))
                            .foregroundStyle(markerColor(event.kind).opacity(0.65))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [0, 1, 2, 3]) { value in
                        AxisValueLabel {
                            if let rank = value.as(Int.self) {
                                Text(SleepStage.stage(forRank: rank).displayName)
                            }
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                handleTap(at: location, proxy: proxy, geo: geo)
                            }
                    }
                }
                .frame(height: 180)

                legend
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .sheet(item: $selectedEvent) { event in
            EventDetailView(event: event)
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(color: .blue, text: "鼾声")
            legendItem(color: .orange, text: "呼吸暂停")
            Spacer()
            Text("点击标记看详情")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func legendItem(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Rectangle()
                .fill(color.opacity(0.7))
                .frame(width: 12, height: 2)
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func handleTap(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy) {
        guard !markerEvents.isEmpty else { return }
        let plotFrame = proxy.plotAreaFrame
        let origin = geo[plotFrame].origin
        let x = location.x - origin.x
        guard let date = proxy.value(atX: x, as: Date.self) else { return }
        // 找距离点击位置最近的事件（3 分钟内视为命中）
        let nearest = markerEvents.min { a, b in
            abs(a.start.timeIntervalSince(date)) < abs(b.start.timeIntervalSince(date))
        }
        if let nearest, abs(nearest.start.timeIntervalSince(date)) <= 180 {
            selectedEvent = nearest
        }
    }

    private func markerColor(_ kind: AudioEventKind) -> Color {
        kind == .apnea ? .orange : .blue
    }
}

/// 事件详情：时长、开始/结束时间，可回放录音片段。
private struct EventDetailView: View {
    let event: AudioEvent
    @Environment(\.dismiss) private var dismiss
    @StateObject private var player = AudioPlaybackController()

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("类型", value: event.kind.displayName)
                LabeledContent("开始时间", value: event.start.timeString)
                LabeledContent("结束时间", value: event.start.addingTimeInterval(event.duration).timeString)
                LabeledContent("持续时长", value: event.duration.formattedDuration)
                if let url = event.recordingURL {
                    Button {
                        player.toggle(url: url)
                    } label: {
                        Label(player.currentURL == url && player.isPlaying ? "停止播放" : "播放录音",
                              systemImage: player.currentURL == url && player.isPlaying ? "stop.circle" : "play.circle")
                    }
                }
            }
            .navigationTitle("事件详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
