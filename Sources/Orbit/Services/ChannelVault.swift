import Foundation
import OrbitCore
import Security

/// 渠道密钥与官方登录副本使用不同的钥匙串服务名。配置文件只保存渠道 ID。
enum ChannelVault {
    private static func query(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.orbit.channel",
            kSecAttrAccount as String: id.uuidString,
        ]
    }
    static func put(_ key: String, id: UUID) throws {
        var args = query(id)
        args[kSecValueData as String] = Data(key.utf8)
        guard SecItemAdd(args as CFDictionary, nil) == errSecSuccess else { throw HubError("钥匙串保存失败，未添加渠道") }
    }
    static func read(_ id: UUID) throws -> String {
        var args = query(id)
        args[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(args as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data, let value = String(data: data, encoding: .utf8)
        else { throw HubError("无法读取渠道密钥") }
        return value
    }
    static func remove(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw HubError("钥匙串删除失败") }
    }
}
