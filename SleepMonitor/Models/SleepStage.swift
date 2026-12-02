import Foundation

/// 睡眠阶段。
enum SleepStage: String, Codable, CaseIterable, Identifiable {
    case awake
    case rem
    case light
    case deep
    case unknown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .awake: return "清醒"
        case .rem: return "REM"
        case .light: return "浅睡"
        case .deep: return "深睡"
        case .unknown: return "未知"
        }
    }

    /// 图表用的十六进制颜色。
    var colorHex: String {
        switch self {
        case .awake: return "#FFB74D"
        case .rem: return "#BA68C8"
        case .light: return "#64B5F6"
        case .deep: return "#1565C0"
        case .unknown: return "#BDBDBD"
        }
    }

    /// 睡眠分期图（hypnogram）中的纵轴排名：清醒在上、深睡在下。
    var rank: Int {
        switch self {
        case .awake: return 3
        case .rem: return 2
        case .light: return 1
        case .deep: return 0
        case .unknown: return 4
        }
    }

    static func stage(forRank rank: Int) -> SleepStage {
        switch rank {
        case 3: return .awake
        case 2: return .rem
        case 1: return .light
        case 0: return .deep
        default: return .unknown
        }
    }
}
