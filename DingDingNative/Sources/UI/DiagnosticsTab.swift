import SwiftUI
import AppKit
import Combine

struct DiagnosticsTab: View {
    @EnvironmentObject private var store: ConfigStore

    @State private var items: [DiagnosticItem] = []
    @State private var running = false
    @State private var notificationStatus: String = "查询中…"
    @State private var reportText: String = ""
    @State private var logText: String = ""
    @State private var copyMessage: String = ""

    private let logTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            environmentRow
            Divider()
            HStack(alignment: .top, spacing: 12) {
                diagnosticList
                logPane
            }
        }
        .onAppear {
            refreshLog()
            refreshNotificationStatus()
            if items.isEmpty { runDiagnostics() }
        }
        .onReceive(logTimer) { _ in
            refreshLog()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                runDiagnostics()
            } label: {
                Label("运行诊断", systemImage: "stethoscope")
            }
            .disabled(running)
            if running {
                ProgressView().controlSize(.small)
            }
            Button {
                copyReport()
            } label: {
                Label("复制诊断报告", systemImage: "doc.on.doc")
            }
            .disabled(items.isEmpty)
            Spacer()
            if !copyMessage.isEmpty {
                Text(copyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var environmentRow: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "bell.badge")
                    .foregroundStyle(.secondary)
                Text("通知授权：\(notificationStatus)")
                    .font(.caption)
            }
            Button("打开系统通知设置") {
                openNotificationSettings()
            }
            .font(.caption)
            Divider().frame(height: 14)
            HStack(spacing: 6) {
                Image(systemName: "power")
                    .foregroundStyle(.secondary)
                Text("开机自启：\(LaunchAtLogin.statusText())")
                    .font(.caption)
            }
            Spacer()
        }
    }

    private var diagnosticList: some View {
        GroupBox(label: Label("检查项", systemImage: "checklist")) {
            if items.isEmpty {
                Text(running ? "正在检查…" : "点击「运行诊断」开始")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(item.ok ? Color.green : Color.orange)
                                    .font(.caption)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(.caption.weight(.medium))
                                    Text(item.detail)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(4)
                }
                .frame(minHeight: 220, maxHeight: 300)
            }
        }
        .frame(minWidth: 300)
    }

    private var logPane: some View {
        GroupBox(label: Label("日志（最近 500 行，自动刷新）", systemImage: "doc.plaintext")) {
            ScrollView {
                Text(logText.isEmpty ? "(暂无日志)" : logText)
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }
            .frame(minHeight: 220, maxHeight: 300)
        }
    }

    // MARK: - 动作

    private func runDiagnostics() {
        running = true
        let config = store.config
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Diagnostics.collect(config: config)
            DispatchQueue.main.async {
                items = result
                running = false
                reportText = Diagnostics.report(
                    config: config,
                    items: result,
                    notificationStatus: notificationStatus
                )
            }
        }
    }

    private func refreshNotificationStatus() {
        Notifier.shared.authorizationStatus { status in
            notificationStatus = status
        }
    }

    private func copyReport() {
        let text = reportText.isEmpty
            ? Diagnostics.report(config: store.config, items: items, notificationStatus: notificationStatus)
            : reportText
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copyMessage = "已复制到剪贴板"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if copyMessage == "已复制到剪贴板" { copyMessage = "" }
        }
    }

    private func refreshLog() {
        logText = AppLog.readTail(maxLines: 500)
    }

    private func openNotificationSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}
