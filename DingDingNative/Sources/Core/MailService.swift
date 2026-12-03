import Foundation

/// 可选邮件通知，走 macOS 自带的 curl（smtps / starttls），不依赖 Python。
enum MailService {
    struct SendResult {
        var success: Bool
        var message: String
    }

    /// 检测 curl 是否编译了 SMTP 支持。
    static func curlSupportsSMTP() -> Bool {
        let result = run("/usr/bin/curl", ["--version"], timeout: 10)
        let text = result.output.lowercased()
        return text.contains("smtp")
    }

    /// 发送邮件；attachment 非空时以 PNG 附件形式带上。
    static func send(
        config: MailConfig,
        subject: String,
        body: String,
        attachment: URL? = nil
    ) -> SendResult {
        guard !config.username.isEmpty, !config.from.isEmpty, !config.to.isEmpty else {
            return SendResult(success: false, message: "邮件配置不完整（用户名/发件人/收件人）")
        }
        guard curlSupportsSMTP() else {
            return SendResult(success: false, message: "当前 curl 不支持 SMTP，邮件功能不可用")
        }

        let boundary = "DingDingNative-\(UUID().uuidString)"
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        var eml = ""
        eml += "From: \(config.from)\r\n"
        eml += "To: \(config.to)\r\n"
        eml += "Subject: \(subject)\r\n"
        eml += "Date: \(dateFormatter.string(from: Date()))\r\n"
        eml += "MIME-Version: 1.0\r\n"

        let useAttachment = config.attachScreenshot && attachment != nil
        if useAttachment {
            eml += "Content-Type: multipart/mixed; boundary=\"\(boundary)\"\r\n"
            eml += "\r\n"
            eml += "--\(boundary)\r\n"
            eml += "Content-Type: text/plain; charset=UTF-8\r\n"
            eml += "Content-Transfer-Encoding: 8bit\r\n\r\n"
            eml += body + "\r\n"
            if let attachment,
               let data = try? Data(contentsOf: attachment) {
                eml += "--\(boundary)\r\n"
                eml += "Content-Type: image/png; name=\"\(attachment.lastPathComponent)\"\r\n"
                eml += "Content-Disposition: attachment; filename=\"\(attachment.lastPathComponent)\"\r\n"
                eml += "Content-Transfer-Encoding: base64\r\n\r\n"
                eml += data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
                eml += "\r\n"
            }
            eml += "--\(boundary)--\r\n"
        } else {
            eml += "Content-Type: text/plain; charset=UTF-8\r\n"
            eml += "\r\n"
            eml += body + "\r\n"
        }

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("dingding_native_\(UUID().uuidString).eml")
        do {
            try eml.write(to: tempFile, atomically: true, encoding: .utf8)
        } catch {
            return SendResult(success: false, message: "准备邮件内容失败：\(error.localizedDescription)")
        }
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let useTLSOnConnect = config.smtpPort == 465
        let scheme = useTLSOnConnect ? "smtps" : "smtp"
        let url = "\(scheme)://\(config.smtpHost):\(config.smtpPort)"

        var arguments = [
            "--silent", "--show-error",
            "--url", url,
            "--user", "\(config.username):\(config.password)",
            // QQ 等服务器对 AUTH PLAIN 会握手异常，显式指定 AUTH LOGIN 更稳
            "--login-options", "AUTH=LOGIN",
            "--mail-from", config.from,
            "--mail-rcpt", config.to,
            "--upload-file", tempFile.path
        ]
        if !useTLSOnConnect {
            arguments.append("--ssl-reqd")
        }

        let result = run("/usr/bin/curl", arguments, timeout: 60)
        if result.exitCode == 0 {
            AppLog.write("邮件已发送：\(config.to)")
            return SendResult(success: true, message: "邮件已发送")
        }
        let message = (result.errorOutput.isEmpty ? result.output : result.errorOutput)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        AppLog.write("邮件发送失败：\(message)")
        return SendResult(success: false, message: message)
    }

    // MARK: - 进程

    private struct ProcessResult {
        var output: String
        var errorOutput: String
        var exitCode: Int32
    }

    private static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) -> ProcessResult {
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
            return ProcessResult(output: "", errorOutput: error.localizedDescription, exitCode: -1)
        }
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return ProcessResult(
            output: String(data: outData, encoding: .utf8) ?? "",
            errorOutput: String(data: errData, encoding: .utf8) ?? "",
            exitCode: process.isRunning ? -2 : process.terminationStatus
        )
    }
}
