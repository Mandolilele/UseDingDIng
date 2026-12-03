import Foundation

/// 一次打卡的完整记录。
struct ClockRecord: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case morning, evening, manual

        var display: String {
            switch self {
            case .morning: return "上班"
            case .evening: return "下班"
            case .manual: return "手动"
            }
        }
    }

    enum TransportEnum: String, Codable {
        case wifi, usb, none

        var display: String {
            switch self {
            case .wifi: return "WiFi"
            case .usb: return "USB"
            case .none: return "-"
            }
        }
    }

    var id: UUID = UUID()
    /// yyyy-MM-dd（北京时间）
    var date: String
    var kind: Kind
    var startedAt: Date
    var finishedAt: Date?
    var success: Bool
    var deviceId: String = ""
    var transport: TransportEnum = .none
    var ocrText: String = ""
    var screenshotPath: String?
    var errorMessage: String?
    /// 演练模式（未真正操作手机）
    var dryRun: Bool = false

    var durationText: String {
        guard let finishedAt else { return "-" }
        let seconds = Int(finishedAt.timeIntervalSince(startedAt))
        return String(format: "%d分%02d秒", seconds / 60, seconds % 60)
    }
}
