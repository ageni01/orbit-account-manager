import Foundation
import OrbitCore

/// 配置文件只包含公开的连接参数。通过注入钥匙串操作，让文件保存失败与密钥回退可独立测试。
package struct RouteStore {
    package let file: URL
    package init(file: URL) {
        self.file = file
    }

    package func load() throws -> Routing {
        do {
            return try JSONDecoder().decode(Routing.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return Routing()
        } catch {
            throw HubError("无法读取渠道配置。请检查 routes.json 的权限和格式，原文件已保留。")
        }
    }

    /// 先新增独立密钥，原子发布配置后才删除旧钥匙串条目。
    /// 已提交但未能清理旧条目时返回提醒，不能让 UI 误以为保存失败。
    package func save(
        _ next: Routing, replacing previous: Routing, key: String?,
        insert: (String, Endpoint) throws -> Void, remove: (UUID) throws -> Void
    ) throws -> String? {
        try next.checkStructure()
        try previous.checkStructure()
        let old = Dictionary(
            uniqueKeysWithValues: previous.endpoints.filter { !$0.kind.proxy }.map { ($0.id, $0) })
        let new = Dictionary(uniqueKeysWithValues: next.endpoints.filter { !$0.kind.proxy }.map { ($0.id, $0) })
        let created = new.keys.filter { old[$0] == nil }
        let retired = old.keys.filter { new[$0] == nil }
        guard created.count <= 1, (key != nil) == !created.isEmpty else { throw HubError("渠道密钥与本次更改不匹配。") }
        for (id, endpoint) in new {
            if let prior = old[id], prior != endpoint, !endpoint.canReuseKey(from: prior) {
                throw HubError("中转地址或认证方式已更改，不能沿用旧密钥。")
            }
        }
        let bytes = try JSONEncoder().encode(next)
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(
            directory.appendingPathComponent(".orbit-routes.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw HubError("无法锁定渠道配置。") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw HubError("另一个窗口正在保存渠道配置。") }
        guard try load() == previous else { throw HubError("配置已在其他位置更改，请重新载入后再试。") }
        if let id = created.first, let endpoint = new[id], let key {
            try Endpoint.validateKey(key)
            try insert(key, endpoint)
        }
        do {
            guard try load() == previous else { throw HubError("保存期间渠道已变化，请重新载入。") }
            try PrivateFile.write(bytes, to: file)
        } catch {
            if let id = created.first {
                do { try remove(id) } catch { throw HubError("配置未提交，新增密钥未能清理，请检查钥匙串。") }
            }
            throw error
        }
        for id in retired {
            do { try remove(id) } catch { return "配置已保存。一个不再使用的渠道密钥未能从钥匙串删除，请手动核对。" }
        }
        return nil
    }
}
