import AppKit
import Foundation
import OrbitAdapters
import OrbitCore
import Security

/// 系统授权由 Security 框架处理。拒绝授权时终止，不尝试读取其他存储位置。
struct KeySlot {
    let service: String
    let account: String
    var attributes: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
    static func saved(_ id: UUID) -> Self { Self(service: "local.orbit.account", account: id.uuidString) }
    static var agy: Self {
        let flag = LocalStore.home.appendingPathComponent(".gemini/antigravity-unified-session")
        return Self(
            service: "gemini",
            account: FileManager.default.fileExists(atPath: flag.path) ? "antigravity-unified" : "antigravity")
    }
    func read() throws -> Data {
        var query = attributes
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw HubError(status == errSecItemNotFound ? "尚未收录登录或官方客户端未登录" : "钥匙串读取未获授权（\(status)）")
        }
        return data
    }
    func write(_ value: Data, allowCreate: Bool = false) throws {
        let update = [kSecValueData as String: value]
        var status = SecItemUpdate(attributes as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound && allowCreate && service == "local.orbit.account" {
            var attributes = self.attributes
            attributes[kSecValueData as String] = value
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw HubError("钥匙串写入失败（\(status)）") }
    }
    func forget() throws {
        guard service == "local.orbit.account" else { throw HubError("不能删除客户端登录") }
        let result = SecItemDelete(attributes as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw HubError("无法移除工作台登录副本") }
    }
}

/// 只在用户点收录或确认切换时保存登录副本。外部登录变化时拒绝覆盖。
enum ManagedSession {
    static func capture(_ service: Service, accounts: [Account]) throws -> Account {
        let bytes: Data
        let email: String
        let external: String
        if service == .ag {
            let slot = KeySlot.agy
            bytes = try slot.read()
            email = try Identity.agy(bytes)
            external = slot.account
        } else {
            bytes = try Data(contentsOf: Switcher(home: LocalStore.home).auth)
            let login = try JSONDecoder().decode(Switcher.Login.self, from: bytes)
            guard let mail = Identity.email(login.tokens.id_token), Account.validEmail(mail) else {
                throw HubError("当前不是可识别的 Codex OAuth 登录")
            }
            email = mail
            external = login.tokens.account_id
        }
        // 用户明确重新收录时，同邮箱升级到统一登录仍沿用原始 ID、别名和额度历史。
        let existing: Account?
        if service == .ag {
            existing = AntigravityQuota.Login(email: email, slot: external).match(in: accounts)
            if existing == nil
                && accounts.contains(where: {
                    $0.service == .ag && $0.email.caseInsensitiveCompare(email) == .orderedSame
                })
            {
                throw HubError("此邮箱有多条反重力记录，无法确认要更新的副本。请先核对账号列表。")
            }
        } else {
            existing = accounts.first {
                $0.service == service && $0.email.caseInsensitiveCompare(email) == .orderedSame
                    && ($0.externalID == external || $0.externalID == nil)
            }
        }
        var a =
            existing
            ?? Account(service: service, email: email, alias: "", plan: "官方登录", reset: "未查询")
        a.source = "工作台钥匙串"
        a.externalID = external
        a.canSwitch = true
        a.current = true
        try KeySlot.saved(a.id).write(bytes, allowCreate: true)
        return a
    }
    static func codex(_ account: Account) throws -> Switcher.Tokens {
        let bytes = try KeySlot.saved(account.id).read()
        let login = try JSONDecoder().decode(Switcher.Login.self, from: bytes)
        guard login.tokens.belongs(to: account) else { throw HubError("Codex 身份不匹配") }
        return login.tokens
    }
    // 查询额度使用官方 CLI 的邮箱验证。交换凭据仍严格要求相同的钥匙串条目类型。
    static func switchAgy(_ target: Account, accounts: [Account]) throws {
        let slot = KeySlot.agy
        guard target.externalID == slot.account else { throw HubError("反重力登录类型发生变化，请重新收录") }
        let original = try slot.read()
        let next = try KeySlot.saved(target.id).read()
        let currentMail = try Identity.agy(original)
        guard try Identity.agy(next) == target.email.lowercased(),
            let current = accounts.first(where: {
                $0.service == .ag && $0.externalID == slot.account && $0.email.lowercased() == currentMail
            })
        else { throw HubError("请先收录当前反重力账号，避免丢失原登录") }
        try KeySlot.saved(current.id).write(original, allowCreate: true)
        let scope = LocalStore.home.appendingPathComponent(
            "Library/Application Support/Antigravity/credential-user-scope")
        try LoginExchange(read: slot.read, write: { try slot.write($0) }, scope: scope)
            .apply(original: original, next: next)
    }
}
