import SwiftUI

extension TimeInterval {
    /// 将秒数格式化为 "hh:mm:ss"。
    var formattedTime: String {
        let total = Int(self)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    /// 将秒数格式化为人类可读的时长，如 "7小时32分"。
    var formattedDuration: String {
        let total = Int(self)
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return "\(h)小时\(m)分" }
        if m > 0 { return "\(m)分钟" }
        return "\(total % 60)秒"
    }
}

extension Color {
    /// 通过十六进制字符串（如 "#64B5F6"）创建颜色。
    init(hex: String) {
        var value: UInt64 = 0
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        default:
            r = 0.5; g = 0.5; b = 0.5
        }
        self.init(red: r, green: g, blue: b)
    }
}

extension Date {
    /// 简短时间显示，如 "23:15"。
    var timeString: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: self)
    }

    /// 简短日期显示，如 "11月30日"。
    var shortDateString: String {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f.string(from: self)
    }
}

extension AudioEventKind {
    /// 声音事件的统一标识色（曲线圆点 / 图例 / 列表共用）。
    /// 三种颜色彼此拉开：青（鼾声）/ 紫（梦话）/ 红（呼吸暂停）。
    var markerColor: Color {
        switch self {
        case .snore: return Color(hex: "#00B8D4")
        case .talk: return Color(hex: "#8E24AA")
        case .apnea: return Color(hex: "#E53935")
        }
    }
}
