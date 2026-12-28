import AppKit
import OrbitAdapters
import OrbitCore
import OrbitImportKit
import Security

/// 迁移工具单独编译，以保留已安装 Orbit 的签名和原有钥匙串授权。
/// 仅对新条目授权目标应用；不扩大既有条目的访问范围。
struct Destination {
    let access: SecAccess
    init(bundle: URL) throws {
        guard Bundle(url: bundle)?.bundleIdentifier == "local.orbit.native" else { throw HubError("目标应用不匹配") }
        var trusted: SecTrustedApplication?
        guard SecTrustedApplicationCreateFromPath(bundle.path, &trusted) == errSecSuccess,
            let trusted
        else { throw HubError("无法识别工作台应用") }
        var acl: SecAccess?
        let result = SecAccessCreate("Orbit Codex" as CFString, [trusted] as CFArray, &acl)
        guard result == errSecSuccess, let acl else { throw HubError("无法准备目标钥匙串授权（\(result)）") }
        access = acl
    }
    func attributes(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.orbit.account", kSecAttrAccount as String: id.uuidString,
        ]
    }
    func add(_ id: UUID, data: Data) throws {
        var query = attributes(id)
        query[kSecAttrAccess as String] = access
        query[kSecValueData as String] = data
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw HubError("新增钥匙串条目失败（\(status)）") }
    }
    func undo(_ id: UUID) throws {
        guard SecItemDelete(attributes(id) as CFDictionary) == errSecSuccess else { throw HubError("本批条目清理失败") }
    }
}

@main struct ImportMain {
    static func main() {
        do { try run() } catch {
            // 不输出包含个人信息的解码错误或文件内容。
            print((error as? HubError)?.localizedDescription ?? "无法读取或写入指定账号库，请检查文件格式与权限")
            exit(1)
        }
    }
    static func run() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        let usage = "用法  orbit-import [--import [Orbit.app 路径]]\n默认只读预览。写入前请完全退出 Orbit。"
        if args == ["--help"] || args == ["-h"] {
            print(usage)
            return
        }
        guard args.isEmpty || (args.first == "--import" && args.count <= 2) else {
            throw HubError(usage)
        }
        let bundle = URL(fileURLWithPath: args.count == 2 ? args[1] : "dist/Orbit.app").standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser
        let root = home.appendingPathComponent("Library/Application Support/OrbitNative")
        let file = root.appendingPathComponent("local.json")
        let input = home.appendingPathComponent(".codex-switcher/accounts.json")
        let source = try Data(contentsOf: input)
        let before = try CodexImport.Snapshot(file: file)
        let existing = before.accounts
        let live = Switcher(home: home)
        let active = live.current()
        let plan = try CodexImport.prepare(source: source, existing: existing, active: active)
        print("来源 \(plan.total)，已有 \(plan.duplicates)，待新增 \(plan.additions.count)")
        guard args.first == "--import", !plan.additions.isEmpty else { return }
        func requireUnchanged() throws {
            guard
                NSRunningApplication.runningApplications(withBundleIdentifier: "local.orbit.native").allSatisfy({
                    $0.isTerminated
                })
            else {
                throw HubError("工作台仍在运行，已取消以防后台刷新覆盖数据")
            }
            guard try before.unchanged(at: file), try Data(contentsOf: input) == source,
                live.current() == active
            else { throw HubError("导入期间数据发生变化，请重新确认") }
        }
        try requireUnchanged()
        let destination = try Destination(bundle: bundle)
        if let data = before.data {
            let backup = root.appendingPathComponent("Backups/pre-import-\(UUID().uuidString).json")
            try PrivateFile.write(data, to: backup)
        }
        try CodexImport.commit(plan, existing: existing, insert: destination.add, undo: destination.undo) { data in
            try requireUnchanged()
            try PrivateFile.write(data, to: file)
        }
        let saved = try JSONDecoder().decode([Account].self, from: Data(contentsOf: file))
        let check = try CodexImport.prepare(source: source, existing: saved, active: live.current())
        guard check.additions.isEmpty, saved.count == existing.count + plan.additions.count else {
            throw HubError("提交后复核失败，请检查本地元数据备份")
        }
        print("已保存 \(plan.additions.count) 份凭据，复核覆盖 \(check.duplicates)/\(check.total)，工作台共 \(saved.count) 条记录")
    }
}
