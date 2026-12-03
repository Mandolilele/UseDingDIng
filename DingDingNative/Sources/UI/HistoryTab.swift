import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct HistoryTab: View {
    @EnvironmentObject private var store: ConfigStore
    @EnvironmentObject private var history: HistoryStore

    @State private var selectedID: UUID?
    @State private var exportMessage: String = ""

    private var selectedRecord: ClockRecord? {
        guard let selectedID else { return nil }
        return history.records.first { $0.id == selectedID }
    }

    private var stats30: HistoryStore.Stats { history.stats(days: 30) }
    private var streak: Int { history.successStreak(config: store.config) }

    /// 记录列表只展示最近一个月
    private var recentRecords: [ClockRecord] {
        let cutoff = TimeUtil.calendar.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        return history.records.filter { $0.startedAt >= cutoff }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summaryRow
            calendarCard
            HStack(alignment: .top, spacing: 12) {
                recordList
                detailPane
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - 统计条

    private var summaryRow: some View {
        GroupBox(label: Label("统计", systemImage: "chart.bar")) {
            HStack(spacing: 26) {
                metric(title: "近 30 天成功率", value: String(format: "%.0f%%", stats30.rate * 100))
                metric(title: "成功 / 总数", value: "\(stats30.success) / \(stats30.total)")
                metric(title: "连续成功天数", value: "\(streak) 天")
                Spacer()
                Button {
                    exportCSV()
                } label: {
                    Label("导出 CSV", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    history.clearAll()
                    selectedID = nil
                } label: {
                    Label("清空记录", systemImage: "trash")
                }
            }
            .padding(6)
            if !exportMessage.isEmpty {
                Text(exportMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
        }
    }

    // MARK: - 日历

    private struct CalendarMonth: Identifiable {
        let id: String
        let title: String
        let days: [Date?]
    }

    private var calendarMonths: [CalendarMonth] {
        let cal = TimeUtil.calendar
        let todayStart = cal.startOfDay(for: Date())
        guard let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: todayStart)) else {
            return []
        }
        let titleFormatter = DateFormatter()
        titleFormatter.locale = Locale(identifier: "zh_CN")
        titleFormatter.timeZone = TimeUtil.timeZone
        titleFormatter.dateFormat = "yyyy年M月"

        var result: [CalendarMonth] = []
        for back in [1, 0] {
            guard let monthStart = cal.date(byAdding: .month, value: -back, to: thisMonth),
                  let dayRange = cal.range(of: .day, in: .month, for: monthStart) else { continue }
            let weekdayOfFirst = cal.component(.weekday, from: monthStart)
            let leading = (weekdayOfFirst - cal.firstWeekday + 7) % 7
            var cells: [Date?] = Array(repeating: nil, count: leading)
            for day in dayRange {
                cells.append(cal.date(byAdding: .day, value: day - 1, to: monthStart))
            }
            while cells.count % 7 != 0 || cells.count < 42 { cells.append(nil) }
            result.append(
                CalendarMonth(
                    id: TimeUtil.dateKey(for: monthStart),
                    title: titleFormatter.string(from: monthStart),
                    days: cells
                )
            )
        }
        return result
    }

    private var calendarCard: some View {
        GroupBox(label: Label("打卡日历（近两个月）", systemImage: "calendar")) {
            HStack(alignment: .top, spacing: 28) {
                ForEach(calendarMonths) { month in
                    monthGrid(month)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 5) {
                    legend(color: .green, text: "成功")
                    legend(color: .red, text: "失败")
                    legend(color: .orange, text: "未打")
                    legend(color: .gray.opacity(0.35), text: "休息")
                    legend(color: .blue.opacity(0.4), text: "今天")
                }
                .padding(.top, 20)
            }
            .padding(6)
        }
    }

    private func monthGrid(_ month: CalendarMonth) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(month.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                GridRow {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { name in
                        Text(name)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 12)
                    }
                }
                ForEach(0..<(month.days.count / 7), id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            dayCell(month.days[row * 7 + column])
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ date: Date?) -> some View {
        if let date {
            let key = TimeUtil.dateKey(for: date)
            let dayNumber = TimeUtil.calendar.component(.day, from: date)
            let isToday = key == TimeUtil.dateKey(for: Date())
            let isFuture = date > Date()
            let state = history.state(for: date, config: store.config)

            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(isFuture ? Color.secondary.opacity(0.08) : color(for: state).opacity(0.30))
                if isToday {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.accentColor, lineWidth: 1.5)
                }
                Text("\(dayNumber)")
                    .font(.system(size: 10, weight: isToday ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(isFuture ? Color.secondary.opacity(0.6) : Color.primary)
            }
            .frame(width: 24, height: 21)
            .help(isFuture ? key : "\(key) · \(text(for: state))")
        } else {
            Color.clear.frame(width: 24, height: 21)
        }
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color.opacity(0.30))
                .frame(width: 10, height: 10)
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func color(for state: HistoryStore.DayState) -> Color {
        switch state {
        case .success: return .green
        case .failed: return .red
        case .missed: return .orange
        case .rest: return .gray.opacity(0.35)
        case .idle: return .blue.opacity(0.4)
        }
    }

    private func text(for state: HistoryStore.DayState) -> String {
        switch state {
        case .success: return "成功"
        case .failed: return "失败"
        case .missed: return "未打"
        case .rest: return "休息"
        case .idle: return "今天"
        }
    }

    // MARK: - 记录列表（近一个月，宽度约为详情区的 3/5）

    private var recordList: some View {
        GroupBox(label: Label("近 30 天 · \(recentRecords.count) 条", systemImage: "list.bullet")) {
            if recentRecords.isEmpty {
                Text("近一个月暂无记录")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(recentRecords) { record in
                            Button {
                                selectedID = record.id
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: record.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(record.success ? Color.green : Color.red)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(record.date)
                                            .font(.system(.caption, design: .monospaced))
                                        Text("\(record.kind.display) · \(TimeUtil.hhmmss(for: record.startedAt))")
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if record.dryRun {
                                        Text("演练")
                                            .font(.caption2)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.orange.opacity(0.2)))
                                    }
                                }
                                .padding(.vertical, 3)
                                .padding(.horizontal, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(selectedID == record.id ? Color.accentColor.opacity(0.15) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minHeight: 200, maxHeight: 260)
            }
        }
        .frame(width: 228)
    }

    // MARK: - 详情（截图在左，数据在右）

    private var detailPane: some View {
        GroupBox(label: Label("详情", systemImage: "doc.text.magnifyingglass")) {
            if let record = selectedRecord {
                HStack(alignment: .top, spacing: 14) {
                    screenshotPane(record)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            detailRow("时间", "\(record.date) \(TimeUtil.hhmmss(for: record.startedAt))")
                            detailRow("类型", record.kind.display + (record.dryRun ? "（演练）" : ""))
                            detailRow("结果", record.success ? "成功" : "失败")
                            detailRow("耗时", record.durationText)
                            detailRow("通道", record.transport.display)
                            detailRow("设备", record.deviceId)
                            if let error = record.errorMessage {
                                detailRow("说明", error)
                            }
                            Divider()
                            Text("识别到的文字")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(record.ocrText.isEmpty ? "（无）" : record.ocrText)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(4)
                    }
                }
                .padding(4)
            } else {
                Text("在左侧选择一条记录")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func screenshotPane(_ record: ClockRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let path = record.screenshotPath, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 170, maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1)
                    )
                    .onTapGesture {
                        NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    }
                    .help("点击用「预览」打开原图")
                Text("点击查看原图")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.08))
                    .frame(width: 150, height: 200)
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "photo")
                                .font(.title3)
                            Text("无截图")
                                .font(.caption)
                        }
                        .foregroundStyle(.secondary)
                    )
            }
        }
        .frame(width: 170, alignment: .leading)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 46, alignment: .leading)
            Text(value)
                .font(.caption)
                .textSelection(.enabled)
            Spacer()
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "dingding_history.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try history.exportCSV().write(to: url, atomically: true, encoding: .utf8)
            exportMessage = "已导出到 \(url.path)"
        } catch {
            exportMessage = "导出失败：\(error.localizedDescription)"
        }
    }
}
