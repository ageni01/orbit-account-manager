import Foundation
import OrbitCore

/// 仅接受同一个 Claude 账号的新鲜缓存。CLI 授权与进程管理留给平台层。
extension LimitSample {
    package static func claude(_ data: Data, uuid: String, now: Date = Date()) throws -> Self {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let cache = object["cachedUsageUtilization"] as? [String: Any],
            cache["accountUuid"] as? String == uuid,
            let ms = cache["fetchedAtMs"] as? Double,
            (-30...660).contains(now.timeIntervalSince1970 - ms / 1000),
            let usage = cache["utilization"] as? [String: Any]
        else { throw HubError("Claude 额度缓存缺失、过期或身份不符") }
        var result: [Window] = []
        for key in ["five_hour", "seven_day", "seven_day_sonnet", "seven_day_opus", "seven_day_oauth_apps"] {
            guard let entry = usage[key] as? [String: Any], let used = entry["utilization"] as? Double else {
                continue
            }
            let labels = [
                "five_hour": "5 小时", "seven_day": "每周", "seven_day_sonnet": "Sonnet 每周",
                "seven_day_opus": "Opus 每周",
            ]
            result.append(
                Window(
                    name: labels[key] ?? key, percent: Int((100 - min(100, max(0, used))).rounded()),
                    reset: parseDate(entry["resets_at"])))
        }
        guard !result.isEmpty else { throw HubError("此 Claude 套餐未提供用量窗口") }
        return Self(read: Date(timeIntervalSince1970: ms / 1000), windows: result)
    }
}
