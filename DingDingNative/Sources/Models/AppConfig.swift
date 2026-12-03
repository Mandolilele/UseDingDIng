import Foundation
import Combine

// MARK: - 解码辅助

private func decodeOr<K: CodingKey, T: Decodable>(
    _ container: KeyedDecodingContainer<K>,
    _ key: K,
    _ fallback: T
) -> T {
    if let value = try? container.decodeIfPresent(T.self, forKey: key) {
        return value
    }
    return fallback
}

// MARK: - 子配置

struct TapStep: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var enabled: Bool = true
    var x: Int = 0
    var y: Int = 0
    var jitter: Int = 10
    var waitSeconds: Double = 15

    enum CodingKeys: String, CodingKey { case id, enabled, x, y, jitter, waitSeconds }

    init(x: Int, y: Int, jitter: Int = 10, waitSeconds: Double = 15) {
        self.x = x
        self.y = y
        self.jitter = jitter
        self.waitSeconds = waitSeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = decodeOr(c, .id, UUID())
        enabled = decodeOr(c, .enabled, true)
        x = decodeOr(c, .x, 0)
        y = decodeOr(c, .y, 0)
        jitter = decodeOr(c, .jitter, 10)
        waitSeconds = decodeOr(c, .waitSeconds, 15)
    }
}

struct ScheduleConfig: Codable, Equatable {
    var morningTime: String = "08:10"
    var morningJitterMinutes: Int = 5
    var eveningTime: String = "17:40"
    var eveningJitterMinutes: Int = 5
    var useWorkday: Bool = true
    var skipDates: [String] = []

    enum CodingKeys: String, CodingKey {
        case morningTime, morningJitterMinutes, eveningTime, eveningJitterMinutes, useWorkday, skipDates
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        morningTime = decodeOr(c, .morningTime, "08:10")
        morningJitterMinutes = decodeOr(c, .morningJitterMinutes, 5)
        eveningTime = decodeOr(c, .eveningTime, "17:40")
        eveningJitterMinutes = decodeOr(c, .eveningJitterMinutes, 5)
        useWorkday = decodeOr(c, .useWorkday, true)
        skipDates = decodeOr(c, .skipDates, [])
    }
}

struct DeviceConfig: Codable, Equatable {
    var wifiHost: String = "10.0.0.156"
    var wifiPort: Int = 5555
    var adbPath: String = "auto"

    enum CodingKeys: String, CodingKey { case wifiHost, wifiPort, adbPath }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wifiHost = decodeOr(c, .wifiHost, "10.0.0.156")
        wifiPort = decodeOr(c, .wifiPort, 5555)
        adbPath = decodeOr(c, .adbPath, "auto")
    }

    var wifiAddress: String { "\(wifiHost):\(wifiPort)" }
}

struct FlowConfig: Codable, Equatable {
    var packageName: String = "com.alibaba.android.rimet"
    var unlockSwipe: [Int] = [500, 1500, 500, 500]
    var steps: [TapStep] = [
        TapStep(x: 550, y: 2206, jitter: 10, waitSeconds: 5),
        TapStep(x: 143, y: 898, jitter: 10, waitSeconds: 15),
        TapStep(x: 559, y: 1387, jitter: 180, waitSeconds: 15)
    ]
    var postStepWaitSeconds: Double = 8
    var verifyRetries: Int = 3
    var successKeywords: [String] = ["打卡成功", "成功", "功"]
    var turnOffScreenAfterRun: Bool = true
    var dryRun: Bool = false

    enum CodingKeys: String, CodingKey {
        case packageName, unlockSwipe, steps, postStepWaitSeconds
        case verifyRetries, successKeywords, turnOffScreenAfterRun, dryRun
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        packageName = decodeOr(c, .packageName, "com.alibaba.android.rimet")
        unlockSwipe = decodeOr(c, .unlockSwipe, [500, 1500, 500, 500])
        steps = decodeOr(c, .steps, FlowConfig().steps)
        postStepWaitSeconds = decodeOr(c, .postStepWaitSeconds, 8)
        verifyRetries = decodeOr(c, .verifyRetries, 3)
        successKeywords = decodeOr(c, .successKeywords, ["打卡成功", "成功", "功"])
        turnOffScreenAfterRun = decodeOr(c, .turnOffScreenAfterRun, true)
        dryRun = decodeOr(c, .dryRun, false)
    }
}

struct NotifyConfig: Codable, Equatable {
    var enabled: Bool = true
    var title: String = "考勤提醒"
    var successText: String = "今天的已完成"
    var failureText: String = "需要你检查一下设备"
    var showScreenshotInNotification: Bool = false

    enum CodingKeys: String, CodingKey { case enabled, title, successText, failureText, showScreenshotInNotification }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = decodeOr(c, .enabled, true)
        title = decodeOr(c, .title, "考勤提醒")
        successText = decodeOr(c, .successText, "今天的已完成")
        failureText = decodeOr(c, .failureText, "需要你检查一下设备")
        showScreenshotInNotification = decodeOr(c, .showScreenshotInNotification, false)
    }
}

struct MailConfig: Codable, Equatable {
    var enabled: Bool = false
    var smtpHost: String = "smtp.qq.com"
    var smtpPort: Int = 465
    var username: String = ""
    var password: String = ""
    var from: String = ""
    var to: String = ""
    var subjectSuccess: String = "已处理"
    var subjectFailure: String = "需要检查"
    var attachScreenshot: Bool = true

    enum CodingKeys: String, CodingKey {
        case enabled, smtpHost, smtpPort, username, password, from, to
        case subjectSuccess, subjectFailure, attachScreenshot
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = decodeOr(c, .enabled, false)
        smtpHost = decodeOr(c, .smtpHost, "smtp.qq.com")
        smtpPort = decodeOr(c, .smtpPort, 465)
        username = decodeOr(c, .username, "")
        password = decodeOr(c, .password, "")
        from = decodeOr(c, .from, "")
        to = decodeOr(c, .to, "")
        subjectSuccess = decodeOr(c, .subjectSuccess, "已处理")
        subjectFailure = decodeOr(c, .subjectFailure, "需要检查")
        attachScreenshot = decodeOr(c, .attachScreenshot, true)
    }
}

// MARK: - 顶层配置

struct MenuBarConfig: Codable, Equatable {
    var showNextTime: Bool = true

    enum CodingKeys: String, CodingKey { case showNextTime }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showNextTime = decodeOr(c, .showNextTime, true)
    }
}

struct AppConfig: Codable, Equatable {
    var version: Int = 1
    var schedule: ScheduleConfig = ScheduleConfig()
    var device: DeviceConfig = DeviceConfig()
    var flow: FlowConfig = FlowConfig()
    var notify: NotifyConfig = NotifyConfig()
    var mail: MailConfig = MailConfig()
    var menuBar: MenuBarConfig = MenuBarConfig()

    enum CodingKeys: String, CodingKey { case version, schedule, device, flow, notify, mail, menuBar }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = decodeOr(c, .version, 1)
        schedule = decodeOr(c, .schedule, ScheduleConfig())
        device = decodeOr(c, .device, DeviceConfig())
        flow = decodeOr(c, .flow, FlowConfig())
        notify = decodeOr(c, .notify, NotifyConfig())
        mail = decodeOr(c, .mail, MailConfig())
        menuBar = decodeOr(c, .menuBar, MenuBarConfig())
    }
}

// MARK: - 时间工具

enum TimeUtil {
    /// 解析 "HH:MM" 为 (小时, 分钟)，非法则返回 nil。
    static func parse(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return (h, m)
    }

    static func normalize(_ text: String, fallback: String) -> String {
        guard let t = parse(text) else { return fallback }
        return String(format: "%02d:%02d", t.hour, t.minute)
    }

    /// 配置里的时区，默认北京时间。
    static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone.current

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = 2 // 周一作为一周起始，符合国内日历习惯
        return cal
    }

    static func now() -> Date { Date() }

    static func dateKey(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = timeZone
        return f.string(from: date)
    }

    static func hhmmss(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        f.timeZone = timeZone
        return f.string(from: date)
    }

    static func fileStamp(for date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        f.timeZone = timeZone
        return f.string(from: date)
    }

    /// 解析 yyyy-MM-dd。
    static func parseDateKey(_ text: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        return f.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - 配置存储（SwiftUI 可绑定）

final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published var config: AppConfig

    private var saveWorkItem: DispatchWorkItem?

    private init() {
        self.config = ConfigStore.loadFromDisk()
    }

    // MARK: 读写

    private static func loadFromDisk() -> AppConfig {
        AppPaths.ensureDirectories()
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: AppPaths.configFile),
           let cfg = try? decoder.decode(AppConfig.self, from: data) {
            return cfg.normalized()
        }
        // 首次启动：尝试从旧的 Python 版配置迁移一次
        var cfg = migrateLegacyConfig() ?? AppConfig()
        cfg = cfg.normalized()
        ConfigStore.writeToDisk(cfg)
        AppLog.write("首次启动，已生成独立配置文件：\(AppPaths.configFile.path)")
        return cfg
    }

    private static func migrateLegacyConfig() -> AppConfig? {
        guard let data = try? Data(contentsOf: AppPaths.legacyConfigFile),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var cfg = AppConfig()
        func str(_ key: String) -> String? { raw[key] as? String }
        func int(_ key: String) -> Int? {
            if let v = raw[key] as? Int { return v }
            if let v = raw[key] as? Double { return Int(v) }
            if let v = raw[key] as? String { return Int(v) }
            return nil
        }
        func bool(_ key: String) -> Bool? { raw[key] as? Bool }

        if let v = str("morning_time") { cfg.schedule.morningTime = v }
        if let v = str("evening_time") { cfg.schedule.eveningTime = v }
        if let v = int("morning_jitter_minutes") { cfg.schedule.morningJitterMinutes = v }
        if let v = int("evening_jitter_minutes") { cfg.schedule.eveningJitterMinutes = v }
        if let v = bool("use_workday") { cfg.schedule.useWorkday = v }
        if let v = str("device_ip") { cfg.device.wifiHost = v }
        if let v = int("device_port") { cfg.device.wifiPort = v }
        if let v = str("smtp_server") { cfg.mail.smtpHost = v }
        if let v = int("smtp_port") { cfg.mail.smtpPort = v == 587 ? 465 : v }
        if let v = str("smtp_username") { cfg.mail.username = v }
        if let v = str("smtp_password") { cfg.mail.password = v }
        if let v = str("email_from") { cfg.mail.from = v }
        if let v = str("email_to") { cfg.mail.to = v }
        AppLog.write("已从旧配置迁移初始值（仅读取，未修改旧文件）")
        return cfg
    }

    private static func writeToDisk(_ cfg: AppConfig) {
        AppPaths.ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(cfg) else { return }
        try? data.write(to: AppPaths.configFile, options: .atomic)
    }

    /// 配置变更后延迟落盘，避免每次按键都写文件。
    func persistDebounced() {
        saveWorkItem?.cancel()
        let snapshot = config
        let item = DispatchWorkItem {
            ConfigStore.writeToDisk(snapshot)
        }
        saveWorkItem = item
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    /// 立即落盘（退出前或需要确保写入时调用）。
    func flush() {
        saveWorkItem?.cancel()
        ConfigStore.writeToDisk(config)
    }

    func resetToDefaults() {
        config = AppConfig().normalized()
        flush()
    }
}

// MARK: - 规范化

extension AppConfig {
    func normalized() -> AppConfig {
        var c = self
        c.schedule.morningTime = TimeUtil.normalize(c.schedule.morningTime, fallback: "08:10")
        c.schedule.eveningTime = TimeUtil.normalize(c.schedule.eveningTime, fallback: "17:40")
        c.schedule.morningJitterMinutes = max(0, min(120, c.schedule.morningJitterMinutes))
        c.schedule.eveningJitterMinutes = max(0, min(120, c.schedule.eveningJitterMinutes))
        c.device.wifiPort = (1...65535).contains(c.device.wifiPort) ? c.device.wifiPort : 5555
        c.flow.verifyRetries = max(1, min(10, c.flow.verifyRetries))
        c.flow.postStepWaitSeconds = max(0, min(120, c.flow.postStepWaitSeconds))
        if c.flow.steps.isEmpty { c.flow.steps = FlowConfig().steps }
        if c.flow.successKeywords.isEmpty { c.flow.successKeywords = ["打卡成功", "成功", "功"] }
        if c.flow.unlockSwipe.count != 4 { c.flow.unlockSwipe = [500, 1500, 500, 500] }
        c.mail.smtpPort = (1...65535).contains(c.mail.smtpPort) ? c.mail.smtpPort : 465
        return c
    }
}
