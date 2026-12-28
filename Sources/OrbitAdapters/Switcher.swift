import Foundation
import OrbitCore

/// 只在适配器内解码凭据。界面、偏好、历史和统计层只接收 Account 元数据。
package struct Switcher {
    package init(home: URL) {
        self.home = home
    }

    package let home: URL
    package var auth: URL { home.appendingPathComponent(".codex/auth.json") }
    package struct Tokens: Codable, Equatable {
        package init(id_token: String, access_token: String, refresh_token: String, account_id: String) {
            self.id_token = id_token
            self.access_token = access_token
            self.refresh_token = refresh_token
            self.account_id = account_id
        }

        package let id_token, access_token, refresh_token, account_id: String
        /// 同一邮箱可属于多个工作区，单独匹配邮箱或工作区都可能指向别的账号。
        package func belongs(to account: Account) -> Bool {
            account.service == .codex && !account_id.isEmpty && account_id == account.externalID
                && Identity.email(id_token)?.caseInsensitiveCompare(account.email) == .orderedSame
        }
    }
    package struct Login: Codable {
        package init(tokens: Tokens, last_refresh: String?) {
            self.tokens = tokens
            self.last_refresh = last_refresh
        }

        package let tokens: Tokens
        package let last_refresh: String?
    }
    package func current() -> Tokens? {
        guard let data = try? Data(contentsOf: auth) else { return nil }
        return try? JSONDecoder().decode(Login.self, from: data).tokens
    }
    /// 不覆盖外部工具刚刷新的凭据。只有原登录在账号库中有完整副本才允许替换。
    package func switchCLI(to target: Tokens, expected: Data, saved: Tokens) throws {
        let lockPath = auth.deletingLastPathComponent().appendingPathComponent(".orbit-switch.lock")
        let lock = open(lockPath.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw HubError("无法锁定切换操作") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw HubError("另一个切换正在进行") }
        guard (try auth.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else {
            throw HubError("登录文件是符号链接，无法安全替换")
        }
        let existing = try Data(contentsOf: auth)
        guard existing == expected, let old = try? JSONDecoder().decode(Login.self, from: existing),
            saved == old.tokens
        else {
            throw HubError("当前登录已变化或尚未同步。请先收录当前账号后刷新。")
        }
        let next = try JSONEncoder().encode(
            Login(tokens: target, last_refresh: ISO8601DateFormatter().string(from: Date())))
        let backup = auth.deletingLastPathComponent().appendingPathComponent("orbit.previous.json")
        try PrivateFile.write(existing, to: backup)
        guard try Data(contentsOf: auth) == existing else { throw HubError("切换期间登录已变动，操作停止") }
        try PrivateFile.write(next, to: auth)
        guard current() == target else {
            if (try? Data(contentsOf: auth)) == next { try PrivateFile.write(existing, to: auth) }
            throw HubError("登录文件核验失败，请检查原登录备份")
        }
    }
}
