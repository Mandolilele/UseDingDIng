import Foundation
import Combine

/// 定时调度：负责计算带浮动的时间、到点触发、漏打卡提示。
final class Scheduler: ObservableObject {
    static let shared = Scheduler()

    @Published private(set) var statusText: String = "初始化…"
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var nextTriggerText: String = "-"
    @Published private(set) var lastResultText: String = "-"

    private let workQueue = DispatchQueue(label: "com.mandoli.dingdingnative.scheduler")
    private var timer: DispatchSourceTimer?
    private var started = false
    private let defaults = UserDefaults.standard

    private init() {}

    // MARK: - 生命周期

    func start() {
        guard !started else { return }
        started = true
        AppLog.write("调度器启动")
        let t = DispatchSource.makeTimerSource(queue: workQueue)
        t.schedule(deadline: .now() + 1, repeating: 15)
        t.setEventHandler { [weak self] in
            self?.tick()
        }
        timer = t
        t.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        started = false
    }

    /// 配置变更后立即重算。
    func refreshNow() {
        workQueue.async { [weak self] in
            self?.tick()
        }
    }

    // MARK: - 主循环

    private func tick() {
        let config = ConfigStore.shared.config
        let now = Date()
        let todayKey = TimeUtil.dateKey(for: now)

        guard !isRestDay(config: config, date: now) else {
            publish(status: "今天休息", next: "-")
            return
        }

        let schedule = ensureScheduleForToday(config: config, dateKey: todayKey)

        // 已经跑着就只更新状态
        if isRunning { return }

        let history = HistoryStore.shared
        let candidates: [(Date, ClockRecord.Kind)] = [
            (schedule.morning, .morning),
            (schedule.evening, .evening)
        ]

        // 1) 找出该触发的时间点
        for (time, kind) in candidates {
            let key = triggeredKey(dateKey: todayKey, kind: kind)
            let alreadyTriggered = defaults.bool(forKey: key)
            let alreadyDone = history.hasSuccess(kind: kind, on: todayKey)
            if alreadyTriggered || alreadyDone { continue }

            let late = now.timeIntervalSince(time)
            // 到点后 30 分钟内触发，避免 Mac 睡眠唤醒后半夜补跑
            if late >= 0 && late <= 30 * 60 {
                defaults.set(true, forKey: key)
                AppLog.write("调度触发 \(kind.display)：计划 \(TimeUtil.hhmmss(for: time))，实际 \(TimeUtil.hhmmss(for: now))")
                runClockIn(kind: kind, dryRun: config.flow.dryRun, source: "定时")
                return
            }
            if late > 30 * 60 {
                defaults.set(true, forKey: key)
                AppLog.write("\(kind.display)窗口已错过超过 30 分钟，跳过自动执行")
            }
        }

        // 2) 更新下一次时间显示
        if let next = candidates.first(where: { $0.0 > now }) {
            let remaining = next.0.timeIntervalSince(now)
            let hours = Int(remaining) / 3600
            let minutes = (Int(remaining) % 3600) / 60
            let text = "\(next.1.display) \(TimeUtil.hhmmss(for: next.0))（\(hours)h\(minutes)m 后）"
            publish(status: "等待 \(text)", next: text)
        } else {
            publish(status: "今日已完成", next: "今天没有更多任务")
        }

        // 3) 漏打卡提示（每天只提示一次）
        checkMissed(config: config, dateKey: todayKey, now: now, schedule: schedule)
    }

    private func checkMissed(config: AppConfig, dateKey: String, now: Date, schedule: Schedule) {
        let history = HistoryStore.shared
        for (time, kind) in [(schedule.morning, ClockRecord.Kind.morning), (schedule.evening, .evening)] {
            guard now > time, !history.hasSuccess(kind: kind, on: dateKey) else { continue }
            let flag = "missedNotified_\(dateKey)_\(kind.rawValue)"
            if defaults.bool(forKey: flag) { continue }
            defaults.set(true, forKey: flag)
            AppLog.write("漏打卡提示：\(kind.display)")
            if config.notify.enabled {
                Notifier.shared.send(
                    title: config.notify.title,
                    body: "\(kind.display)这次还没做，点开菜单栏可以现在补一次"
                )
            }
        }
    }

    // MARK: - 手动触发

    func runNow(kind: ClockRecord.Kind, dryRun: Bool, completion: ((ClockRecord) -> Void)? = nil) {
        runClockIn(kind: kind, dryRun: dryRun, source: "手动", completion: completion)
    }

    private func runClockIn(
        kind: ClockRecord.Kind,
        dryRun: Bool,
        source: String,
        completion: ((ClockRecord) -> Void)? = nil
    ) {
        guard !isRunning else {
            AppLog.write("已有任务在执行，忽略本次 \(source) 触发")
            return
        }
        setRunning(true)
        publish(status: "正在执行（\(source)）…", next: nextTriggerText)

        workQueue.async { [weak self] in
            guard let self else { return }
            let config = ConfigStore.shared.config
            let record = ClockInEngine.shared.run(
                config: config,
                kind: kind,
                dryRunOverride: dryRun
            ) { message in
                DispatchQueue.main.async {
                    self.statusText = message
                }
            }
            DispatchQueue.main.async {
                self.setRunning(false)
                self.lastResultText = record.success
                    ? "\(record.kind.display)完成（\(TimeUtil.hhmmss(for: record.finishedAt ?? Date()))）"
                    : "\(record.kind.display)未完成：\(record.errorMessage ?? "未知原因")"
                completion?(record)
            }
            self.tick()
        }
    }

    private func setRunning(_ value: Bool) {
        DispatchQueue.main.async { self.isRunning = value }
    }

    private func publish(status: String, next: String) {
        DispatchQueue.main.async {
            self.statusText = status
            self.nextTriggerText = next
        }
    }

    // MARK: - 今日计划（带浮动，按天固定）

    private struct Schedule {
        var morning: Date
        var evening: Date
    }

    private func scheduleKey(_ dateKey: String) -> String { "schedule_\(dateKey)" }

    /// 同一天内浮动结果固定，避免状态栏时间每 15 秒变化。
    private func ensureScheduleForToday(config: AppConfig, dateKey: String) -> Schedule {
        let key = scheduleKey(dateKey)
        if let stored = defaults.dictionary(forKey: key),
           let morningTS = stored["morning"] as? Double,
           let eveningTS = stored["evening"] as? Double {
            return Schedule(
                morning: Date(timeIntervalSince1970: morningTS),
                evening: Date(timeIntervalSince1970: eveningTS)
            )
        }

        let morning = jitteredDate(
            base: config.schedule.morningTime,
            jitterMinutes: config.schedule.morningJitterMinutes,
            fallback: "08:10"
        )
        let evening = jitteredDate(
            base: config.schedule.eveningTime,
            jitterMinutes: config.schedule.eveningJitterMinutes,
            fallback: "17:40"
        )
        let schedule = Schedule(
            morning: morning,
            evening: evening >= morning ? evening : morning.addingTimeInterval(3600)
        )
        defaults.set([
            "morning": schedule.morning.timeIntervalSince1970,
            "evening": schedule.evening.timeIntervalSince1970
        ], forKey: key)
        AppLog.write("今日计划：上班 \(TimeUtil.hhmmss(for: schedule.morning))，下班 \(TimeUtil.hhmmss(for: schedule.evening))")
        return schedule
    }

    private func jitteredDate(base: String, jitterMinutes: Int, fallback: String) -> Date {
        let parsed = TimeUtil.parse(base) ?? TimeUtil.parse(fallback) ?? (8, 10)
        let cal = TimeUtil.calendar
        let now = Date()
        var components = cal.dateComponents([.year, .month, .day], from: now)
        let jitter = max(0, jitterMinutes)
        let offsetMinutes = jitter == 0 ? 0 : Int.random(in: -jitter...jitter)
        let totalMinutes = parsed.hour * 60 + parsed.minute + offsetMinutes
        components.hour = ((totalMinutes / 60) % 24 + 24) % 24
        components.minute = ((totalMinutes % 60) + 60) % 60
        components.second = Int.random(in: 0...59)
        return cal.date(from: components) ?? now
    }

    private func triggeredKey(dateKey: String, kind: ClockRecord.Kind) -> String {
        "triggered_\(dateKey)_\(kind.rawValue)"
    }

    private func isRestDay(config: AppConfig, date: Date) -> Bool {
        let cal = TimeUtil.calendar
        let weekday = cal.component(.weekday, from: date)
        let isWeekend = weekday == 1 || weekday == 7
        if isWeekend && config.schedule.useWorkday { return true }
        return config.schedule.skipDates.contains(TimeUtil.dateKey(for: date))
    }

    /// 供 UI 使用：今天的计划时间文案
    func todayPlanText(config: AppConfig) -> String {
        let schedule = ensureScheduleForToday(config: config, dateKey: TimeUtil.dateKey(for: Date()))
        return "上班 \(TimeUtil.hhmmss(for: schedule.morning)) · 下班 \(TimeUtil.hhmmss(for: schedule.evening))"
    }

    /// 修改时间后清除当天缓存，让新设置立刻生效。
    func invalidateTodaySchedule() {
        defaults.removeObject(forKey: scheduleKey(TimeUtil.dateKey(for: Date())))
        refreshNow()
    }
}
