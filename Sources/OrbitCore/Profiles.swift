import Foundation

/// 对外配置只描述允许传入工具的参数。拒绝任意命令、环境变量注入和 URL 中的密钥。
package struct Endpoint: Codable, Identifiable {
    package init(
        name: String, kind: Kind, address: String, model: String, timeout: Int, retries: Int, bearer: Bool,
        effort: String
    ) {
        self.name = name
        self.kind = kind
        self.address = address
        self.model = model
        self.timeout = timeout
        self.retries = retries
        self.bearer = bearer
        self.effort = effort
    }

    package enum Kind: String, Codable, CaseIterable {
        case responses = "OpenAI Responses"
        case messages = "Anthropic Messages"
        case http = "HTTP"
        case https = "HTTPS"
        package var proxy: Bool { self == .http || self == .https }
        package var tool: Service? { self == .responses ? .codex : self == .messages ? .claude : nil }
    }
    package var id = UUID()
    package var name: String
    package var kind: Kind
    package var address: String
    package var model: String
    package var timeout: Int
    package var retries: Int
    package var bearer: Bool
    package var effort: String
    package func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !["工具默认", "直连"].contains(name),
            let parts = URLComponents(string: address), let host = parts.host, !host.isEmpty,
            ["http", "https"].contains(parts.scheme ?? ""), parts.user == nil, parts.password == nil,
            parts.query == nil, parts.fragment == nil, parts.url != nil,
            (5...600).contains(timeout), (0...5).contains(retries),
            ["low", "medium", "high", "xhigh"].contains(effort),
            !address.contains(where: { $0.isWhitespace }), !model.contains(where: { $0.isNewline })
        else {
            throw HubError("请检查名称、完整 URL 和参数。地址中不能包含凭据或查询字符串。")
        }
        if kind.proxy {
            guard parts.scheme == kind.rawValue.lowercased(), let port = parts.port, (1...65535).contains(port),
                parts.path == "" || parts.path == "/"
            else { throw HubError("代理需指定匹配协议和端口，如 http://127.0.0.1:7890") }
        } else {
            guard parts.scheme == "https" || ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else {
                throw HubError("远程渠道必须使用 HTTPS")
            }
            guard !model.isEmpty else { throw HubError("请输入模型名称") }
        }
    }
}

package struct Routing: Codable {
    package init() {
    }

    package var endpoints: [Endpoint] = []
    package var routes = Service.allCases.map { _ in "工具默认" }
    package var proxies = Service.allCases.map { _ in "直连" }
    package func options(_ service: Service) -> [String] {
        ["工具默认"] + endpoints.filter { $0.kind.tool == service }.map(\.name)
    }
    package var nodes: [String] { ["直连"] + endpoints.filter { $0.kind.proxy }.map(\.name) }
    package var channels: [String] { ["工具默认"] + endpoints.filter { !$0.kind.proxy }.map(\.name) }
    package mutating func reset(_ service: Service? = nil) {
        for (i, s) in Service.allCases.enumerated() where service == nil || service == s {
            routes[i] = "工具默认"
            proxies[i] = "直连"
        }
    }
    package mutating func remove(_ endpoint: Endpoint) {
        endpoints.removeAll { $0.id == endpoint.id }
        for i in routes.indices {
            if routes[i] == endpoint.name { routes[i] = "工具默认" }
            if proxies[i] == endpoint.name { proxies[i] = "直连" }
        }
    }
}

/// 生成独立进程的参数表。密钥只进入目标进程环境，绝不拼接进 shell 命令。
package struct LaunchPlan {
    package var arguments: [String] = []
    package var environment: [String: String] = [:]
    package init(service: Service, channel: Endpoint?, proxy: Endpoint?, key: String?) throws {
        guard service != .ag else { throw HubError("当前版本不支持反重力自定义启动") }
        if let proxy {
            try proxy.validate()
            guard proxy.kind.proxy else { throw HubError("代理类型错误") }
            for k in ["HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"] { environment[k] = proxy.address }
        }
        guard let channel else { return }
        try channel.validate()
        guard channel.kind.tool == service, let key, !key.isEmpty else { throw HubError("渠道协议或钥匙串凭据无效") }
        if service == .claude {
            environment[channel.bearer ? "ANTHROPIC_AUTH_TOKEN" : "ANTHROPIC_API_KEY"] = key
            environment["ANTHROPIC_BASE_URL"] = channel.address
            environment["ANTHROPIC_MODEL"] = channel.model
            environment["API_TIMEOUT_MS"] = String(channel.timeout * 1000)
        } else {
            environment["ORBIT_PROVIDER_KEY"] = key
            let provider = "model_providers.orbit."
            // 字符串经 JSON 转义作为 TOML 基本字符串，模型名和 URL 不能新增配置项。
            func quoted(_ text: String) throws -> String {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .withoutEscapingSlashes
                return String(decoding: try encoder.encode(text), as: UTF8.self)
            }
            let settings = [
                "model_provider=\"orbit\"", "model=" + (try quoted(channel.model)),
                "model_reasoning_effort=" + (try quoted(channel.effort)),
                provider + "name=\"Orbit\"", provider + "base_url=" + (try quoted(channel.address)),
                provider + "env_key=\"ORBIT_PROVIDER_KEY\"", provider + "wire_api=\"responses\"",
                provider + "requires_openai_auth=false", provider + "request_max_retries=\(channel.retries)",
                provider + "stream_idle_timeout_ms=\(channel.timeout*1000)",
            ]
            arguments = settings.flatMap { ["-c", $0] }
        }
    }
}
