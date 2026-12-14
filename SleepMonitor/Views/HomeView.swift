import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: SleepSessionStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm = MonitoringViewModel()
    @State private var showMonitoring = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let error = vm.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if let draft = vm.pendingDraft {
                        draftCard(draft)
                    }

                    startButton

                    if let latest = store.sessions.first {
                        NavigationLink {
                            SessionDetailView(session: latest)
                        } label: {
                            LatestSummaryCard(session: latest)
                        }
                        .buttonStyle(.plain)
                    } else {
                        EmptyStateView()
                    }
                }
                .padding()
            }
            .navigationTitle("睡眠监测")
            .sheet(isPresented: $showMonitoring) {
                MonitoringView(vm: vm)
            }
            .onChange(of: scenePhase) { phase in
                // 进入后台时立即落盘一次监测草稿，尽量少丢数据
                if phase == .background {
                    vm.persistDraft()
                }
            }
        }
    }

    /// 发现上次未结束的监测（App 被系统终止），提供恢复或结束
    private func draftCard(_ draft: MonitoringDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("发现未结束的睡眠监测", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)

            Text("开始于 \(draft.sessionStart.shortDateString) \(draft.sessionStart.timeString)，已保存约 \(max(1, draft.epochs.count / 2)) 分钟数据。")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("恢复并继续监测") {
                    vm.resumeDraft()
                    showMonitoring = true
                }
                .buttonStyle(.borderedProminent)

                Button("结束并生成报告") {
                    vm.finalizeDraft()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }

    private var startButton: some View {
        Button {
            vm.startMonitoring()
            showMonitoring = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 44))
                Text("开始监测")
                    .font(.title2.bold())
                Text("请将手机放在枕边，并保持充电")
                    .font(.footnote)
                    .opacity(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .background(
                LinearGradient(colors: [Color(hex: "#4F46E5"), Color(hex: "#7C3AED")],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 20)
            )
            .foregroundStyle(.white)
        }
    }
}

private struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bed.double")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("还没有睡眠记录")
                .font(.headline)
            Text("点击上方按钮开始你的第一次监测")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct LatestSummaryCard: View {
    let session: SleepSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("最近一晚")
                    .font(.headline)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if let score = session.qualityScore {
                    VStack {
                        Text("\(score)")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Text("质量分")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Label(session.totalSleep.formattedDuration, systemImage: "moon.fill")
                    Label("效率 \(Int(session.sleepEfficiency * 100))%", systemImage: "gauge.with.dots.needle.50percent")
                    Label("\(session.apneaEventCount) 次呼吸暂停提醒", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(session.apneaEventCount > 0 ? .orange : .secondary)
                }
                .font(.subheadline)
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
