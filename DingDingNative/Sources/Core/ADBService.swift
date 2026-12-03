import Foundation

/// 封装所有 adb 调用。全程同步执行 + 超时保护，调用方需放在后台队列。
final class ADBService {
    static let shared = ADBService()

    struct CommandResult {
        var output: String
        var errorOutput: String
        var exitCode: Int32
        var timedOut: Bool = false

        var isSuccess: Bool { exitCode == 0 && !timedOut }
        var combined: String {
            [output, errorOutput].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    enum ConnectionError: LocalizedError {
        case adbNotFound
        case noDevice

        var errorDescription: String? {
            switch self {
            case .adbNotFound:
                return "未找到 adb。请安装 Android platform-tools，或在「流程」页手动填写 adb 绝对路径。"
            case .noDevice:
                return "WiFi 与 USB 均无法连接设备。请检查手机是否开启无线调试、是否与电脑同一局域网、USB 是否插入。"
            }
        }
    }

    private init() {}

    // MARK: - 路径解析

    /// 按 配置 → Homebrew → /usr/local → PATH 的顺序解析 adb 绝对路径。
    func resolveADBPath(config: DeviceConfig) -> String? {
        let fm = FileManager.default
        if !config.adbPath.isEmpty, config.adbPath != "auto" {
            if fm.isExecutableFile(atPath: config.adbPath) { return config.adbPath }
        }
        let candidates = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        // 退回 PATH 查找
        let result = runProcess(executable: "/usr/bin/env",
                                arguments: ["which", "adb"],
                                timeout: 5)
        let found = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if !found.isEmpty, fm.isExecutableFile(atPath: found) { return found }
        return nil
    }

    // MARK: - 进程执行

    private func runProcess(executable: String, arguments: [String], timeout: TimeInterval) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return CommandResult(output: "", errorOutput: error.localizedDescription, exitCode: -1)
        }

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }

        var timedOut = false
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            timedOut = true
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return CommandResult(
            output: String(data: outData, encoding: .utf8) ?? "",
            errorOutput: String(data: errData, encoding: .utf8) ?? "",
            exitCode: process.isRunning ? -2 : process.terminationStatus,
            timedOut: timedOut
        )
    }

    /// 执行一条 adb 命令。
    func run(
        _ arguments: [String],
        config: DeviceConfig,
        deviceId: String? = nil,
        timeout: TimeInterval = 30
    ) -> CommandResult {
        guard let adb = resolveADBPath(config: config) else {
            return CommandResult(output: "", errorOutput: ConnectionError.adbNotFound.localizedDescription, exitCode: -1)
        }
        var fullArguments: [String] = []
        if let deviceId, !deviceId.isEmpty {
            fullArguments += ["-s", deviceId]
        }
        fullArguments += arguments
        let display = "adb " + fullArguments.joined(separator: " ")
        AppLog.write("执行：\(display)")
        let result = runProcess(executable: adb, arguments: fullArguments, timeout: timeout)
        let trimmed = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            AppLog.write("输出：\(trimmed.replacingOccurrences(of: "\n", with: " | "))")
        }
        if result.exitCode != 0 || !result.errorOutput.isEmpty {
            let err = result.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !err.isEmpty { AppLog.write("错误：\(err)") }
        }
        if result.timedOut { AppLog.write("超时：\(display)") }
        return result
    }

    /// shell 快捷方法。
    @discardableResult
    func shell(
        _ shellArguments: [String],
        config: DeviceConfig,
        deviceId: String,
        timeout: TimeInterval = 30
    ) -> CommandResult {
        run(["shell"] + shellArguments, config: config, deviceId: deviceId, timeout: timeout)
    }

    // MARK: - 设备枚举

    /// 解析 `adb devices`，返回 [(序列号, 状态)]。
    func listDevices(config: DeviceConfig) -> [(id: String, state: String)] {
        let result = run(["devices"], config: config, timeout: 15)
        return parseDevices(result.output)
    }

    private func parseDevices(_ output: String) -> [(id: String, state: String)] {
        var devices: [(String, String)] = []
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("List of devices") else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == "\t" || $0 == " " })
            guard parts.count >= 2 else { continue }
            devices.append((String(parts[0]), String(parts[1])))
        }
        return devices
    }

    // MARK: - 连接策略

    struct Connection {
        var deviceId: String
        var transport: ClockRecord.TransportEnum
    }

    /// WiFi 优先 → 通过 USB 执行 tcpip 补救 → 回退 USB 直连。
    func connectPreferred(config: AppConfig) throws -> Connection {
        let device = config.device
        let wifiAddress = device.wifiAddress

        // 第 1 步：直接 WiFi
        _ = run(["disconnect"], config: device, timeout: 15)
        let connectResult = run(["connect", wifiAddress], config: device, timeout: 20)
        if isConnected(connectResult.output), verifyOnline(wifiAddress, device: device) {
            AppLog.write("WiFi 连接成功：\(wifiAddress)")
            return Connection(deviceId: wifiAddress, transport: .wifi)
        }

        // 第 2 步：USB 补救，重开 tcpip
        AppLog.write("WiFi 直连失败，尝试 USB 补救（adb tcpip 5555）")
        if let usbSerial = firstUSBDevice(config: device) {
            _ = run(["tcpip", String(device.wifiPort)], config: device, deviceId: usbSerial, timeout: 20)
            Thread.sleep(forTimeInterval: 2.0)
            let retry = run(["connect", wifiAddress], config: device, timeout: 20)
            if isConnected(retry.output), verifyOnline(wifiAddress, device: device) {
                AppLog.write("USB 补救后 WiFi 连接成功：\(wifiAddress)")
                return Connection(deviceId: wifiAddress, transport: .wifi)
            }
            // 第 3 步：直接用 USB 完成打卡
            if verifyOnline(usbSerial, device: device) {
                AppLog.write("回退使用 USB 设备完成打卡：\(usbSerial)")
                return Connection(deviceId: usbSerial, transport: .usb)
            }
        }

        throw ConnectionError.noDevice
    }

    /// 找出当前通过 USB 连接的序列号（adb devices 中不含 ":端口" 的行）。
    func firstUSBDevice(config: DeviceConfig) -> String? {
        listDevices(config: config)
            .first { $0.state == "device" && !$0.id.contains(":") }?
            .id
    }

    private func isConnected(_ output: String) -> Bool {
        let text = output.lowercased()
        return text.contains("connected to") || text.contains("already connected")
    }

    private func verifyOnline(_ deviceId: String, device: DeviceConfig) -> Bool {
        listDevices(config: device).contains { $0.id == deviceId && $0.state == "device" }
    }

    /// 拉取一张实时截图到指定路径，成功返回 true。
    func captureScreenshot(config: AppConfig, deviceId: String, to localPath: URL) -> Bool {
        let device = config.device
        let remote = "/sdcard/dingding_native.png"
        let cap = shell(["screencap", "-p", remote], config: device, deviceId: deviceId, timeout: 40)
        guard cap.isSuccess else { return false }
        let pull = run(["pull", remote, localPath.path], config: device, deviceId: deviceId, timeout: 60)
        guard pull.isSuccess else { return false }
        return FileManager.default.fileExists(atPath: localPath.path)
    }
}
