import Foundation

/// 声音事件类型：鼾声、梦话、疑似呼吸暂停。
enum AudioEventKind: String, Codable, CaseIterable, Identifiable {
    case snore
    case talk
    case apnea

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .snore: return "鼾声"
        case .talk: return "梦话"
        case .apnea: return "呼吸暂停"
        }
    }

    var systemImage: String {
        switch self {
        case .snore: return "waveform"
        case .talk: return "quote.bubble"
        case .apnea: return "exclamationmark.triangle"
        }
    }
}

/// 一段被检测到的声音事件。录音片段可选（呼吸暂停事件通常无片段）。
struct AudioEvent: Codable, Identifiable {
    let id: UUID
    let kind: AudioEventKind
    let start: Date
    let duration: TimeInterval
    /// 该事件对应的录音片段路径（若有）。
    let recordingURL: URL?
    /// 峰值响度（0~1，保留字段）。
    let peakLevel: Double
    /// 判定置信度（0~1）。
    let confidence: Double

    init(id: UUID = UUID(), kind: AudioEventKind, start: Date, duration: TimeInterval, recordingURL: URL?, peakLevel: Double, confidence: Double) {
        self.id = id
        self.kind = kind
        self.start = start
        self.duration = duration
        self.recordingURL = recordingURL
        self.peakLevel = peakLevel
        self.confidence = confidence
    }
}
