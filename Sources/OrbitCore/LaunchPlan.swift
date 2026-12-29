import Foundation

/// 生成独立进程的参数表。密钥只进入目标进程环境，绝不拼接进 shell 命令。
package struct LaunchPlan {
    package private(set) var arguments: [String] = []
    package private(set) var environment: [String: String] = [:]
    private let claudeRelay: Bool

    /// 仅覆盖本次 CLI 子进程。清除旧的代理和认证变量，避免同时发送两组认证头。
    package func merging(_ inherited: [String: String]) -> [String: String] {
        var result = inherited
        for key in [
            "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "all_proxy",
            "no_proxy", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL",
            "CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR", "ANTHROPIC_CUSTOM_HEADERS",
            "OPENAI_API_KEY", "OPENAI_BASE_URL", "CODEX_API_KEY", "ORBIT_PROVIDER_KEY",
        ] { result[key] = nil }
        if claudeRelay {
            // 旧环境中的云提供商选择、辅助模型和鉴权可能改变目的地址或与当前认证冲突。
            for key in inherited.keys where key.hasPrefix("ANTHROPIC_") {
                result[key] = nil
            }
            for key in [
                "CLAUDE_CODE_SUBAGENT_MODEL", "CLAUDE_CODE_API_KEY_HELPER_TTL_MS",
                "CLAUDE_CODE_API_KEY_FILE_DESCRIPTOR",
                "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
                "CLAUDE_CODE_USE_ANTHROPIC_AWS", "CLAUDE_CODE_USE_GATEWAY",
            ] {
                result[key] = nil
            }
        }
        result.merge(environment) { _, new in new }
        return result
    }

    package init(service: Service, channel: Endpoint?, proxy: Endpoint?, key: String?) throws {
        try self.init(route: SessionRoute(service: service, channel: channel, proxy: proxy), key: key)
    }

    package init(route: SessionRoute, key: String?) throws {
        let session = try SessionRoute(service: route.service, channel: route.channel, proxy: route.proxy)
        claudeRelay = session.service == .claude && session.channel != nil
        let proxy = session.proxy
        if let proxy {
            let address = try proxy.location().base
            for k in ["HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"] { environment[k] = address }
        }
        guard let channel = session.channel else { return }
        guard let key else { throw HubError("未找到渠道密钥，请编辑该渠道后重试。") }
        try Endpoint.validateKey(key)
        let base = try channel.location().base
        if claudeRelay {
            // 仅中转会话隔离用户和项目设置，避免 settings.json 的 env 覆盖已确认的目标。
            // 保留客户端的受管策略。CLI 仍会读取项目内容，请只打开信任的工作目录。
            arguments = ["--setting-sources", ""]
            environment[channel.bearer ? "ANTHROPIC_AUTH_TOKEN" : "ANTHROPIC_API_KEY"] = key
            environment["ANTHROPIC_BASE_URL"] = base
            environment["ANTHROPIC_MODEL"] = channel.model
            environment["API_TIMEOUT_MS"] = String(channel.timeout * 1000)
        } else {
            environment["ORBIT_PROVIDER_KEY"] = key
            let identifier = SessionRoute.codexProvider(channel.id)
            let provider = "model_providers." + identifier + "."
            // 字符串经 JSON 转义作为 TOML 基本字符串，模型名和 URL 不能新增配置项。
            func quoted(_ text: String) throws -> String {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .withoutEscapingSlashes
                return String(decoding: try encoder.encode(text), as: UTF8.self)
            }
            let settings = [
                "model_provider=" + (try quoted(identifier)), "model=" + (try quoted(channel.model)),
                "model_reasoning_effort=" + (try quoted(channel.effort)),
                provider + "name=\"Orbit\"", provider + "base_url=" + (try quoted(base)),
                provider + "env_key=\"ORBIT_PROVIDER_KEY\"", provider + "wire_api=\"responses\"",
                provider + "requires_openai_auth=false", provider + "request_max_retries=\(channel.retries)",
                provider + "stream_idle_timeout_ms=\(channel.timeout*1000)",
            ]
            arguments = settings.flatMap { ["-c", $0] }
        }
    }
}
