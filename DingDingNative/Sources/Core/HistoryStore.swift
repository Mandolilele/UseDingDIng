import Foundation
import Combine

/// 打卡历史记录仓库。
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    enum DayState {
        case success
        case failed
        case missed
        case idle
        case rest
    }

    struct Stats {
        var total: Int = 0
        var success: Int = 0
        var failure: Int = 0
        var rate: Double { total == 0 ? 0 : Double(success) / Double(total) }
    }

    @Published private(set) var records: [ClockRecord] = []

    private let queue = DispatchQueue(label: "com.mandoli.dingdingnative.history")

    private init() {
        load()
    }

    // MARK: - 读写

    func load() {
        AppPaths.ensureDirectories()
        guard let data = try? Data(contentsOf: AppPaths.recordsFile) else {
            records = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let all = (try? decoder.decode([ClockRecord].self, from: data)) ?? []
        let cutoff = Date().addingTimeInterval(-365 * 86400)
        records = all.filter { $0.startedAt >= cutoff }.sorted { $0.startedAt > $1.startedAt }
    }

    func append(_ record: ClockRecord) {
        DispatchQueue.main.async {
            self.records.insert(record, at: 0)
            self.persist()
        }
    }

    func clearAll() {
        records = []
        persist()
    }

    private func persist() {
        let snapshot = records
        queue.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted]
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: AppPaths.recordsFile, options: .atomic)
        }
    }

    // MARK: - 查询

    func records(on dateKey: String) -> [ClockRecord] {
        records.filter { $0.date == dateKey }
    }

    func hasSuccess(kind: ClockRecord.Kind, on dateKey: String) -> Bool {
        records.contains { $0.date == dateKey && $0.kind == kind && $0.success }
    }

    func latest() -> ClockRecord? { records.first }

    /// 最近 N 天的每日状态，按日期升序返回。
    func dailyStates(days: Int, config: AppConfig) -> [(date: String, weekday: Int, state: DayState)] {
        let cal = TimeUtil.calendar
        let today = Date()
        var result: [(date: String, weekday: Int, state: DayState)] = []

        for offset in stride(from: days - 1, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            result.append((
                date: TimeUtil.dateKey(for: day),
                weekday: cal.component(.weekday, from: day),
                state: state(for: day, config: config)
            ))
        }
        return result
    }

    /// 计算某一天的状态（日历视图复用）。
    func state(for day: Date, config: AppConfig) -> DayState {
        let cal = TimeUtil.calendar
        let key = TimeUtil.dateKey(for: day)
        let weekday = cal.component(.weekday, from: day) // 1=周日
        let isWeekend = weekday == 1 || weekday == 7

        let dayRecords = records(on: key)
        if !dayRecords.isEmpty {
            return dayRecords.contains { $0.success } ? .success : .failed
        }
        if config.schedule.skipDates.contains(key) { return .rest }
        if isWeekend && config.schedule.useWorkday { return .rest }
        if key == TimeUtil.dateKey(for: Date()) { return .idle }
        return .missed
    }

    /// 最近 N 天的统计。
    func stats(days: Int) -> Stats {
        let cal = TimeUtil.calendar
        guard let cutoff = cal.date(byAdding: .day, value: -days, to: Date()) else { return Stats() }
        let recent = records.filter { $0.startedAt >= cutoff }
        var stats = Stats()
        stats.total = recent.count
        stats.success = recent.filter { $0.success }.count
        stats.failure = stats.total - stats.success
        return stats
    }

    /// 连续成功天数（从今天往前数，允许今天尚未打卡）。
    func successStreak(config: AppConfig) -> Int {
        let cal = TimeUtil.calendar
        var streak = 0
        var offset = 0
        while offset < 365 {
            guard let day = cal.date(byAdding: .day, value: -offset, to: Date()) else { break }
            let key = TimeUtil.dateKey(for: day)
            let weekday = cal.component(.weekday, from: day)
            let isWeekend = weekday == 1 || weekday == 7
            let dayRecords = records(on: key)

            if dayRecords.isEmpty {
                let isRest = (isWeekend && config.schedule.useWorkday) || config.schedule.skipDates.contains(key)
                if isRest {
                    offset += 1
                    continue
                }
                if offset == 0 {
                    // 今天还没打，不算中断
                    offset += 1
                    continue
                }
                break
            }
            if dayRecords.contains(where: { $0.success }) {
                streak += 1
            } else {
                break
            }
            offset += 1
        }
        return streak
    }

    // MARK: - 导出

    func exportCSV() -> String {
        var lines = ["日期,类型,开始时间,结束时间,结果,通道,设备,演练,备注"]
        let iso = ISO8601DateFormatter()
        for record in records.sorted(by: { $0.startedAt > $1.startedAt }) {
            let fields = [
                record.date,
                record.kind.display,
                iso.string(from: record.startedAt),
                record.finishedAt.map { iso.string(from: $0) } ?? "",
                record.success ? "成功" : "失败",
                record.transport.display,
                record.deviceId,
                record.dryRun ? "是" : "否",
                (record.errorMessage ?? "").replacingOccurrences(of: ",", with: "，")
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}
