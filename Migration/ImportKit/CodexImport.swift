import Foundation
import OrbitAdapters
import OrbitCore

/// 一次性转换。源文件与原生账号库分离，界面启动时不会执行这里的代码。
package enum CodexImport {
    /// 首次运行可能还未创建账号库。只有文件确实不存在时才视作空库，权限和格式错误必须中止。
    package struct Snapshot {
        package let data: Data?
        package let accounts: [Account]

        package init(file: URL) throws {
            do {
                let bytes = try Data(contentsOf: file)
                accounts = try JSONDecoder().decode([Account].self, from: bytes)
                data = bytes
            } catch CocoaError.fileReadNoSuchFile {
                data = nil
                accounts = []
            }
        }

        package func unchanged(at file: URL) throws -> Bool {
            try Snapshot(file: file).data == data
        }
    }

    private struct Source: Decodable {
        let version: Int
        let accounts: [Record]
    }
    private struct Record: Decodable {
        let name: String?
        let email: String?
        let plan_type: String?
        let auth_data: Switcher.Tokens
    }
    package struct Addition {
        package let account: Account
        package let login: Switcher.Login
    }
    package struct Plan {
        package let total: Int
        package let additions: [Addition]
        package var duplicates: Int { total - additions.count }
    }

    /// 邮箱相同、工作区不同的登录要分别保留；同一身份则以工作台已有凭据为准。
    package static func prepare(source: Data, existing: [Account], active: Switcher.Tokens?) throws -> Plan {
        let input = try JSONDecoder().decode(Source.self, from: source)
        guard input.version == 1 else { throw HubError("无法识别的源文件版本") }
        var accounts = existing
        var additions = [Addition]()
        for record in input.accounts {
            let token = record.auth_data
            guard !token.access_token.isEmpty, !token.refresh_token.isEmpty, !token.account_id.isEmpty,
                let email = Identity.email(token.id_token), Account.validEmail(email),
                record.email == nil || record.email?.lowercased() == email.lowercased()
            else { throw HubError("源记录的登录字段缺失或邮箱不一致，未写入") }
            if accounts.contains(where: {
                $0.service == .codex && $0.externalID == token.account_id
                    && $0.email.caseInsensitiveCompare(email) == .orderedSame && $0.canSwitch
            }) {
                continue
            }

            let name = (record.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let isActive =
                active?.account_id == token.account_id
                && Identity.email(active?.id_token)?.lowercased() == email.lowercased()
            let account = Account(
                service: .codex, email: email,
                alias: name.caseInsensitiveCompare(email) == .orderedSame ? "" : name,
                plan: record.plan_type ?? "官方登录", reset: "未查询", current: isActive,
                source: "工作台钥匙串", canSwitch: true, externalID: token.account_id)
            let login = Switcher.Login(tokens: isActive ? (active ?? token) : token, last_refresh: nil)
            additions.append(Addition(account: account, login: login))
            accounts.append(account)
        }
        return Plan(total: input.accounts.count, additions: additions)
    }

    /// 使用只新增、不覆写的钥匙串操作。元数据为最后的提交点；提交前失败时只清理本批新条目。
    package static func commit(
        _ plan: Plan, existing: [Account],
        insert: (UUID, Data) throws -> Void,
        undo: (UUID) throws -> Void,
        publish: (Data) throws -> Void
    ) throws {
        guard !plan.additions.isEmpty else { return }
        let encoder = JSONEncoder()
        let metadata = try encoder.encode(existing + plan.additions.map(\.account))
        var staged = [UUID]()
        do {
            for item in plan.additions {
                try insert(item.account.id, encoder.encode(item.login))
                staged.append(item.account.id)
            }
            try publish(metadata)
        } catch {
            var pending = 0
            for id in staged.reversed() {
                do { try undo(id) } catch { pending += 1 }
            }
            if pending > 0 { throw HubError("未提交，有 \(pending) 条新钥匙串记录需要核对") }
            throw error
        }
    }
}
