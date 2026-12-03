import Foundation

/// 打卡流程编排：严格对齐已验证可用的步骤序列。
/// 所有方法同步执行，调用方必须放在后台队列。
final class ClockInEngine {
    static let shared = ClockInEngine()

    private init() {}

    typealias Progress = (String) -> Void

    /// 执行一次完整打卡。dryRun 为 true 时只走连接与日志，不操作手机。
    @discardableResult
    func run(
        config: AppConfig,
        kind: ClockRecord.Kind,
        dryRunOverride: Bool? = nil,
        progress: Progress? = nil
    ) -> ClockRecord {
        let dryRun = dryRunOverride ?? config.flow.dryRun
        let startedAt = Date()
        var record = ClockRecord(
            date: TimeUtil.dateKey(for: startedAt),
            kind: kind,
            startedAt: startedAt,
            finishedAt: nil,
            success: false
        )
        record.dryRun = dryRun

        AppLog.write("=== 开始打卡 kind=\(kind.rawValue) dryRun=\(dryRun) ===")
        progress?(dryRun ? "演练模式：仅检查连接与流程" : "正在连接设备…")

        // 1. 连接设备
        let connection: ADBService.Connection
        do {
            connection = try ADBService.shared.connectPreferred(config: config)
            record.deviceId = connection.deviceId
            record.transport = connection.transport
            progress?("已连接：\(connection.deviceId)（\(connection.transport.display)）")
        } catch {
            record.errorMessage = error.localizedDescription
            record.finishedAt = Date()
            AppLog.write("打卡失败（连接阶段）：\(error.localizedDescription)")
            finish(record, config: config, progress: progress)
            return record
        }

        // 2. 演练模式：只打印步骤，不碰手机
        if dryRun {
            describePlan(config: config, progress: progress)
            record.success = true
            record.finishedAt = Date()
            record.ocrText = "（演练模式，未操作手机、未做 OCR 校验）"
            AppLog.write("演练模式完成（未操作手机）")
            finish(record, config: config, progress: progress)
            return record
        }

        // 3. 正式执行：最多尝试 verifyRetries 次
        var lastScreenshotPath: String?
        var lastOCRText = ""
        var attempts = 0

        while attempts < config.flow.verifyRetries {
            attempts += 1
            progress?("第 \(attempts)/\(config.flow.verifyRetries) 次执行…")

            do {
                try performOnce(config: config, deviceId: connection.deviceId, progress: progress)
            } catch {
                record.errorMessage = error.localizedDescription
                AppLog.write("第 \(attempts) 次执行出错：\(error.localizedDescription)")
            }

            // 截图 + OCR 校验
            let screenshotURL = AppPaths.screenshotDir
                .appendingPathComponent("dingding_\(TimeUtil.fileStamp()).png")
            progress?("正在截图并校验…")
            if ADBService.shared.captureScreenshot(config: config, deviceId: connection.deviceId, to: screenshotURL) {
                lastScreenshotPath = screenshotURL.path
                let text = OCRService.recognize(imagePath: screenshotURL.path)
                lastOCRText = text
                AppLog.write("OCR 结果：\(OCRService.summarize(text, maxLength: 300))")
                if OCRService.matches(keywords: config.flow.successKeywords, in: text) {
                    record.success = true
                    AppLog.write("第 \(attempts) 次校验通过")
                    break
                }
                AppLog.write("第 \(attempts) 次未命中关键词")
            } else {
                AppLog.write("第 \(attempts) 次截图失败")
            }

            if attempts < config.flow.verifyRetries {
                progress?("未确认成功，准备重试…")
            }
        }

        record.ocrText = lastOCRText
        record.screenshotPath = lastScreenshotPath
        if !record.success && record.errorMessage == nil {
            record.errorMessage = "OCR 未命中关键词：\(config.flow.successKeywords.joined(separator: "/"))"
        }

        // 4. 收尾：关闭应用、按需熄屏
        progress?("正在收尾…")
        cleanupAfterRun(config: config, deviceId: connection.deviceId)

        record.finishedAt = Date()
        AppLog.write("=== 打卡结束 success=\(record.success) 尝试次数=\(attempts) ===")
        finish(record, config: config, progress: progress)
        return record
    }

    // MARK: - 单次执行

    private func performOnce(config: AppConfig, deviceId: String, progress: Progress?) throws {
        let device = config.device
        let flow = config.flow
        let adb = ADBService.shared

        // 解锁
        progress?("唤醒屏幕…")
        adb.shell(["input", "keyevent", "KEYCODE_WAKEUP"], config: device, deviceId: deviceId)
        Thread.sleep(forTimeInterval: 1)

        let swipe = flow.unlockSwipe.prefix(4).map(String.init)
        progress?("滑动解锁…")
        adb.shell(["input", "swipe"] + swipe, config: device, deviceId: deviceId)
        Thread.sleep(forTimeInterval: 3)

        // 关闭应用
        progress?("关闭钉钉…")
        adb.shell(["am", "force-stop", flow.packageName], config: device, deviceId: deviceId)
        Thread.sleep(forTimeInterval: 2)

        // 启动应用
        progress?("启动钉钉…")
        adb.shell(
            ["monkey", "-p", flow.packageName, "-c", "android.intent.category.LAUNCHER", "1"],
            config: device,
            deviceId: deviceId,
            timeout: 40
        )
        Thread.sleep(forTimeInterval: 10)

        // 依次点击（跳过未启用的步骤）
        let steps = flow.steps.filter { $0.enabled }
        for (index, step) in steps.enumerated() {
            let point = randomizedPoint(step)
            progress?("点击第 \(index + 1) 个位置 (\(point.0), \(point.1))…")
            adb.shell(
                ["input", "tap", String(point.0), String(point.1)],
                config: device,
                deviceId: deviceId
            )
            let wait = step.waitSeconds + Double.random(in: -0.5...0.5)
            Thread.sleep(forTimeInterval: max(0, wait))
        }

        Thread.sleep(forTimeInterval: max(0, flow.postStepWaitSeconds))
    }

    private func randomizedPoint(_ step: TapStep) -> (Int, Int) {
        let jitter = max(0, step.jitter)
        let dx = Int.random(in: -jitter...jitter)
        let dy = Int.random(in: -jitter...jitter)
        return (max(0, step.x + dx), max(0, step.y + dy))
    }

    private func cleanupAfterRun(config: AppConfig, deviceId: String) {
        let adb = ADBService.shared
        adb.shell(["am", "force-stop", config.flow.packageName], config: config.device, deviceId: deviceId)
        Thread.sleep(forTimeInterval: 2)
        if config.flow.turnOffScreenAfterRun {
            adb.shell(["input", "keyevent", "KEYCODE_POWER"], config: config.device, deviceId: deviceId)
            AppLog.write("已熄灭屏幕")
        }
    }

    private func describePlan(config: AppConfig, progress: Progress?) {
        let steps = config.flow.steps.filter { $0.enabled }
        let skipped = config.flow.steps.count - steps.count
        progress?("演练：将依次执行 \(steps.count) 个点击位置" + (skipped > 0 ? "（跳过 \(skipped) 个未启用步骤）" : ""))
        for (index, step) in steps.enumerated() {
            let point = randomizedPoint(step)
            progress?("演练第 \(index + 1) 步：点击 (\(point.0), \(point.1))，等待 \(Int(step.waitSeconds))s")
        }
        AppLog.write("演练模式：未发送任何 tap / force-stop / monkey 命令")
    }

    // MARK: - 收尾：入库 + 通知 + 邮件

    private func finish(_ record: ClockRecord, config: AppConfig, progress: Progress?) {
        HistoryStore.shared.append(record)

        // 通知
        if config.notify.enabled {
            let body = record.success ? config.notify.successText : config.notify.failureText
            let screenshot = config.notify.showScreenshotInNotification ? record.screenshotPath : nil
            Notifier.shared.send(title: config.notify.title, body: body, screenshotPath: screenshot)
        }

        // 邮件
        if config.mail.enabled {
            let subject = record.success ? config.mail.subjectSuccess : config.mail.subjectFailure
            let body = buildMailBody(record)
            let attachment = record.screenshotPath.map { URL(fileURLWithPath: $0) }
            _ = MailService.send(config: config.mail, subject: subject, body: body, attachment: attachment)
        }

        progress?(record.success ? "完成：\(config.notify.successText)" : "未完成：\(config.notify.failureText)")
    }

    private func buildMailBody(_ record: ClockRecord) -> String {
        var lines: [String] = []
        lines.append("类型：\(record.kind.display)")
        lines.append("日期：\(record.date)")
        lines.append("结果：\(record.success ? "成功" : "失败")")
        lines.append("耗时：\(record.durationText)")
        lines.append("通道：\(record.transport.display)  设备：\(record.deviceId)")
        if record.dryRun { lines.append("模式：演练") }
        if let error = record.errorMessage { lines.append("说明：\(error)") }
        if !record.ocrText.isEmpty {
            lines.append("")
            lines.append("识别文本：")
            lines.append(OCRService.summarize(record.ocrText, maxLength: 600))
        }
        return lines.joined(separator: "\n")
    }
}
