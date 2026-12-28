import Foundation
import OrbitCore

/// agy 的额度响应没有邮箱。用同一官方 CLI 在查询前后核验登录，避免将 A 的额度写到 B。
/// 登录方式只用于消除旧版与统一版重复记录的歧义，不能代替用户身份。
package struct AntigravityQuota {
    package init(execute: @escaping (Command) async throws -> Data, slot: @escaping () -> String) {
        self.execute = execute
        self.slot = slot
    }

    package enum Command {
        case loginStatus, usage
        package var arguments: [String] {
            switch self {
            case .loginStatus: return ["login", "--status"]
            case .usage: return ["usage", "--json"]
            }
        }
    }

    package struct Login: Equatable {
        package let email: String
        package let slot: String

        package init(email: String, slot: String) {
            self.email = email
            self.slot = slot
        }

        package func match(in accounts: [Account]) -> Account? {
            let same = accounts.filter {
                $0.service == .ag && $0.email.caseInsensitiveCompare(email) == .orderedSame
            }
            if same.count == 1 { return same[0] }
            let exact = same.filter { $0.externalID == slot }
            return exact.count == 1 ? exact[0] : nil
        }

        /// 只接受一条明确的已登录记录，不从诊断日志、失败消息或其他输出中猜邮箱。
        package static func parse(_ output: Data, slot: String) throws -> Self {
            let line = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let pattern =
                #"(?i)^Signed[ \t]+in[ \t]+as[ \t]+([^\s()<>]+@[^\s()<>]+?)(?:[ \t]+\([^\r\n()]+\))?\.?$"#
            if let regex = try? NSRegularExpression(pattern: pattern),
                let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                let range = Range(match.range(at: 1), in: line)
            {
                let email = String(line[range]).lowercased()
                if Account.validEmail(email) { return Self(email: email, slot: slot) }
            }
            throw Failure.unknownIdentity
        }
    }

    package enum Failure: LocalizedError, Equatable {
        case signIn, unknownIdentity, wrongAccount, changed, timeout, limited, network, unavailable
        package var errorDescription: String? {
            switch self {
            case .signIn: return "反重力尚未登录或登录已过期。请在官方客户端登录后重试。"
            case .unknownIdentity: return "无法确认反重力登录邮箱。可通过“添加账号”只查看当前额度。"
            case .wrongAccount: return "当前反重力登录与所选账号不符。请用顶部仪表按钮刷新当前账号。"
            case .changed: return "查询期间反重力登录发生变化，已丢弃本次结果。请重新查询。"
            case .timeout: return "反重力查询超时，请检查网络后重试。"
            case .limited: return "反重力暂时限制查询频率，请稍后重试。"
            case .network: return "无法连接反重力服务，请检查网络或代理。"
            case .unavailable: return "反重力官方工具未能查询额度，请检查登录和服务状态。"
            }
        }

        /// 仅归类诊断信息。CLI 的原始输出可能包含邮箱、路径或认证信息。
        package static func classify(_ data: Data, command: Command) -> Self {
            let text = String(decoding: data.prefix(16_384), as: UTF8.self).lowercased()
            func has(_ values: [String]) -> Bool { values.contains { text.contains($0) } }
            if has(["429", "resource_exhausted", "too many requests", "rate limit"]) { return .limited }
            if has(["deadline exceeded", "timed out", "timeout"]) { return .timeout }
            if has([
                "network", "no such host", "connection refused", "dial tcp", "unavailable", "connection reset",
            ]) {
                return .network
            }
            if command == .loginStatus
                || has(["401", "unauthenticated", "invalid_grant", "not signed in", "not logged in", "agy login"])
            {
                return .signIn
            }
            return .unavailable
        }
    }

    private let execute: (Command) async throws -> Data
    private let slot: () -> String

    private func currentLogin() async throws -> Login {
        try Task.checkCancellation()
        let value = try await execute(.loginStatus)
        return try Login.parse(value, slot: slot())
    }

    /// 单独预览不需要识别邮箱，结果仅用于临时显示。
    package func preview() async throws -> LimitSample {
        let data = try await execute(.usage)
        try Task.checkCancellation()
        return try LimitSample.agy(data)
    }

    package func read(accounts: [Account], expected: UUID? = nil) async throws -> (
        account: Account?, sample: LimitSample
    ) {
        let before = try await currentLogin()
        let account = before.match(in: accounts)
        if let expected, account?.id != expected { throw Failure.wrongAccount }
        let sample = try await preview()
        guard try await currentLogin() == before else { throw Failure.changed }
        try Task.checkCancellation()
        return (account, sample)
    }
}

/// 保留官方返回的全部分组和窗口，不为缺失值补零。
extension LimitSample {
    package static func agy(_ data: Data) throws -> Self {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HubError("反重力官方工具返回了无法识别的数据")
        }
        guard json["status"] as? String == "SUCCESS" else {
            throw AntigravityQuota.Failure.classify(data, command: .usage)
        }
        guard let command = json["command"] as? [String: Any], let body = command["data"] as? [String: Any],
            let groups = body["groups"] as? [[String: Any]]
        else { throw HubError("反重力未返回可用的额度分组") }
        let modelNames = ["Gemini Models": "Gemini", "Claude and GPT models": "Claude / GPT"]
        let periods = ["weekly": "每周", "5h": "5 小时", "daily": "每日"]
        var windows: [Window] = []
        for group in groups {
            for item in group["buckets"] as? [[String: Any]] ?? [] {
                guard let fraction = item["remaining_fraction"] as? Double, (0...1).contains(fraction) else {
                    continue
                }
                let name =
                    (group["name"] as? String) ?? (item["name"] as? String) ?? (item["id"] as? String) ?? "模型"
                let groupName = modelNames[name] ?? name
                let period = item["window"] as? String ?? ""
                let reset = parseDate(item["reset_time"])
                let label = periods[period] ?? period
                windows.append(
                    Window(
                        name: label.isEmpty ? groupName : groupName + " " + label,
                        percent: Int((fraction * 100).rounded()),
                        reset: (reset?.timeIntervalSince1970 ?? 0) > 0 ? reset : nil))
            }
        }
        guard !windows.isEmpty else { throw HubError("未找到反重力可用的额度窗口") }
        return Self(read: Date(), windows: windows)
    }
}
