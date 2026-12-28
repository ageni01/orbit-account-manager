import Foundation
import OrbitAdapters
import OrbitCore
import OrbitImportKit

func checkMigration() throws {
    // 真实空库、导入期间被创建的库和损坏的库必须严格区分。
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("local.json")
    let missing = try CodexImport.Snapshot(file: file)
    precondition(missing.accounts.isEmpty && missing.data == nil)
    try PrivateFile.write(Data("[]".utf8), to: file)
    let unchanged = try missing.unchanged(at: file)
    precondition(!unchanged)
    let empty = try CodexImport.Snapshot(file: file)
    precondition(empty.accounts.isEmpty && empty.data != nil)
    try PrivateFile.write(Data("{".utf8), to: file)
    do {
        _ = try CodexImport.Snapshot(file: file)
        fatalError("corrupt metadata was accepted")
    } catch is DecodingError {}

    func entry(_ addr: String, _ workspace: String) -> [String: Any] {
        let claims = Data("{\"email\":\"\(addr)\"}".utf8).base64EncodedString()
        let auth = [
            "id_token": "head." + claims + ".test", "access_token": "example-test-access",
            "refresh_token": "example-test-refresh", "account_id": workspace,
        ]
        return ["name": "source", "email": addr, "plan_type": "plus", "auth_data": auth]
    }
    let first = entry("first@example.com", "one")
    let second = entry("first@example.com", "two")
    let third = entry("third@example.com", "three")
    let data = try JSONSerialization.data(withJSONObject: [
        "version": 1, "accounts": [first, second, second, third],
    ])
    let existing = [
        Account(
            service: .codex, email: "FIRST@example.com", alias: "Existing", plan: "pro", reset: "", current: true,
            canSwitch: true, externalID: "one"),
        Account(service: .ag, email: "third@example.com", alias: "untouched", plan: "plan", reset: ""),
    ]
    let plan = try CodexImport.prepare(source: data, existing: existing, active: nil)
    precondition(plan.total == 4 && plan.duplicates == 2 && plan.additions.count == 2)
    var fake = [UUID: Data]()
    func add(_ id: UUID, _ value: Data) throws { fake[id] = value }
    func undo(_ id: UUID) throws { fake[id] = nil }
    do {
        try CodexImport.commit(plan, existing: existing, insert: add, undo: undo) { _ in
            throw HubError("unwritable")
        }
        fatalError("failed publish not detected")
    } catch { precondition(fake.isEmpty) }
    do {
        try CodexImport.commit(
            plan, existing: existing,
            insert: { id, value in
                if !fake.isEmpty { throw HubError("locked") }
                try add(id, value)
            }, undo: undo
        ) { _ in fatalError("should not publish partial import") }
        fatalError("incomplete staging")
    } catch { precondition(fake.isEmpty) }
    var published = Data()
    try CodexImport.commit(plan, existing: existing, insert: add, undo: undo) { published = $0 }
    precondition(fake.count == 2)
    let decoded = try JSONDecoder().decode([Account].self, from: published)
    precondition(
        decoded.count == 4 && decoded[0].alias == "Existing" && decoded[0].current
            && decoded[1].alias == "untouched")
    precondition(!String(decoding: published, as: UTF8.self).contains("example-test-"))
    for row in plan.additions {
        let login = try JSONDecoder().decode(Switcher.Login.self, from: fake[row.account.id]!)
        precondition(login.tokens == row.login.tokens)
    }
    let next = try CodexImport.prepare(source: data, existing: decoded, active: nil)
    precondition(next.additions.isEmpty)
    var invalid = first
    invalid["email"] = "other@example.com"
    let bad = try JSONSerialization.data(withJSONObject: ["version": 1, "accounts": [invalid]])
    precondition((try? CodexImport.prepare(source: bad, existing: [], active: nil)) == nil)
    print("PASS: migration, metadata isolation, idempotence, identity checks and rollback")
}
