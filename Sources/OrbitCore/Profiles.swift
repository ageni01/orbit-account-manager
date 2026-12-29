import Foundation

/// 对外配置只描述允许传入工具的参数。拒绝任意命令、环境变量注入和 URL 中的密钥。
package struct Endpoint: Codable, Identifiable, Equatable {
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

    package var authentication: String {
        kind == .responses || bearer ? "Bearer" : "x-api-key"
    }

    package func location() throws -> EndpointAddress {
        try EndpointAddress(address, kind: kind)
    }

    package func validate() throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, name == trimmed, name.rangeOfCharacter(from: .controlCharacters) == nil,
            ![Routing.defaultRoute, Routing.direct].contains(name)
        else { throw HubError("请填写可辨认的名称，不能使用“工具默认”或“直连”。") }
        _ = try location()
        guard !kind.proxy else { return }
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !model.contains(where: { $0.isWhitespace }), model.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw HubError("请填写中转站提供的模型 ID，不能包含空格或换行。") }
        guard (5...600).contains(timeout), (0...5).contains(retries),
            ["low", "medium", "high", "xhigh"].contains(effort)
        else { throw HubError("请检查超时、重试次数和推理强度。") }
    }

    /// 密钥留在钥匙串。编辑模型和别名无需展示旧值，但不允许将旧密钥转发给新地址。
    package func canReuseKey(from original: Endpoint) -> Bool {
        guard let previous = try? original.credentialScope(), let next = try? credentialScope()
        else { return false }
        return previous == next
    }

    /// 与密钥一起写入钥匙串，仅包含密钥可用的目标。文件中的 ID 一致也不能替代此校验。
    package struct CredentialScope: Codable, Equatable {
        let base: String
        let kind: Kind
        let authentication: String
    }

    package func credentialScope() throws -> CredentialScope {
        guard !kind.proxy else { throw HubError("网络代理没有中转站密钥。") }
        return CredentialScope(base: try location().base, kind: kind, authentication: authentication)
    }

    package func verifyStoredScope(_ data: Data?) throws {
        // 旧版保存的条目没有通用属性。保持可读，用户再次填写密钥时写入目标信息。
        guard let data, !data.isEmpty else { return }
        guard let stored = try? JSONDecoder().decode(CredentialScope.self, from: data),
            try credentialScope() == stored
        else { throw HubError("密钥与当前中转地址或认证方式不符，已停止启动。请核对地址并重新保存密钥。") }
    }

    package static func validateKey(_ key: String) throws {
        guard !key.isEmpty, !key.contains(where: { $0.isWhitespace }),
            key.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw HubError("请输入原始密钥，不含 Bearer 前缀、空格或换行。") }
    }
}

/// 延续旧版按服务排序的 JSON 布局。所有读写通过同一套解析与校验，避免切换了工具却复用另一家的密钥。
package struct Routing: Codable, Equatable {
    package static let defaultRoute = "工具默认"
    package static let direct = "直连"
    package init() {}

    package var endpoints: [Endpoint] = []
    package var routes = Service.allCases.map { _ in defaultRoute }
    package var proxies = Service.allCases.map { _ in direct }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        endpoints = try values.decode([Endpoint].self, forKey: .endpoints)
        routes = try values.decode([String].self, forKey: .routes)
        proxies = try values.decode([String].self, forKey: .proxies)
        try checkStructure()
    }

    package func checkStructure() throws {
        guard routes.count == Service.allCases.count, proxies.count == Service.allCases.count,
            Set(endpoints.map(\.name)).count == endpoints.count, Set(endpoints.map(\.id)).count == endpoints.count,
            !endpoints.contains(where: { [Self.defaultRoute, Self.direct].contains($0.name) })
        else { throw HubError("渠道配置不完整或名称重复，已停止加载以保护原配置。") }
    }

    package func options(_ service: Service) -> [String] {
        [Self.defaultRoute] + endpoints.filter { $0.kind.tool == service }.map(\.name)
    }
    package var nodes: [String] { [Self.direct] + endpoints.filter { $0.kind.proxy }.map(\.name) }
    package func selection(for service: Service, proxy: Bool = false) -> String {
        let values = proxy ? proxies : routes
        guard let index = Service.allCases.firstIndex(of: service), values.indices.contains(index) else {
            return proxy ? Self.direct : Self.defaultRoute
        }
        return values[index]
    }

    package mutating func select(_ name: String, for service: Service, proxy: Bool = false) throws {
        try checkStructure()
        guard service != .ag, let index = Service.allCases.firstIndex(of: service),
            (proxy ? nodes : options(service)).contains(name)
        else { throw HubError("此配置不适用于所选工具。") }
        if proxy { proxies[index] = name } else { routes[index] = name }
    }

    package mutating func reset(_ service: Service? = nil) {
        for (index, item) in Service.allCases.enumerated() where service == nil || service == item {
            if routes.indices.contains(index) { routes[index] = Self.defaultRoute }
            if proxies.indices.contains(index) { proxies[index] = Self.direct }
        }
    }

    /// 列表、菜单和终端使用同一条选择规则。缺失或不匹配的选项不能静默改用默认账号。
    package func resolve(_ service: Service) throws -> SessionRoute {
        try checkStructure()
        let route = selection(for: service)
        let node = selection(for: service, proxy: true)
        let channel = endpoints.first { $0.name == route && $0.kind.tool == service }
        let proxy = endpoints.first { $0.name == node && $0.kind.proxy }
        guard channel != nil || route == Self.defaultRoute, proxy != nil || node == Self.direct else {
            throw HubError("所选渠道或代理不存在，请重新选择或恢复默认。")
        }
        return try SessionRoute(service: service, channel: channel, proxy: proxy)
    }

    /// 使用新 UUID 暂存替换的密钥。旧凭据在配置写入成功后才清理，重命名会同步更新已选工具。
    package func saving(_ draft: Endpoint, replacing original: Endpoint?, replaceKey: Bool, selectNow: Bool) throws
        -> Self
    {
        try checkStructure()
        try draft.validate()
        var next = self
        var item = draft
        item.address = try item.location().base
        guard !endpoints.contains(where: { $0.name == item.name && $0.id != original?.id }) else {
            throw HubError("名称已存在，请换一个名称。")
        }
        if let original {
            guard let index = endpoints.firstIndex(of: original), item.kind.tool == original.kind.tool,
                item.kind.proxy == original.kind.proxy
            else { throw HubError("原配置已变化，请重新打开编辑窗口。") }
            guard item.kind.proxy || replaceKey || item.canReuseKey(from: original) else {
                throw HubError("地址或认证方式已变化，请重新输入该中转站的密钥。")
            }
            item.id = replaceKey ? UUID() : original.id
            next.endpoints[index] = item
            next.routes = routes.map { $0 == original.name ? item.name : $0 }
            next.proxies = proxies.map { $0 == original.name ? item.name : $0 }
        } else {
            guard item.kind.proxy || replaceKey else { throw HubError("请填写中转站密钥。") }
            next.endpoints.append(item)
        }
        try next.checkStructure()
        if selectNow, let tool = item.kind.tool { try next.select(item.name, for: tool) }
        return next
    }

    package mutating func remove(_ endpoint: Endpoint) {
        guard endpoints.contains(endpoint) else { return }
        endpoints.removeAll { $0.id == endpoint.id }
        routes = routes.map { $0 == endpoint.name ? Self.defaultRoute : $0 }
        proxies = proxies.map { $0 == endpoint.name ? Self.direct : $0 }
    }
}
