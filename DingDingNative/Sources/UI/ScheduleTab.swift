import SwiftUI

struct ScheduleTab: View {
    @EnvironmentObject private var store: ConfigStore
    @State private var rangeStart: Date = Date()
    @State private var rangeEnd: Date = Date()
    @State private var message: String = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("上班时间") {
                    HStack(spacing: 8) {
                        TextField("08:10", text: $store.config.schedule.morningTime)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .multilineTextAlignment(.center)
                        Stepper(
                            "浮动 ±\(store.config.schedule.morningJitterMinutes) 分钟",
                            value: $store.config.schedule.morningJitterMinutes,
                            in: 0...120
                        )
                        .frame(width: 190)
                    }
                }
                .onChange(of: store.config.schedule.morningTime) { newValue in
                    let normalized = TimeUtil.normalize(newValue, fallback: "08:10")
                    if normalized != newValue {
                        store.config.schedule.morningTime = normalized
                    }
                    Scheduler.shared.invalidateTodaySchedule()
                }
                .onChange(of: store.config.schedule.morningJitterMinutes) { _ in
                    Scheduler.shared.invalidateTodaySchedule()
                }

                LabeledContent("下班时间") {
                    HStack(spacing: 8) {
                        TextField("17:40", text: $store.config.schedule.eveningTime)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .multilineTextAlignment(.center)
                        Stepper(
                            "浮动 ±\(store.config.schedule.eveningJitterMinutes) 分钟",
                            value: $store.config.schedule.eveningJitterMinutes,
                            in: 0...120
                        )
                        .frame(width: 190)
                    }
                }
                .onChange(of: store.config.schedule.eveningTime) { newValue in
                    let normalized = TimeUtil.normalize(newValue, fallback: "17:40")
                    if normalized != newValue {
                        store.config.schedule.eveningTime = normalized
                    }
                    Scheduler.shared.invalidateTodaySchedule()
                }
                .onChange(of: store.config.schedule.eveningJitterMinutes) { _ in
                    Scheduler.shared.invalidateTodaySchedule()
                }
            } header: {
                Text("打卡时间（实际执行时间会在基准前后随机浮动）")
            } footer: {
                Text("浮动为 0 时按基准时间整点执行；建议保留 3–10 分钟，避免每天同一时刻的机械感。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("执行规则") {
                Toggle("工作日模式（周末不执行）", isOn: $store.config.schedule.useWorkday)
                    .onChange(of: store.config.schedule.useWorkday) { _ in
                        Scheduler.shared.invalidateTodaySchedule()
                    }
                Text("关闭后周末也会照常执行。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("在菜单栏显示下次打卡时间", isOn: $store.config.menuBar.showNextTime)
                Text("关闭后菜单栏只留图标，鼠标移上去仍可看到完整状态。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("菜单栏")
            }

            Section {
                HStack(spacing: 8) {
                    Text("从")
                        .foregroundStyle(.secondary)
                    DatePicker("", selection: $rangeStart, displayedComponents: .date)
                        .labelsHidden()
                    Text("到")
                        .foregroundStyle(.secondary)
                    DatePicker("", selection: $rangeEnd, displayedComponents: .date)
                        .labelsHidden()
                    Button("添加区间") { addSkipRange() }
                        .disabled(rangeStart > rangeEnd)
                    Spacer()
                    Button("清空") {
                        store.config.schedule.skipDates.removeAll()
                        message = "已清空跳过日期"
                    }
                    .disabled(store.config.schedule.skipDates.isEmpty)
                }
                if store.config.schedule.skipDates.isEmpty {
                    Text("暂无跳过日期")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.config.schedule.skipDates.sorted(), id: \.self) { date in
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.minus")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                            Text(date)
                                .font(.system(.body, design: .monospaced))
                            Text(weekdayText(for: date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(role: .destructive) {
                                store.config.schedule.skipDates.removeAll { $0 == date }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("移除该日期")
                        }
                    }
                }
                if !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("跳过日期（区间内的日期都不会自动执行）")
            } footer: {
                Text("用于请假、出差或节假日；选好起止日期后点「添加区间」即可批量加入。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 跳过日期

    private func addSkipRange() {
        let calendar = TimeUtil.calendar
        var start = calendar.startOfDay(for: rangeStart)
        var end = calendar.startOfDay(for: rangeEnd)
        if end < start { swap(&start, &end) }

        let span = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        guard span <= 366 else {
            message = "区间过长，请控制在一年以内"
            return
        }

        var added = 0
        for offset in 0...span {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let key = TimeUtil.dateKey(for: day)
            if !store.config.schedule.skipDates.contains(key) {
                store.config.schedule.skipDates.append(key)
                added += 1
            }
        }
        store.config.schedule.skipDates.sort()
        message = added > 0
            ? "已添加 \(added) 天（\(TimeUtil.dateKey(for: start)) ~ \(TimeUtil.dateKey(for: end))）"
            : "该区间已全部在跳过列表中"
    }

    private func weekdayText(for dateKey: String) -> String {
        guard let date = TimeUtil.parseDateKey(dateKey) else { return "" }
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let index = TimeUtil.calendar.component(.weekday, from: date) - 1
        return names.indices.contains(index) ? names[index] : ""
    }
}
