import Foundation

struct DiagnosticItem: Identifiable {
    let id = UUID()
    var name: String
    var ok: Bool
    var detail: String
}

/// 环境与连接诊断，全部同步执行，调用方放后台队列。
enum Diagnostics {
    static func collect(config: AppConfig) -> [DiagnosticItem] {
        var items: [DiagnosticItem] = []

        // 1. adb 可执行文件
        if let adbPath = ADBService.shared.resolveADBPath(config: config.device) {
            items.append(DiagnosticItem(name: "adb 可执行文件", ok: true, detail: adbPath))
            let version = ADBService.shared.run(["version"], config: config.device, timeout: 10)
            let firstLine = version.output.split(separator: "\n").first.map(String.init) ?? ""
            items.append(DiagnosticItem(
                name: "adb 版本",
                ok: version.isSuccess,
                detail: firstLine.isEmpty ? version.combined : firstLine
            ))
        } else {
            items.append(DiagnosticItem(
                name: "adb 可执行文件",
                ok: false,
                detail: "未找到，请在「流程」页填写 adb 绝对路径"
            ))
        }

        // 2. 设备列表
        let devices = ADBService.shared.listDevices(config: config.device)
        if devices.isEmpty {
            items.append(DiagnosticItem(name: "adb devices", ok: false, detail: "没有检测到任何设备"))
        } else {
            let text = devices.map { "\($0.id) (\($0.state))" }.joined(separator: "\n")
            let hasOnline = devices.contains { $0.state == "device" }
            items.append(DiagnosticItem(name: "adb devices", ok: hasOnline, detail: text))
        }

        // 3. ping 设备
        let ping = pingHost(config.device.wifiHost)
        items.append(DiagnosticItem(name: "ping \(config.device.wifiHost)", ok: ping.ok, detail: ping.detail))

        // 4. WiFi 连接测试
        let wifi = ADBService.shared.run(["connect", config.device.wifiAddress], config: config.device, timeout: 20)
        let online = ADBService.shared.listDevices(config: config.device)
            .contains { $0.id == config.device.wifiAddress && $0.state == "device" }
        items.append(DiagnosticItem(
            name: "WiFi 连接 \(config.device.wifiAddress)",
            ok: online,
            detail: wifi.combined.isEmpty ? (online ? "已连接" : "无输出") : wifi.combined
        ))

        // 5. USB 探测
        if let usb = ADBService.shared.firstUSBDevice(config: config.device) {
            items.append(DiagnosticItem(name: "USB 设备", ok: true, detail: usb))
        } else {
            items.append(DiagnosticItem(name: "USB 设备", ok: false, detail: "未检测到 USB 连接的设备"))
        }

        // 6. curl SMTP 能力
        let smtpOK = MailService.curlSupportsSMTP()
        items.append(DiagnosticItem(
            name: "邮件通道（curl SMTP）",
            ok: smtpOK,
            detail: smtpOK ? "可用" : "当前 curl 不支持 SMTP，邮件功能不可用"
        ))

        // 7. 数据目录
        items.append(DiagnosticItem(
            name: "数据目录",
            ok: FileManager.default.fileExists(atPath: AppPaths.supportDir.path),
            detail: AppPaths.supportDir.path
        ))

        // 8. 开机自启
        items.append(DiagnosticItem(
            name: "开机自启",
            ok: true,
            detail: LaunchAtLogin.statusText()
        ))

        return items
    }

    static func pingHost(_ host: String) -> (ok: Bool, detail: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.arguments = ["-c", "2", "-W", "2000", host]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (false, error.localizedDescription)
        }
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        if finished.wait(timeout: .now() + 10) == .timedOut {
            process.terminate()
            return (false, "ping 超时")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        let ok = process.terminationStatus == 0
        let summary = output
            .split(separator: "\n")
            .first(where: { $0.contains("packet loss") || $0.contains("min/avg") })
            .map(String.init) ?? (ok ? "可达" : "不可达")
        return (ok, summary.trimmingCharacters(in: .whitespaces))
    }

    /// 生成可一键复制的诊断报告。
    static func report(config: AppConfig, items: [DiagnosticItem], notificationStatus: String) -> String {
        var lines: [String] = []
        lines.append("DingDing Native 诊断报告")
        lines.append("时间：\(TimeUtil.dateKey(for: Date())) \(TimeUtil.hhmmss(for: Date()))")
        lines.append("系统：macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("配置：\(AppPaths.configFile.path)")
        lines.append("通知授权：\(notificationStatus)")
        lines.append("")
        for item in items {
            lines.append("[\(item.ok ? "OK" : "FAIL")] \(item.name)")
            lines.append("    \(item.detail.replacingOccurrences(of: "\n", with: "\n    "))")
        }
        return lines.joined(separator: "\n")
    }
}
