import Foundation
import OrbitAdapters
import OrbitCore

/// 复现“同一个邮箱，登录类型已升级”的场景，不读取本机钥匙串或使用真实网络。
func checkAntigravityQuota() async throws {
    typealias Client = AntigravityQuota
    let legacy = "antigravity"
    let unified = "antigravity-unified"
    let email = "enrolled+one@example.org"
    let original = Account(
        service: .ag, email: email, alias: "Test", plan: "", reset: "", current: true,
        canSwitch: true, externalID: legacy)
    var updated = original
    updated.id = UUID()
    updated.externalID = unified
    let other = Account(
        service: .ag, email: "other@example.org", alias: "Test", plan: "", reset: "",
        canSwitch: true, externalID: unified)
    let unrelated = Account(service: .codex, email: email, alias: "", plan: "", reset: "")
    let known = [unrelated, other, original]
    let status = Data("Signed in as \(email.uppercased()) (Google OAuth).\n".utf8)
    let switched = Data("Signed in as other@example.org (Google OAuth).\n".utf8)
    let response = Data(
        """
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
            {"name":"Gemini Models","buckets":[
              {"window":"weekly","remaining_fraction":0.9848656058311462,"reset_time":"2099-01-02T19:03:26Z"},
              {"window":"5h","remaining_fraction":1,"reset_time":"2099-01-01T10:00:00.123Z"}]},
            {"name":"Claude and GPT models","buckets":[
              {"window":"weekly","remaining_fraction":1},{"window":"5h","remaining_fraction":0}]}
        ]}}}
        """.utf8)

    let identity = try Client.Login.parse(status, slot: unified)
    precondition(identity.email == email && identity.match(in: known)?.id == original.id)
    precondition(identity.match(in: known + [updated])?.id == updated.id)
    precondition(identity.match(in: [unrelated, other]) == nil)
    precondition(
        identity.match(in: [original, original]) == nil && identity.match(in: [updated, updated]) == nil)
    for malformed in [
        "Not signed in. Last user was a@example.org",
        "Signed in as not-an-email (Google OAuth).",
        "Signed in as a@example.org\nSigned in as b@example.org",
        "Authentication failed for a@example.org",
    ] {
        precondition((try? Client.Login.parse(Data(malformed.utf8), slot: legacy)) == nil)
    }
    var calls = [[String]]()
    let client = Client(
        execute: { cmd in
            calls.append(cmd.arguments)
            return cmd == .loginStatus ? status : response
        }, slot: { unified })
    let result = try await client.read(accounts: known, expected: original.id)
    precondition(calls == [["login", "--status"], ["usage", "--json"], ["login", "--status"]])
    precondition(result.account?.id == original.id && result.account?.externalID == legacy)
    precondition(result.account?.alias == "Test" && result.account?.current == true)
    precondition(
        result.sample.windows.map(\.name) == ["Gemini 每周", "Gemini 5 小时", "Claude / GPT 每周", "Claude / GPT 5 小时"])
    precondition(result.sample.windows.map(\.percent) == [98, 100, 100, 0])
    precondition(result.sample.windows.map { $0.reset != nil } == [true, true, false, false])
    var row = original
    result.sample.display(&row)
    precondition(row.quota == 98 && row.weekly == 100)
    let cache = try JSONEncoder().encode(result.sample)
    precondition(!String(decoding: cache, as: UTF8.self).contains("@"))
    calls = []
    _ = try await client.preview()
    precondition(calls == [["usage", "--json"]])
    calls = []
    do {
        _ = try await client.read(accounts: known, expected: other.id)
        fatalError("quota requested for a different account")
    } catch { precondition(error as? Client.Failure == .wrongAccount) }
    precondition(calls == [["login", "--status"]])
    let unlinked = try await client.read(accounts: [unrelated, other])
    precondition(unlinked.account == nil)

    for emailChanged in [true, false] {
        var count = 0
        let changing = Client(
            execute: { cmd in
                if cmd == .usage { return response }
                count += 1
                return emailChanged && count == 2 ? switched : status
            }, slot: { !emailChanged && count == 2 ? legacy : unified })
        do {
            _ = try await changing.read(accounts: known)
            fatalError("published quota after login changed")
        } catch { precondition(error as? Client.Failure == .changed) }
    }
    let errors: [(String, Client.Failure)] = [
        ("rpc error: resource_exhausted", .limited), ("deadline exceeded", .timeout),
        ("dial tcp: no such host", .network), ("not signed in", .signIn), ("unexpected", .unavailable),
    ]
    for (message, expected) in errors {
        let issue = Client.Failure.classify(Data((message + " a@example.org").utf8), command: .usage)
        precondition(issue == expected && !issue.localizedDescription.contains("@"))
    }
    let bad = Data(#"{"status":"ERROR","response":"invalid_grant"}"#.utf8)
    do {
        _ = try LimitSample.agy(bad)
        fatalError("accepted failed query")
    } catch { precondition(error as? Client.Failure == .signIn) }
    print(
        "PASS: Antigravity login upgrade, duplicate and changed identities, four quota windows, preview and redacted failures"
    )
}
