import Foundation

/// 不含密钥的启动快照。界面预览、终端复核、用量归类共享服务选择和渠道标识。
package struct SessionRoute: Equatable, Codable {
    package let service: Service
    package let channel: Endpoint?
    package let proxy: Endpoint?

    package init(service: Service, channel: Endpoint?, proxy: Endpoint?) throws {
        guard service != .ag else { throw HubError("Antigravity 暂不支持指定中转站和启动代理。") }
        if let channel {
            try channel.validate()
            guard channel.kind.tool == service else { throw HubError("渠道协议与工具不匹配。") }
        }
        if let proxy {
            try proxy.validate()
            guard proxy.kind.proxy else { throw HubError("代理类型错误。") }
            // 远程代理会在它自己的主机上解析 localhost，并可能看到明文 HTTP 请求。
            if let channel, try channel.location().isLoopback, try !proxy.location().isLoopback {
                throw HubError("本机中转站请使用直连或本机代理，不能交给远程代理。")
            }
        }
        self.service = service
        self.channel = channel
        self.proxy = proxy
    }

    package var title: String {
        switch (channel != nil, proxy != nil) {
        case (false, false): "工具默认"
        case (false, true): "仅网络代理"
        case (true, false): "中转直连"
        case (true, true): "中转 + 代理"
        }
    }

    package func verify(against routing: Routing) throws {
        guard try routing.resolve(service) == self else {
            throw HubError("确认后渠道、代理或模型已变化，已停止启动。请重新核对。")
        }
    }

    /// 每个中转站使用独立的配置，避免和原有 CLI 的同名 provider 或订阅账号共用身份。
    package static func codexProvider(_ id: UUID) -> String {
        "orbit_" + id.uuidString.lowercased()
    }

    package static func isCodexRelay(_ provider: String) -> Bool {
        if provider == "orbit" { return true }  // 兼容旧版日志。
        return provider.hasPrefix("orbit_") && UUID(uuidString: String(provider.dropFirst(6))) != nil
    }

    package static func claudeRelayRoot(_ profiles: URL) -> URL {
        profiles.appendingPathComponent("Relays", isDirectory: true)
    }

    package static func claudeRelayFolder(_ profiles: URL, id: UUID) -> URL {
        claudeRelayRoot(profiles).appendingPathComponent(id.uuidString, isDirectory: true)
    }
}
