import SwiftUI

/// 睡眠分期曲线：连续曲线按睡眠阶段着色，鼾声/梦话/呼吸暂停以彩色圆点标在曲线上；
/// 点击圆点可查看事件详情与录音。
struct HypnogramChart: View {
    let epochs: [SleepEpoch]
    var events: [AudioEvent] = []

    @State private var selectedEvent: AudioEvent?

    // 内边距（左侧留一点、底部留时间刻度）
    private let leftInset: CGFloat = 2
    private let rightInset: CGFloat = 2
    private let topInset: CGFloat = 12
    private let bottomInset: CGFloat = 24

    // MARK: - 数据

    private var startTime: Date { epochs.first?.start ?? Date() }

    private var totalSpan: TimeInterval {
        guard let first = epochs.first, let last = epochs.last else { return 0 }
        return max(1, last.end.timeIntervalSince(first.start))
    }

    /// 归一化活动量的基准（取 90 分位，避免个别大动作把曲线压扁）
    private var activityScale: Double {
        let sorted = epochs.map(\.activity).sorted()
        guard !sorted.isEmpty else { return 0.001 }
        let index = min(sorted.count - 1, Int(Double(sorted.count) * 0.9))
        return max(sorted[index], 0.001)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("睡眠分期")
                .font(.headline)

            if epochs.count < 2 {
                Text("数据不足")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                GeometryReader { geo in
                    Canvas { context, size in
                        drawCurve(context: context, size: size)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onEnded { value in
                            handleTap(x: value.location.x, width: geo.size.width)
                        }
                    )
                }
                .frame(height: 190)

                legend
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .sheet(item: $selectedEvent) { event in
            EventDetailView(event: event)
        }
    }

    // MARK: - 绘制

    private func drawCurve(context: GraphicsContext, size: CGSize) {
        let plotRect = CGRect(
            x: leftInset,
            y: topInset,
            width: max(1, size.width - leftInset - rightInset),
            height: max(1, size.height - topInset - bottomInset)
        )

        let scale = activityScale
        func x(_ date: Date) -> CGFloat {
            let ratio = date.timeIntervalSince(startTime) / totalSpan
            return plotRect.minX + CGFloat(min(max(ratio, 0), 1)) * plotRect.width
        }
        func yValue(_ epoch: SleepEpoch) -> CGFloat {
            let activityNorm = min(max(epoch.activity / scale, 0), 1)
            let stageNorm = Double(epoch.stage.rank) / 3.0
            let blended = 0.7 * activityNorm + 0.3 * stageNorm
            return plotRect.maxY - CGFloat(blended) * plotRect.height
        }

        // 1) 连续曲线：按相同阶段分组，减少绘制次数
        var runStart = 0
        for i in 1...epochs.count {
            let isEnd = (i == epochs.count)
            if isEnd || epochs[i].stage != epochs[runStart].stage {
                var path = Path()
                var firstPoint = true
                var j = runStart
                while j < i {
                    let point = CGPoint(x: x(epochs[j].start), y: yValue(epochs[j]))
                    if firstPoint {
                        path.move(to: point)
                        firstPoint = false
                    } else {
                        path.addLine(to: point)
                    }
                    j += 1
                }
                // 与下一段衔接，保证曲线不断开
                if i < epochs.count {
                    path.addLine(to: CGPoint(x: x(epochs[i].start), y: yValue(epochs[i])))
                }
                context.stroke(
                    path,
                    with: .color(Color(hex: epochs[runStart].stage.colorHex)),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
                runStart = i
            }
        }

        // 2) 声音事件圆点（鼾声/梦话/呼吸暂停）
        for event in events {
            let point = CGPoint(x: x(event.start), y: interpolatedY(at: event.start, yValue: yValue))
            let dot = Path(ellipseIn: CGRect(x: point.x - 3.6, y: point.y - 3.6, width: 7.2, height: 7.2))
            context.fill(dot, with: .color(dotColor(event.kind)))
            context.stroke(dot, with: .color(.white.opacity(0.9)), lineWidth: 1.1)
        }

        // 3) 时间刻度
        drawTimeMarks(context: context, plotRect: plotRect)
    }

    /// 按时间插值出曲线上的 y 坐标（事件圆点落在曲线对应位置）
    private func interpolatedY(at date: Date, yValue: (SleepEpoch) -> CGFloat) -> CGFloat {
        guard !epochs.isEmpty else { return 0 }
        var index = 0
        while index < epochs.count - 1 && epochs[index].end <= date {
            index += 1
        }
        let current = epochs[index]
        guard index > 0 else { return yValue(current) }
        let previous = epochs[index - 1]
        let t0 = previous.start.timeIntervalSince1970
        let t1 = current.start.timeIntervalSince1970
        guard t1 > t0 else { return yValue(current) }
        let ratio = min(max((date.timeIntervalSince1970 - t0) / (t1 - t0), 0), 1)
        return yValue(previous) + CGFloat(ratio) * (yValue(current) - yValue(previous))
    }

    private func drawTimeMarks(context: GraphicsContext, plotRect: CGRect) {
        let tickCount = 5
        for i in 0..<tickCount {
            let ratio = Double(i) / Double(tickCount - 1)
            let date = startTime.addingTimeInterval(totalSpan * ratio)
            let xPos = plotRect.minX + CGFloat(ratio) * plotRect.width
            let resolved = context.resolve(
                Text(date.timeString).font(.system(size: 9)).foregroundColor(.secondary)
            )
            let textSize = resolved.measure(in: CGSize(width: 120, height: 20))
            let xOffset = min(max(xPos - textSize.width / 2, 0), plotRect.maxX - textSize.width)
            context.draw(resolved, at: CGPoint(x: xOffset, y: plotRect.maxY + 8), anchor: .topLeading)
        }
    }

    // MARK: - 交互

    private func handleTap(x locationX: CGFloat, width: CGFloat) {
        guard !events.isEmpty else { return }
        let plotWidth = max(1, width - leftInset - rightInset)
        let ratio = min(max((locationX - leftInset) / plotWidth, 0), 1)
        let tappedTime = startTime.addingTimeInterval(totalSpan * ratio)
        let nearest = events.min { a, b in
            abs(a.start.timeIntervalSince(tappedTime)) < abs(b.start.timeIntervalSince(tappedTime))
        }
        if let nearest, abs(nearest.start.timeIntervalSince(tappedTime)) <= 180 {
            selectedEvent = nearest
        }
    }

    // MARK: - 样式

    private func dotColor(_ kind: AudioEventKind) -> Color {
        switch kind {
        case .snore: return Color(hex: "#00BCD4")
        case .talk: return Color(hex: "#FF4081")
        case .apnea: return Color(hex: "#FF5252")
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ForEach([SleepStage.deep, .light, .rem, .awake], id: \.self) { stage in
                    HStack(spacing: 3) {
                        Capsule().fill(Color(hex: stage.colorHex)).frame(width: 14, height: 3)
                        Text(stage.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 10) {
                legendDot(.snore)
                legendDot(.talk)
                legendDot(.apnea)
                Spacer()
                Text("点击圆点看详情")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func legendDot(_ kind: AudioEventKind) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(dotColor(kind))
                .frame(width: 7, height: 7)
            Text(kind.displayName)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

/// 事件详情：时长、开始/结束时间，可回放录音片段（含音纹进度条）。
private struct EventDetailView: View {
    let event: AudioEvent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("类型", value: event.kind.displayName)
                LabeledContent("开始时间", value: event.start.timeString)
                LabeledContent("结束时间", value: event.start.addingTimeInterval(event.duration).timeString)
                LabeledContent("持续时长", value: event.duration.formattedDuration)
                if let url = event.recordingURL {
                    Section("录音回放") {
                        WaveformPlayerView(url: url)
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
