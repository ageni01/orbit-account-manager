import Foundation
import OrbitCore

/// 同卷交换完整的 Claude Desktop 用户目录。只检查身份元数据，不解析 Cookie 或聊天记录。
/// 各槽位用随机名称，按目录里的实际账号查找，异常退出后也无需猜测哪个目录属于谁。
package struct DesktopProfiles {
    package init(live: URL, store: URL) {
        self.live = live
        self.store = store
    }

    package let live: URL
    package let store: URL
    struct Metadata: Decodable { let lastKnownAccountUuid: String? }
    package func identity(_ url: URL) throws -> String? {
        let config = url.appendingPathComponent("config.json")
        guard FileManager.default.fileExists(atPath: config.path) else { return nil }
        return try JSONDecoder().decode(Metadata.self, from: Data(contentsOf: config)).lastKnownAccountUuid?
            .lowercased()
    }
    package func switchTo(_ uuid: String, isClosed: () -> Bool) throws {
        let fm = FileManager.default
        guard UUID(uuidString: uuid) != nil, isClosed() else { throw HubError("请先完全退出 Claude Desktop") }
        try fm.createDirectory(
            at: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try live.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw HubError("不支持符号链接目录")
        }
        let old = try identity(live)
        if old == uuid.lowercased() { return }
        let dirs = try fm.contentsOfDirectory(at: store, includingPropertiesForKeys: nil)
        let target = try dirs.first { url in
            guard UUID(uuidString: url.lastPathComponent) != nil,
                try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
            else { return false }
            return try identity(url) == uuid.lowercased()
        }
        let slot = target ?? store.appendingPathComponent(UUID().uuidString)
        if target == nil {
            try fm.createDirectory(
                at: slot, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        guard isClosed(), try identity(live) == old else { throw HubError("客户端状态已发生变化") }
        func exchange() throws {
            guard renamex_np(live.path, slot.path, UInt32(RENAME_SWAP)) == 0 else {
                throw HubError("无法交换配置目录，需位于同一支持原子交换的卷")
            }
        }
        try exchange()
        do {
            guard try identity(slot) == old, try identity(live) == (target == nil ? nil : uuid.lowercased()) else {
                throw HubError("切换后身份不符")
            }
        } catch {
            if isClosed() { try exchange() }
            throw error
        }
    }
}
