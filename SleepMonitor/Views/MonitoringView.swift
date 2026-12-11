import SwiftUI

struct MonitoringView: View {
    @ObservedObject var vm: MonitoringViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 24) {
            if let error = vm.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding()
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }

            if vm.audioInterrupted {
                Text("音频被系统中断（来电/闹钟等），正在等待自动恢复…")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding()
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }

            Text("正在监测")
                .font(.title3.bold())

            Text(vm.elapsed.formattedTime)
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .monospacedDigit()

            HStack(spacing: 28) {
                LevelMeter(label: "体动", value: vm.currentActivity, tint: .blue)
                LevelMeter(label: "声音", value: min(vm.currentAudioLevel * 8, 1.0), tint: .purple)
            }

            Text("已记录 \(vm.audioEvents.count) 个声音事件")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                vm.stopMonitoring()
                dismiss()
            } label: {
                Text("结束并生成报告")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
        .interactiveDismissDisabled()
    }
}

struct LevelMeter: View {
    let label: String
    let value: Double
    let tint: Color

    var body: some View {
        VStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(Color(uiColor: .tertiarySystemFill))
                    .frame(width: 44, height: 120)
                Capsule()
                    .fill(tint.gradient)
                    .frame(width: 44, height: max(8, 120 * value))
                    .animation(.easeOut(duration: 0.2), value: value)
            }
        }
    }
}
