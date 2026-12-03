import Foundation
import ServiceManagement

/// 开机自启管理：优先使用系统原生 SMAppService，失败回退 LaunchAgent plist。
/// 注意：plist 只设 RunAtLoad，绝不用 StartCalendarInterval，避免与 App 内调度重复触发。
enum LaunchAtLogin {
    static let plistLabel = "com.mandoli.dingdingnative"

    static var plistPath: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(plistLabel).plist")
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status == .enabled { return true }
        }
        return FileManager.default.fileExists(atPath: plistPath.path)
    }

    static func statusText() -> String {
        if #available(macOS 13.0, *) {
            switch SMAppService.mainApp.status {
            case .enabled: return "已启用（系统登录项）"
            case .notRegistered: break
            case .requiresApproval: return "待你在系统设置中批准"
            case .notFound: break
            @unknown default: break
            }
        }
        if FileManager.default.fileExists(atPath: plistPath.path) {
            return "已启用（LaunchAgent 回退）"
        }
        return "未启用"
    }

    /// 返回 (是否成功, 说明文字)
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> (Bool, String) {
        if enabled {
            return enable()
        } else {
            return disable()
        }
    }

    private static func enable() -> (Bool, String) {
        if #available(macOS 13.0, *) {
            do {
                try SMAppService.mainApp.register()
                AppLog.write("已通过 SMAppService 注册开机自启")
                return (true, "已启用开机自启")
            } catch {
                AppLog.write("SMAppService 注册失败：\(error.localizedDescription)，改用 LaunchAgent 回退")
            }
        }
        do {
            try writePlist()
            loadPlist()
            AppLog.write("已写入 LaunchAgent 回退：\(plistPath.path)")
            return (true, "已启用开机自启（LaunchAgent）")
        } catch {
            return (false, "启用失败：\(error.localizedDescription)")
        }
    }

    private static func disable() -> (Bool, String) {
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status == .enabled {
                do {
                    try SMAppService.mainApp.unregister()
                    AppLog.write("已注销 SMAppService 开机自启")
                } catch {
                    AppLog.write("SMAppService 注销失败：\(error.localizedDescription)")
                }
            }
        }
        unloadPlist()
        if FileManager.default.fileExists(atPath: plistPath.path) {
            try? FileManager.default.removeItem(at: plistPath)
        }
        AppLog.write("已关闭开机自启")
        return (true, "已关闭开机自启")
    }

    // MARK: - 回退 plist

    private static func writePlist() throws {
        let executable = Bundle.main.executablePath ?? ""
        guard !executable.isEmpty else {
            throw NSError(domain: plistLabel, code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "无法定位可执行文件路径"])
        }
        let content = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(plistLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(executable)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>ProcessType</key>
            <string>Interactive</string>
        </dict>
        </plist>
        """
        let dir = plistPath.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try content.write(to: plistPath, atomically: true, encoding: .utf8)
    }

    private static func loadPlist() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["load", plistPath.path]
        try? process.run()
        process.waitUntilExit()
    }

    private static func unloadPlist() {
        guard FileManager.default.fileExists(atPath: plistPath.path) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["unload", plistPath.path]
        try? process.run()
        process.waitUntilExit()
    }
}
