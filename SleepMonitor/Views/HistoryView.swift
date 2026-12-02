import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: SleepSessionStore

    var body: some View {
        NavigationStack {
            Group {
                if store.sessions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text("暂无历史记录")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    List {
                        ForEach(store.sessions) { session in
                            NavigationLink {
                                SessionDetailView(session: session)
                            } label: {
                                HistoryRow(session: session)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("历史记录")
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            store.remove(store.sessions[index])
        }
    }
}

private struct HistoryRow: View {
    let session: SleepSession

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.startDate.shortDateString)
                    .font(.headline)
                Text("\(session.startDate.timeString) — \(session.endDate.timeString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if let score = session.qualityScore {
                    Text("\(score) 分")
                        .font(.headline)
                        .foregroundStyle(scoreColor(score))
                }
                Text(session.totalSleep.formattedDuration)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func scoreColor(_ score: Int) -> Color {
        switch score {
        case 80...100: return .green
        case 60..<80: return .orange
        default: return .red
        }
    }
}
