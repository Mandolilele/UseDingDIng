import Foundation

/// 统一的本地路径与日志管理。
/// 所有数据都落在 App 自己的 Application Support 目录，绝不写入 09DD/ 下的旧文件。
enum AppPaths {
    static let bundleID = "com.mandoli.dingdingnative"

    static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("DingDingNative", isDirectory: true)
    }

    static var configFile: URL { supportDir.appendingPathComponent("config.json") }
    static var recordsFile: URL { supportDir.appendingPathComponent("records.json") }
    static var logFile: URL { supportDir.appendingPathComponent("app.log") }
    static var screenshotDir: URL { supportDir.appendingPathComponent("screenshots", isDirectory: true) }

    /// 旧的 Python 版配置，仅首次启动迁移时读取一次，绝不写回。
    static var legacyConfigFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("code/09DD/config.json")
    }

    static func ensureDirectories() {
        let fm = FileManager.default
        for dir in [supportDir, screenshotDir] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    /// 截图保留天数
    static let screenshotRetentionDays = 14
    /// 日志超过该大小则归档
    static let logMaxBytes = 5 * 1024 * 1024

    static func cleanupOldScreenshots() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: screenshotDir,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-Double(screenshotRetentionDays) * 86400)
        for item in items {
            guard let values = try? item.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modified = values.contentModificationDate else { continue }
            if modified < cutoff {
                try? fm.removeItem(at: item)
            }
        }
    }

    static func rotateLogIfNeeded() {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: logFile.path),
              let size = attrs[.size] as? Int, size > logMaxBytes else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let archive = supportDir.appendingPathComponent("app_\(formatter.string(from: Date())).log")
        try? fm.moveItem(at: logFile, to: archive)
    }
}

/// 线程安全的追加式日志。
final class AppLog {
    static let shared = AppLog()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.mandoli.dingdingnative.log")

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f
    }()

    private init() {}

    static func write(_ message: String) {
        shared.append(message)
    }

    private func append(_ message: String) {
        queue.async {
            AppPaths.ensureDirectories()
            AppPaths.rotateLogIfNeeded()
            let line = "[\(self.timeFormatter.string(from: Date()))] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: AppPaths.logFile) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: AppPaths.logFile)
            }
        }
    }

    /// 同步读取日志尾部，供 UI 展示。
    static func readTail(maxLines: Int = 500) -> String {
        guard let text = try? String(contentsOf: AppPaths.logFile, encoding: .utf8) else {
            return "(暂无日志)"
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count <= maxLines { return text }
        return lines.suffix(maxLines).joined(separator: "\n")
    }
}
