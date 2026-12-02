import SwiftUI
import AVFoundation

struct SettingsView: View {
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("权限") {
                    LabeledContent("麦克风", value: micStatusText)
                    LabeledContent("运动传感器", value: "需首次监测时授权")
                }

                Section("录音管理") {
                    LabeledContent("录音保留时长", value: "7 天")
                    Text("鼾声、梦话等录音片段仅保存在本机，超过 7 天自动删除。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("立即清理所有录音", role: .destructive) {
                        showClearConfirm = true
                    }
                }

                Section("关于与免责声明") {
                    Text("本应用为消费级睡眠辅助工具，仅用于参考，不用于任何医疗诊断。睡眠分期基于手机运动传感器估算；呼吸暂停提示仅为筛查式提醒，不能替代医院多导睡眠图（PSG）诊断。如有睡眠健康疑虑，请咨询专业医生。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .confirmationDialog("确认删除所有录音片段？此操作不可恢复。", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    RecordingManager(directory: StoragePaths.recordingsDirectory).removeAll()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private var micStatusText: String {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return "已授权"
        case .denied: return "已拒绝"
        case .undetermined: return "未请求"
        @unknown default: return "未知"
        }
    }
}
