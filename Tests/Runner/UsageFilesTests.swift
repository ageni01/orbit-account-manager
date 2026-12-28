import Foundation
import OrbitAdapters
import OrbitCore
import libzstd

/// 由锁定版本的 Zstandard 压缩合成日志。避免把真实会话或不透明的二进制样本带入仓库。
private func compressed(_ record: String) throws -> Data {
    let input = Data((record + "\n").utf8)
    var bytes = Data(count: ZSTD_compressBound(input.count))
    let size = bytes.withUnsafeMutableBytes { destination in
        input.withUnsafeBytes { source in
            ZSTD_compress(destination.baseAddress, destination.count, source.baseAddress, source.count, 1)
        }
    }
    guard ZSTD_isError(size) == 0 else { throw HubError("无法压缩测试数据") }
    return bytes.prefix(size)
}

func checkUsageFiles() async throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let profiles = home.appendingPathComponent("profiles")
    let sessions = home.appendingPathComponent(".codex/sessions")
    let metadata =
        #"{"timestamp":"2026-01-01T00:00:00Z","type":"session_meta","payload":{"id":"demo","model_provider":"orbit"}}"#
    let counts =
        #"{"timestamp":"2026-01-01T00:01:00Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":23,"output_tokens":9}}}}"#
    let frames = try compressed(metadata) + compressed(counts)
    let archive = sessions.appendingPathComponent("sample.jsonl.zst")
    let truncated = sessions.appendingPathComponent("incomplete.jsonl.zst")
    try PrivateFile.write(frames, to: archive)
    try PrivateFile.write(frames.dropLast(), to: truncated)

    let scanner = NativeUsage.shared
    let rows = await scanner.scan(home: home, profiles: profiles, since: .distantPast)
    let skipped = await scanner.skipped
    precondition(skipped == 1 && rows.count == 1)
    precondition(rows[0].service == .codex && rows[0].relay == true)
    precondition(rows[0].input == 23 && rows[0].output == 9)

    // 删除已索引文件，确认缓存不会把它继续算入统计。
    try fm.removeItem(at: archive)
    try fm.removeItem(at: truncated)
    let empty = await scanner.scan(home: home, profiles: profiles, since: .distantPast)
    let skippedAfterRemoval = await scanner.skipped
    precondition(empty.isEmpty && skippedAfterRemoval == 0)
    print("PASS: Zstandard concatenated frames, incomplete logs, relay detection and cache eviction")
}

func checkUsagePeriods() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    func localDate(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2025, month: 3, day: day, hour: hour))!
    }
    // 该周日为夏令时切换日。自然日统计不能用固定的 86400 秒计算。
    let now = localDate(9, 23)
    let today = Period(0, now: now, calendar: calendar)
    let week = Period(1, now: now, calendar: calendar)
    let month = Period(2, now: now, calendar: calendar)
    precondition(today.start == localDate(9, 0) && today.buckets == 8 && today.bucket(now) == 7)
    precondition(week.start == localDate(3, 0) && week.buckets == 7 && week.bucket(now) == 6)
    precondition(month.start == localDate(1, 0) && month.buckets == 9 && month.bucket(now) == 8)
    let monday = Period(1, now: localDate(10, 0), calendar: calendar)
    precondition(monday.buckets == 1 && monday.start == localDate(10, 0))
    let late = Reading(id: "sample", time: now, service: .claude, relay: nil, input: 1, output: 2)
    precondition(late.event(monday) == nil && late.event(week)?.bucket == 6)
    print("PASS: daily, Monday-based weekly and monthly buckets across daylight saving time")
}
