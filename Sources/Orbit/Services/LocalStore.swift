import Foundation
import OrbitAdapters

/// 工作台的本机元数据目录。渠道密钥和官方登录副本由独立的钥匙串服务保管。
enum LocalStore {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let dir = home.appendingPathComponent("Library/Application Support/OrbitNative")
    static func load<T: Decodable>(_ name: String, fallback: T) -> T {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return fallback }
        return (try? JSONDecoder().decode(T.self, from: data)) ?? fallback
    }
    static func save<T: Encodable>(_ value: T, _ name: String) throws {
        try PrivateFile.write(JSONEncoder().encode(value), to: dir.appendingPathComponent(name))
    }
}
