import SwiftUI

struct OverviewTab: View {
    @EnvironmentObject private var store: ConfigStore
    @EnvironmentObject private var history: HistoryStore
    @ObservedObject private var scheduler = Scheduler.shared

    @State private var connectionMessage: String = "未测试"
    @State private var testingConnection = false

    private var todayKey: String { TimeUtil.dateKey(for: Date()) }

    private var morningDone: Bool {
        history.hasSuccess(kind: .morning, on: todayKey)
    }

    private var eveningDone: Bool {
        history.hasSuccess(kind: .evening, on: todayKey)
    }

    private var latest: ClockRecord? { history.latest() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                statusCard
                planCard
                actionCard
                connectionCard
                latestCard
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 卡片

    private var statusCard: some View {
        GroupBox(label: Label("今日状态", systemImage: "checkmark.circle")) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 18) {
                    badge(title: "上班", done: morningDone)
                    badge(title: "下班", done: eveningDone)
                }
                Divider()
                Text(scheduler.statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if scheduler.isRunning {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private func badge(title: String, done: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : Color.secondary)
            Text(title)
                .font(.body.weight(.medium))
            Text(done ? "已完成" : "未完成")
                .font(.caption)
                .foregroundStyle(done ? Color.green : Color.orange)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var planCard: some View {
        GroupBox(label: Label("今天的计划时间", systemImage: "clock")) {
            VStack(alignment: .leading, spacing: 6) {
                Text(scheduler.todayPlanText(config: store.config))
                    .font(.system(.title3, design: .monospaced))
                Text("基准 \(store.config.schedule.morningTime) / \(store.config.schedule.eveningTime) · 浮动 ±\(store.config.schedule.morningJitterMinutes) / ±\(store.config.schedule.eveningJitterMinutes) 分钟")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("同一天内浮动结果固定，状态栏时间不会每 15 秒跳动。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private var actionCard: some View {
        GroupBox(label: Label("操作", systemImage: "bolt")) {
            HStack(spacing: 10) {
                Button {
                    scheduler.runNow(kind: .manual, dryRun: false)
                } label: {
                    Label("立即打卡", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(scheduler.isRunning)

                Button {
                    scheduler.runNow(kind: .manual, dryRun: true)
                } label: {
                    Label("演练一次", systemImage: "wand.and.rays")
                }
                .disabled(scheduler.isRunning)

                Spacer()

                Text(store.config.flow.dryRun ? "当前默认：演练模式" : "当前默认：真实执行")
                    .font(.caption)
                    .foregroundStyle(store.config.flow.dryRun ? Color.orange : Color.secondary)
            }
            .padding(6)
        }
    }

    private var connectionCard: some View {
        GroupBox(label: Label("设备连接", systemImage: "wifi")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(store.config.device.wifiAddress)
                    .font(.system(.body, design: .monospaced))
                HStack {
                    Button {
                        testConnection()
                    } label: {
                        Label("测试连接", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(testingConnection)
                    if testingConnection {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                }
                Text(connectionMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private var latestCard: some View {
        GroupBox(label: Label("最近一次结果", systemImage: "list.bullet.rectangle")) {
            if let record = latest {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: record.success ? "checkmark.seal.fill" : "xmark.seal.fill")
                            .foregroundStyle(record.success ? Color.green : Color.red)
                        Text("\(record.kind.display) · \(record.date) \(TimeUtil.hhmmss(for: record.startedAt))")
                            .font(.subheadline.weight(.medium))
                        if record.dryRun {
                            Text("演练")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange.opacity(0.2)))
                        }
                        Spacer()
                        Text(record.durationText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let error = record.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }
                    Text("通道 \(record.transport.display) · 设备 \(record.deviceId.isEmpty ? "-" : record.deviceId)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            } else {
                Text("还没有任何记录")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
        }
    }

    // MARK: - 动作

    private func testConnection() {
        testingConnection = true
        connectionMessage = "正在测试…"
        let config = store.config
        DispatchQueue.global(qos: .userInitiated).async {
            let result: String
            do {
                let connection = try ADBService.shared.connectPreferred(config: config)
                result = "连接成功：\(connection.deviceId)（\(connection.transport.display)）"
            } catch {
                result = "连接失败：\(error.localizedDescription)"
            }
            DispatchQueue.main.async {
                testingConnection = false
                connectionMessage = result
            }
        }
    }
}
