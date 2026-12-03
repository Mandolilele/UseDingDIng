import AppKit
import Combine
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var cancellables: Set<AnyCancellable> = []

    private let statusLineItem = NSMenuItem(title: "初始化…", action: nil, keyEquivalent: "")
    private let nextLineItem = NSMenuItem(title: "-", action: nil, keyEquivalent: "")
    private let resultLineItem = NSMenuItem(title: "-", action: nil, keyEquivalent: "")
    private var launchAtLoginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppPaths.ensureDirectories()
        AppPaths.cleanupOldScreenshots()
        AppLog.write("App 启动，数据目录：\(AppPaths.supportDir.path)")

        UNUserNotificationCenter.current().delegate = self
        Notifier.shared.requestAuthorizationIfNeeded()

        setupStatusItem()
        bindScheduler()
        Scheduler.shared.start()
        autoEnableLaunchAtLoginIfNeeded()

        // 首次启动直接展示设置窗口，方便确认配置
        SettingsWindowController.shared.show()
    }

    /// 首次启动自动开启随系统启动；用户手动关掉后不再自动开启。
    private func autoEnableLaunchAtLoginIfNeeded() {
        let key = "didAutoEnableLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        guard !LaunchAtLogin.isEnabled else { return }
        let result = LaunchAtLogin.setEnabled(true)
        AppLog.write("首次启动自动开启随系统启动：\(result.1)")
        refreshLaunchAtLoginState()
    }

    func applicationWillTerminate(_ notification: Notification) {
        ConfigStore.shared.flush()
        Scheduler.shared.stop()
        AppLog.write("App 退出")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // 前台展示通知（菜单栏 App 默认可能不显示横幅）
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    // MARK: - 状态栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // 菜单栏图标与 App 图标一致
        if let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            .flatMap({ NSImage(contentsOf: $0) }) {
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = false
            statusItem.button?.image = icon
            statusItem.button?.imagePosition = .imageLeading
        }
        statusItem.button?.title = ""

        let menu = NSMenu()
        statusLineItem.isEnabled = false
        nextLineItem.isEnabled = false
        resultLineItem.isEnabled = false

        menu.addItem(statusLineItem)
        menu.addItem(nextLineItem)
        menu.addItem(resultLineItem)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "立即打卡", action: #selector(clockInNow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "演练一次", action: #selector(clockInDryRun), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "打开设置…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "查看日志", action: #selector(openLog), keyEquivalent: "l"))
        menu.addItem(.separator())

        launchAtLoginItem = NSMenuItem(title: "开机自启", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        menu.addItem(launchAtLoginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q"))

        for item in menu.items where item.action != nil {
            item.target = self
        }

        statusItem.menu = menu
        refreshLaunchAtLoginState()
        refreshStatusItem()
    }

    private func bindScheduler() {
        let scheduler = Scheduler.shared
        scheduler.$statusText
            .receive(on: RunLoop.main)
            .sink { [weak self] text in
                self?.statusLineItem.title = text
                self?.refreshStatusItem()
            }
            .store(in: &cancellables)

        scheduler.$nextTriggerText
            .receive(on: RunLoop.main)
            .sink { [weak self] text in
                self?.nextLineItem.title = text
                self?.refreshStatusItem()
            }
            .store(in: &cancellables)

        scheduler.$isRunning
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshStatusItem()
            }
            .store(in: &cancellables)

        scheduler.$lastResultText
            .receive(on: RunLoop.main)
            .sink { [weak self] text in
                self?.resultLineItem.title = text
            }
            .store(in: &cancellables)

        ConfigStore.shared.$config
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshStatusItem()
            }
            .store(in: &cancellables)
    }

    private func refreshStatusItem() {
        let scheduler = Scheduler.shared
        let showTime = ConfigStore.shared.config.menuBar.showNextTime

        if scheduler.isRunning {
            statusItem.button?.title = showTime ? " ⏳" : ""
            return
        }
        if scheduler.statusText.contains("休息") {
            statusItem.button?.title = " 休"
            return
        }
        guard showTime,
              let range = scheduler.nextTriggerText.range(of: #"\d{2}:\d{2}"#, options: .regularExpression) else {
            statusItem.button?.title = ""
            return
        }
        statusItem.button?.title = " " + String(scheduler.nextTriggerText[range])
    }

    private func refreshLaunchAtLoginState() {
        launchAtLoginItem.state = LaunchAtLogin.isEnabled ? .on : .off
    }

    // MARK: - 菜单动作

    @objc private func clockInNow() {
        Scheduler.shared.runNow(kind: .manual, dryRun: false)
    }

    @objc private func clockInDryRun() {
        Scheduler.shared.runNow(kind: .manual, dryRun: true)
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func openLog() {
        if FileManager.default.fileExists(atPath: AppPaths.logFile.path) {
            NSWorkspace.shared.open(AppPaths.logFile)
        } else {
            NSWorkspace.shared.open(AppPaths.supportDir)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let enable = !LaunchAtLogin.isEnabled
        let result = LaunchAtLogin.setEnabled(enable)
        refreshLaunchAtLoginState()
        if !result.0 {
            let alert = NSAlert()
            alert.messageText = "开机自启设置失败"
            alert.informativeText = result.1
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    @objc private func quit() {
        let alert = NSAlert()
        alert.messageText = "退出 DingDing？"
        alert.informativeText = "退出后定时打卡将停止。如果需要继续自动执行，请保持 App 常驻菜单栏。"
        alert.addButton(withTitle: "退出")
        alert.addButton(withTitle: "取消")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        NSApp.terminate(nil)
    }
}
