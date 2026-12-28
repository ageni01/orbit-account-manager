import Foundation
import OrbitCore

/// 仅允许请求固定的 ChatGPT 端点。拒绝跳转，不让授权头流入用户自定义服务。
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

package struct CodexQuota: Decodable {
    struct Window: Decodable {
        let used_percent: Double
        let limit_window_seconds: Int?
        let reset_at: Double?
        var remaining: Int { Int((100 - min(100, max(0, used_percent))).rounded()) }
        var label: String {
            guard let seconds = limit_window_seconds else { return "额度" }
            if seconds == 604800 { return "每周" }
            if seconds > 0 && seconds % 86400 == 0 { return "\(seconds/86400) 天" }
            return seconds % 3600 == 0 ? "\(seconds/3600) 小时" : "\(seconds/60) 分钟"
        }
    }
    struct Limits: Decodable { let primary_window, secondary_window: Window? }
    let rate_limit: Limits?
    let plan_type: String?
    let email, account_id: String?

    /// 手动查询、自动查询和切换前的校验共用一次解析。只保留套餐与额度窗口。
    package func snapshot(for account: Account, now: Date = Date()) throws -> (plan: String, sample: LimitSample) {
        guard account.service == .codex,
            email == nil || email?.caseInsensitiveCompare(account.email) == .orderedSame,
            account_id == nil || account_id == account.externalID
        else {
            throw HubError("官方返回的邮箱或工作区与目标账号不一致")
        }
        let windows = [rate_limit?.primary_window, rate_limit?.secondary_window].compactMap { $0 }.map {
            LimitSample.Window(
                name: $0.label, percent: $0.remaining, reset: $0.reset_at.map { Date(timeIntervalSince1970: $0) })
        }
        guard !windows.isEmpty else { throw HubError("服务未返回额度") }
        return (plan_type ?? account.plan, LimitSample(read: now, windows: windows))
    }
    package static func fetch(_ token: Switcher.Tokens) async throws -> Self {
        var request = URLRequest(
            url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!, timeoutInterval: 12)
        request.setValue("Bearer " + token.access_token, forHTTPHeaderField: "Authorization")
        request.setValue(token.account_id, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw HubError(status == 401 ? "登录过期，请重新登录" : "额度请求失败 · \(status)") }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}
