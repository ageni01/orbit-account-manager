import Foundation

package enum Service: String, Codable, CaseIterable, Identifiable {
    case codex = "Codex"
    case claude = "Claude"
    case ag = "Antigravity"
    package var id: String { rawValue }
}

/// nil 表示缺少额度信息，不能等同于余额为零。
package struct Account: Identifiable, Codable {
    package init(
        service: Service, email: String, alias: String, plan: String, quota: Int? = nil, weekly: Int? = nil,
        reset: String, current: Bool = false, source: String = "本地记录", canSwitch: Bool = false,
        externalID: String? = nil
    ) {
        self.service = service
        self.email = email
        self.alias = alias
        self.plan = plan
        self.quota = quota
        self.weekly = weekly
        self.reset = reset
        self.current = current
        self.source = source
        self.canSwitch = canSwitch
        self.externalID = externalID
    }

    package var id = UUID()
    package let service: Service
    /// 邮箱用于辨认登录身份，重命名不会更改邮箱或内部 ID。
    package var email: String
    package var alias: String
    package var identity: String { alias.isEmpty ? email : alias + " · " + email }
    package mutating func rename(_ value: String) {
        alias = value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 只检查邮箱形状。登录身份还需要由对应的服务适配器核验。
    package static func validEmail(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && !email.contains(where: { $0.isWhitespace })
            && parts[1].contains(".")
            && !parts[1].split(separator: ".", omittingEmptySubsequences: false).contains("")
    }
    package var plan: String
    /// 保存服务端的原始套餐标识，显示时统一拼写，便于搜索和跨平台复用。
    package var displayPlan: String {
        guard service == .codex else { return plan }
        switch plan.lowercased() {
        case "prolite", "pro_lite", "pro-lite": return "Pro Lite"
        case "free", "plus", "pro", "team", "business", "enterprise", "edu", "go": return plan.capitalized
        default: return plan
        }
    }
    package var workspaceSuffix: String? {
        guard service == .codex, let externalID, !externalID.isEmpty else { return nil }
        return "工作区 ID · " + (externalID.count > 8 ? "…" + externalID.suffix(8) : externalID)
    }
    package var quota: Int?
    package var weekly: Int?
    package var reset: String
    package var current = false
    package var source = "本地记录"
    package var canSwitch = false
    package var synced: Date?
    package var quotaLabel: String?
    package var otherLabel: String?
    package var externalID: String?
    package var low: Bool { [quota, weekly].compactMap { $0 }.contains { $0 <= 20 } }
}

extension Array where Element == Account {
    /// 仅在适配器核验身份后更新当前标记。能否查询额度和是否已登录是两个独立状态。
    package mutating func selectAccount(_ id: UUID, for service: Service) -> Bool {
        guard contains(where: { $0.service == service && $0.id == id }) else { return false }
        for i in indices where self[i].service == service {
            self[i].current = self[i].id == id
        }
        return true
    }
}
