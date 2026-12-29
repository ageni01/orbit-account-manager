import Foundation
import OrbitCore
import Security

/// 渠道密钥与官方登录副本使用不同的钥匙串服务名。磁盘配置不包含密钥。
enum ChannelVault {
    private static func query(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.orbit.channel",
            kSecAttrAccount as String: id.uuidString,
        ]
    }
    static func put(_ key: String, for endpoint: Endpoint) throws {
        var args = query(endpoint.id)
        args[kSecAttrGeneric as String] = try JSONEncoder().encode(endpoint.credentialScope())
        args[kSecValueData as String] = Data(key.utf8)
        guard SecItemAdd(args as CFDictionary, nil) == errSecSuccess else { throw HubError("钥匙串保存失败，未添加渠道") }
    }
    static func read(_ endpoint: Endpoint) throws -> String {
        var args = query(endpoint.id)
        args[kSecReturnData as String] = true
        args[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(args as CFDictionary, &result) == errSecSuccess,
            let attributes = result as? [String: Any],
            let data = attributes[kSecValueData as String] as? Data,
            let value = String(data: data, encoding: .utf8)
        else { throw HubError("无法读取渠道密钥") }
        try endpoint.verifyStoredScope(attributes[kSecAttrGeneric as String] as? Data)
        return value
    }
    static func remove(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw HubError("钥匙串删除失败") }
    }
}
