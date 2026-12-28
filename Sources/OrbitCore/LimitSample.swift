import Foundation

/// 不将 CLI 返回的原文、令牌、服务端错误体放入界面或缓存。
package struct LimitSample: Codable {
    package init(read: Date, windows: [Window]) {
        self.read = read
        self.windows = windows
    }

    package struct Window: Codable {
        package init(name: String, percent: Int, reset: Date?) {
            self.name = name
            self.percent = percent
            self.reset = reset
        }

        package let name: String
        package let percent: Int
        package let reset: Date?
    }
    package let read: Date
    package let windows: [Window]
    package var available: [Window] { windows.filter { ($0.reset ?? .distantFuture) > Date() } }
    package func display(_ account: inout Account) {
        account.synced = read
        let live = available
        account.quota = nil
        account.weekly = nil
        guard let first = live.first else {
            account.reset = "缓存已过期"
            return
        }
        account.quota = first.percent
        account.quotaLabel = first.name
        account.weekly = live.dropFirst().first?.percent
        account.otherLabel = live.dropFirst().first?.name ?? "其他"
        account.reset = first.reset?.formatted(.dateTime.month().day().hour().minute()) ?? "未知"
    }
    package static func parseDate(_ value: Any?) -> Date? {
        guard let raw = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}
