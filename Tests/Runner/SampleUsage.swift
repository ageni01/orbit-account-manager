import OrbitCore

// 固定的合成数据用于验证不同周期与工具筛选下的统计总量。应用不会加载这些数据。
enum SampleUsage {
    static func report(period: Int, tool: Int) -> UsageReport {
        // 示例日期固定为 6 月 18 日（周四）。今日 8 个时间段之和等于月末尾的当天值。
        let today = [6, 3, 9, 21, 38, 29, 24, 14]
        let month = [
            56, 88, 49, 104, 73, 166, 82, 121, 62, 105, 88, 157, 98, 80, 109, 154, 126, today.reduce(0, +),
        ]
        let values = period == 0 ? today : period == 1 ? Array(month.suffix(4)) : month
        var events: [UsageEvent] = []
        for (bucket, value) in values.enumerated() {
            for (service, direct, relay) in [(Service.codex, 350, 150), (.claude, 60, 240), (.ag, 200, 0)] {
                for (viaRelay, factor) in [(false, direct), (true, relay)] where factor > 0 {
                    let count = value * factor
                    events.append(
                        UsageEvent(
                            id: "\(bucket)-\(service.rawValue)-\(viaRelay)",
                            service: service, bucket: bucket, relay: viaRelay,
                            input: count * 4 / 5, output: count / 5))
                }
            }
        }
        return UsageReport(
            events: events, buckets: values.count,
            filter: tool == 0 ? nil : Service.allCases[tool - 1])
    }
}
