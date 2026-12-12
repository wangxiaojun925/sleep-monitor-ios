import SwiftUI

/// 单晚睡眠报告详情。
struct SessionDetailView: View {
    let session: SleepSession

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                scoreHeader
                statsGrid
                HypnogramChart(epochs: session.epochs, events: session.audioEvents)
                stageBreakdown
                AudioEventsSection(events: session.audioEvents)
            }
            .padding()
        }
        .navigationTitle("\(session.startDate.shortDateString) 睡眠报告")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var scoreHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(session.startDate.timeString) — \(session.endDate.timeString)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(session.totalSleep.formattedDuration)
                    .font(.title.bold())
                Text("在床上 \(session.timeInBed.formattedDuration)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let score = session.qualityScore {
                ZStack {
                    Circle()
                        .stroke(Color(hex: scoreColor(score)).opacity(0.25), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: Double(score) / 100)
                        .stroke(Color(hex: scoreColor(score)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack {
                        Text("\(score)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        Text("分")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 88, height: 88)
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var statsGrid: some View {
        let durations = session.stageDurations
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            statCell(title: "深睡", value: durations[.deep, default: 0].formattedDuration, color: "#1565C0")
            statCell(title: "浅睡", value: durations[.light, default: 0].formattedDuration, color: "#64B5F6")
            statCell(title: "REM", value: durations[.rem, default: 0].formattedDuration, color: "#BA68C8")
            statCell(title: "清醒", value: durations[.awake, default: 0].formattedDuration, color: "#FFB74D")
            statCell(title: "睡眠效率", value: "\(Int(session.sleepEfficiency * 100))%", color: "#43A047")
            statCell(title: "夜间觉醒", value: "\(session.awakenings) 次", color: "#FB8C00")
        }
    }

    private var stageBreakdown: some View {
        let total = session.totalSleep
        let durations = session.stageDurations
        return VStack(alignment: .leading, spacing: 10) {
            Text("阶段占比")
                .font(.headline)
            ForEach([SleepStage.deep, .light, .rem], id: \.self) { stage in
                let value = durations[stage, default: 0]
                let ratio = total > 0 ? value / total : 0
                HStack {
                    Text(stage.displayName)
                        .font(.subheadline)
                        .frame(width: 44, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(uiColor: .tertiarySystemFill))
                            Capsule()
                                .fill(Color(hex: stage.colorHex))
                                .frame(width: max(0, geo.size.width * ratio))
                        }
                    }
                    .frame(height: 12)
                    Text("\(Int(ratio * 100))%")
                        .font(.caption)
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func statCell(title: String, value: String, color: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.bold())
                .foregroundStyle(Color(hex: color))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func scoreColor(_ score: Int) -> String {
        switch score {
        case 80...100: return "#43A047"
        case 60..<80: return "#FBC02D"
        default: return "#E53935"
        }
    }
}
