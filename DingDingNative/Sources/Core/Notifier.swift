import Foundation
import UserNotifications
import AppKit

/// 系统通知中心封装。通知文案完全来自用户配置，默认不含敏感词。
final class Notifier {
    static let shared = Notifier()

    private var didRequest = false

    private init() {}

    /// 非 App Bundle 环境（命令行调试）下 UserNotifications 会抛异常，需跳过。
    private var center: UNUserNotificationCenter? {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        return UNUserNotificationCenter.current()
    }

    /// 首次启动请求授权（只请求一次）。
    func requestAuthorizationIfNeeded() {
        guard !didRequest else { return }
        didRequest = true
        guard let center else {
            AppLog.write("当前非 App Bundle，跳过通知授权")
            return
        }
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                AppLog.write("通知授权失败：\(error.localizedDescription)")
            } else {
                AppLog.write("通知授权结果：\(granted ? "已允许" : "被拒绝")")
            }
        }
    }

    /// 查询当前授权状态，回调在主线程。
    func authorizationStatus(_ completion: @escaping (String) -> Void) {
        guard let center else {
            completion("不可用（非 App Bundle）")
            return
        }
        center.getNotificationSettings { settings in
            let text: String
            switch settings.authorizationStatus {
            case .authorized: text = "已授权"
            case .denied: text = "已被拒绝（请到系统设置 → 通知 中开启）"
            case .notDetermined: text = "尚未请求"
            case .provisional: text = "临时授权"
            case .ephemeral: text = "临时授权"
            @unknown default: text = "未知"
            }
            DispatchQueue.main.async { completion(text) }
        }
    }

    /// 发送一条通知。截图作为附件时可被系统展示缩略图。
    func send(title: String, body: String, screenshotPath: String? = nil) {
        guard let center else {
            AppLog.write("当前非 App Bundle，跳过通知：\(title)")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        if let screenshotPath,
           FileManager.default.fileExists(atPath: screenshotPath) {
            // 附件会被系统移动/托管，先复制到临时目录，避免历史截图被吃掉
            let source = URL(fileURLWithPath: screenshotPath)
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("notify_\(UUID().uuidString).png")
            if (try? FileManager.default.copyItem(at: source, to: temp)) != nil,
               let attachment = try? UNNotificationAttachment(
                   identifier: "screenshot",
                   url: temp,
                   options: [UNNotificationAttachmentOptionsTypeHintKey: "public.png"]
               ) {
                content.attachments = [attachment]
            }
        }

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        center.add(request) { error in
            if let error {
                AppLog.write("发送通知失败：\(error.localizedDescription)")
            }
        }
    }
}
