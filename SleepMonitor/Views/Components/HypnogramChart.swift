import SwiftUI

/// 睡眠分期曲线：连续曲线按睡眠阶段着色，鼾声/梦话/呼吸暂停以彩色圆点标在曲线上。
struct HypnogramChart: View {
    let epochs: [SleepEpoch]
    var events: [AudioEvent] = []

    /// 当前在曲线上显示的声音类别（点下方标签开关）
    @State private var visibleKinds: Set<AudioEventKind> = []

    @Environment(\.colorScheme) private var colorScheme

    // 内边距（左侧留一点、底部留时间刻度）
    private let leftInset: CGFloat = 2
    private let rightInset: CGFloat = 2
    private let topInset: CGFloat = 14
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

    // MARK: - 视图

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("睡眠分期")
                    .font(.headline)
                Spacer()
                Text("整晚波动曲线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if epochs.count < 2 {
                Text("数据不足")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Canvas { context, size in
                    drawCurve(context: context, size: size)
                }
                .frame(height: 190)

                legend
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.65), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.08), radius: 14, x: 0, y: 8)
    }

    /// 卡片底色：淡蓝紫渐变（深色模式下为深蓝紫）
    private var cardBackground: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(hex: "#141B30"), Color(hex: "#1B1D3B")]
                : [Color(hex: "#F1F6FF"), Color(hex: "#F8F2FF")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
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

        // 0) 淡网格线
        for i in 1...3 {
            let y = plotRect.minY + plotRect.height * CGFloat(i) / 4.0
            var grid = Path()
            grid.move(to: CGPoint(x: plotRect.minX, y: y))
            grid.addLine(to: CGPoint(x: plotRect.maxX, y: y))
            context.stroke(
                grid,
                with: .color(Color.primary.opacity(0.06)),
                style: StrokeStyle(lineWidth: 0.6, dash: [3, 5])
            )
        }

        // 1) 曲线下方的渐隐填充，让曲线更有层次
        if let first = epochs.first, let last = epochs.last {
            var area = Path()
            area.move(to: CGPoint(x: x(first.start), y: plotRect.maxY))
            for epoch in epochs {
                area.addLine(to: CGPoint(x: x(epoch.start), y: yValue(epoch)))
            }
            area.addLine(to: CGPoint(x: x(last.start), y: plotRect.maxY))
            area.closeSubpath()
            context.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(hex: "#6366F1").opacity(colorScheme == .dark ? 0.28 : 0.16),
                        Color(hex: "#6366F1").opacity(0.0)
                    ]),
                    startPoint: CGPoint(x: plotRect.midX, y: plotRect.minY),
                    endPoint: CGPoint(x: plotRect.midX, y: plotRect.maxY)
                )
            )
        }

        // 2) 连续曲线：按相同阶段分组，颜色区分 + 淡淡的发光底层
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
                let color = Color(hex: epochs[runStart].stage.colorHex)
                context.stroke(
                    path,
                    with: .color(color.opacity(0.18)),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
                )
                runStart = i
            }
        }

        // 3) 声音事件圆点（只画当前选中显示的类别）
        for event in events where visibleKinds.contains(event.kind) {
            let point = CGPoint(x: x(event.start), y: interpolatedY(at: event.start, yValue: yValue))
            let radius: CGFloat = 4.2
            let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                                             width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(event.kind.markerColor))
            context.stroke(
                dot,
                with: .color(colorScheme == .dark ? Color(hex: "#141B30") : .white),
                lineWidth: 1.4
            )
        }

        // 4) 时间刻度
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

    // MARK: - 图例

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ForEach([SleepStage.deep, .light, .rem, .awake], id: \.self) { stage in
                    HStack(spacing: 4) {
                        Capsule()
                            .fill(Color(hex: stage.colorHex))
                            .frame(width: 14, height: 3)
                        Text(stage.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            HStack(spacing: 8) {
                ForEach(AudioEventKind.allCases) { kind in
                    soundToggle(kind)
                }
                Spacer()
                Text("点标签显示/隐藏")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 声音类别开关：点一下显示该类圆点，再点一下隐藏
    private func soundToggle(_ kind: AudioEventKind) -> some View {
        let isOn = visibleKinds.contains(kind)
        let color = kind.markerColor
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                if isOn {
                    visibleKinds.remove(kind)
                } else {
                    visibleKinds.insert(kind)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .opacity(isOn ? 1 : 0.4)
                Text(kind.displayName)
                    .font(.caption2)
                    .foregroundStyle(isOn ? color : Color.secondary)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 10))
                    .foregroundStyle(isOn ? color : Color.secondary.opacity(0.45))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(isOn ? color.opacity(0.16) : Color.primary.opacity(0.05)))
            .overlay(Capsule().stroke(isOn ? color.opacity(0.45) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
