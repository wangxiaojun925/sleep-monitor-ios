import Foundation

/// 监测进行中的草稿：定期落盘，防止 App 被系统终止（后台内存回收等）后数据丢失。
struct MonitoringDraft: Codable {
    var sessionStart: Date
    var epochs: [SleepEpoch]
    var events: [AudioEvent]
    var lastUpdate: Date
}

/// 监测草稿的本地读写。
final class MonitoringDraftStore {
    private let url: URL

    init() {
        url = StoragePaths.documentsDirectory.appendingPathComponent("monitoring_draft.json")
    }

    func save(_ draft: MonitoringDraft) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(draft) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func load() -> MonitoringDraft? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MonitoringDraft.self, from: data)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
