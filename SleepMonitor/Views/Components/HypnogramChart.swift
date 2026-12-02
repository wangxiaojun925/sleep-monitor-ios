import SwiftUI
import Charts

/// 睡眠分期图（hypnogram）：横轴为时间，纵轴为睡眠阶段。
struct HypnogramChart: View {
    let epochs: [SleepEpoch]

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
                Chart(epochs) { epoch in
                    BarMark(
                        xStart: .value("开始", epoch.start),
                        xEnd: .value("结束", epoch.end),
                        y: .value("阶段", epoch.stage.rank)
                    )
                    .foregroundStyle(Color(hex: epoch.stage.colorHex))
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
                .frame(height: 180)
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
