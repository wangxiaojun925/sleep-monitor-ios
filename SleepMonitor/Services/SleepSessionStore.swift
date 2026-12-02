import Foundation
import Combine

/// 睡眠会话的本地持久化（JSON），并提供全局单例供各视图共享。
final class SleepSessionStore: ObservableObject {
    static let shared = SleepSessionStore()

    @Published var sessions: [SleepSession] = []

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        fileURL = StoragePaths.documentsDirectory.appendingPathComponent("sleep_sessions.json")
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        load()
    }

    func add(_ session: SleepSession) {
        sessions.insert(session, at: 0)
        persist()
    }

    func remove(_ session: SleepSession) {
        sessions.removeAll { $0.id == session.id }
        // 同时删除该会话关联的录音片段。
        for event in session.audioEvents {
            if let url = event.recordingURL {
                try? FileManager.default.removeItem(at: url)
            }
        }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? decoder.decode([SleepSession].self, from: data) else { return }
        sessions = list
    }

    private func persist() {
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
