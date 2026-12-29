import Foundation

/// CLI 各自拼接固定的请求路径。编辑预览和实际启动必须共用同一份解析结果。
package struct EndpointAddress: Equatable {
    package let base: String
    package let host: String
    package let request: String?
    package let isLoopback: Bool

    package init(_ input: String, kind: Endpoint.Kind) throws {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace }), !raw.contains("\\"),
            raw.rangeOfCharacter(from: .controlCharacters) == nil,
            let parts = URLComponents(string: raw, encodingInvalidCharacters: false),
            let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let hostname = parts.encodedHost, !hostname.isEmpty, !hostname.contains("%"), parts.url != nil,
            parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
            parts.port.map({ (1...65535).contains($0) }) ?? true
        else { throw HubError("请填写完整的 HTTP 或 HTTPS 地址，不含账号、密钥、查询参数或片段。") }

        host = hostname + (parts.port.map { ":\($0)" } ?? "")
        let origin = scheme + "://" + host
        // Foundation 对超出 Int 范围的端口也会返回 nil，不能悄悄改为默认端口。
        let authority = raw.dropFirst(scheme.count + 3).prefix { $0 != "/" }
        guard authority == host,
            parts.path.split(separator: "/").allSatisfy({ $0 != "." && $0 != ".." }),
            !parts.percentEncodedPath.contains("//"), parts.path.rangeOfCharacter(from: .controlCharacters) == nil,
            !parts.percentEncodedPath.lowercased().contains("%2f"), !parts.path.contains("\\")
        else { throw HubError("请检查主机、端口和路径，避免空端口、前导零、重复斜线或相对路径。") }
        isLoopback = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(hostname.lowercased())

        if kind.proxy {
            guard scheme == kind.rawValue.lowercased(), parts.port != nil,
                parts.path.isEmpty || parts.path == "/"
            else { throw HubError("代理需要匹配所选协议并指定端口，例如 http://127.0.0.1:7890。") }
            base = origin
            request = nil
            return
        }

        guard scheme == "https" || isLoopback else {
            throw HubError("远程中转站需要 HTTPS，HTTP 仅用于本机回环地址。")
        }
        var path = parts.percentEncodedPath
        if path.hasSuffix("/") { path.removeLast() }
        let lower = path.lowercased()
        guard !lower.hasSuffix("/chat/completions"), !lower.hasSuffix("/completions") else {
            throw HubError("不支持 Chat Completions 自动转换。请向中转站确认是否提供 Responses 或 Messages 接口。")
        }
        let suffix: String
        switch kind {
        case .responses:
            guard !lower.hasSuffix("/messages") else {
                throw HubError("这是 Messages 接口。请切换到 Claude Code，或填写 Codex 的 Responses 地址。")
            }
            suffix = "/responses"
            if path.hasSuffix(suffix) { path.removeLast(suffix.count) }
        case .messages:
            guard !lower.hasSuffix("/responses") else {
                throw HubError("这是 Responses 接口。请切换到 Codex CLI，或填写 Claude 的 Messages 地址。")
            }
            suffix = "/v1/messages"
            if path.hasSuffix(suffix) {
                path.removeLast(suffix.count)
            } else if path.hasSuffix("/v1") {
                path.removeLast(3)
            } else if lower.hasSuffix("/messages") {
                throw HubError("Claude Code 会追加 /v1/messages，请填写中转站根地址或完整的 /v1/messages 地址。")
            }
        case .http, .https:
            throw HubError("请选择中转站协议。")
        }
        // 基础地址会再次从磁盘读取。保存前剥离接口后缀，再检查一次，确保解析结果可重复使用。
        let normalized = path.lowercased()
        guard !["/responses", "/messages", "/completions", "/v1/v1"].contains(where: normalized.hasSuffix),
            kind != .messages || !normalized.hasSuffix("/v1")
        else { throw HubError("接口路径重复，请检查基础地址。") }
        base = origin + path
        request = base + suffix
    }
}
