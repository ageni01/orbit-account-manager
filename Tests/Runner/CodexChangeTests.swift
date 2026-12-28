import Foundation
import OrbitAdapters
import OrbitCore

/// 在临时目录中交换模拟会话，不使用本机账号、钥匙串或网络。
@MainActor func checkCodexChange() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let store = Switcher(home: home)
    let first = Account(
        service: .codex, email: "one@example.org", alias: "Team", plan: "plus", reset: "",
        current: true, canSwitch: true, externalID: "original")
    let second = Account(
        service: .codex, email: "two@example.org", alias: "Team", plan: "free", quota: 90, weekly: 77,
        reset: "", canSwitch: true, externalID: "target")
    func login(_ account: Account) -> Switcher.Tokens {
        let claims = Data("{\"email\":\"\(account.email)\"}".utf8).base64EncodedString()
        return Switcher.Tokens(
            id_token: "e30." + claims + ".test", access_token: "example",
            refresh_token: "test", account_id: account.externalID!)
    }
    let a = login(first)
    let b = login(second)
    let before = try JSONEncoder().encode(Switcher.Login(tokens: a, last_refresh: nil))
    precondition(first.displayPlan == "Plus" && first.workspaceSuffix == "工作区 ID · original")
    var displayAccount = second
    displayAccount.plan = "prolite"
    displayAccount.externalID = "00000000-abcdef12"
    precondition(
        displayAccount.displayPlan == "Pro Lite" && displayAccount.workspaceSuffix == "工作区 ID · …abcdef12")
    try PrivateFile.write(before, to: store.auth)
    let change = CodexChange(store: store, original: first, target: second)
    func response(_ email: String, _ id: String) throws -> CodexQuota {
        let raw = """
            {"email":"\(email)","account_id":"\(id)","plan_type":"prolite",
             "rate_limit":{"primary_window":{"used_percent":11,"limit_window_seconds":604800}}}
            """
        return try JSONDecoder().decode(CodexQuota.self, from: Data(raw.utf8))
    }
    let good = try response("TWO@example.org", "target")
    var saved: Data?
    func reject(_ token: Switcher.Tokens, _ fetch: (Switcher.Tokens) async throws -> CodexQuota) async {
        do {
            _ = try await change.apply(credential: token, fetch: fetch) { saved = $0 }
            fatalError("unsafe login change")
        } catch { precondition(saved == nil && store.current() == a) }
    }
    await reject(a) { _ in fatalError("wrong login reached network") }
    await reject(b) { _ in throw HubError("offline") }
    await reject(b) { _ in try response(first.email, "target") }
    await reject(b) { _ in try response(second.email, "wrong") }
    await reject(b) { _ in try JSONDecoder().decode(CodexQuota.self, from: Data("{}".utf8)) }
    await reject(b) { _ in
        let refreshed = try JSONEncoder().encode(Switcher.Login(tokens: a, last_refresh: "updated"))
        try PrivateFile.write(refreshed, to: store.auth)
        return good
    }
    try PrivateFile.write(before, to: store.auth)
    do {
        _ = try await change.apply(credential: b, fetch: { _ in good }) { _ in throw HubError("keychain denied") }
        fatalError("wrote without backup")
    } catch { precondition(store.current() == a) }
    var calls = 0
    let new = try await change.apply(
        credential: b,
        fetch: { _ in
            calls += 1
            return good
        }
    ) { saved = $0 }
    var row = second
    new.sample.display(&row)
    precondition(saved == before && store.current() == b && calls == 1)
    precondition(new.plan == "prolite" && row.quota == 89 && row.weekly == nil && row.quotaLabel == "每周")
    let serialized = try JSONEncoder().encode(new.sample)
    precondition(!String(decoding: serialized, as: UTF8.self).contains("@"))
    let two = try JSONDecoder().decode(
        CodexQuota.self,
        from: Data(
            """
            {"rate_limit":{"primary_window":{"used_percent":3,"limit_window_seconds":18000},
                           "secondary_window":{"used_percent":1,"limit_window_seconds":604800}}}
            """.utf8))
    let restored = try await CodexChange(store: store, original: second, target: first)
        .apply(credential: a, fetch: { _ in two }) { _ in }
    precondition(store.current() == a && restored.sample.windows.map(\.percent) == [97, 99])
    let monthly = try JSONDecoder().decode(
        CodexQuota.self,
        from: Data(
            """
            {"rate_limit":{"secondary_window":{"used_percent":0,"limit_window_seconds":2592000}}}
            """.utf8))
    let month = try monthly.snapshot(for: second).sample
    precondition(month.windows.count == 1 && month.windows.first?.name == "30 天")
    print(
        "PASS: Codex identity, quota replacement, login round-trip, network and keychain failure, concurrent changes"
    )
}

@MainActor func checkCodexDesktop() async throws {
    let now = Date()
    let pending = PendingCodex(accountID: UUID(), changedAt: now)
    let old = CodexDesktopState(name: "ChatGPT", processID: 42, launchedAt: now.addingTimeInterval(-30))
    let closed = CodexDesktopState(name: "ChatGPT", processID: nil, launchedAt: nil)
    let new = CodexDesktopState(name: "ChatGPT", processID: 99, launchedAt: now.addingTimeInterval(10))
    let again = try JSONDecoder().decode(PendingCodex.self, from: JSONEncoder().encode(pending))
    precondition(pending == again && pending.step(nil) == .unavailable && pending.step(closed) == .open)
    precondition(pending.step(old) == .restart && pending.step(new) == .verify)
    var app = old
    var valid = true
    var calls = [String]()
    let happy = CodexRelaunch(
        current: { app },
        requestQuit: { pid in
            precondition(pid == old.processID)
            calls.append("quit")
            app = closed
            return true
        },
        launch: {
            calls.append("launch")
            app = new
        }, matchesLogin: { valid })
    try await happy.run(expected: old)
    precondition(calls == ["quit", "launch"] && app == new)
    app = closed
    calls = []
    try await happy.run(expected: closed)
    precondition(calls == ["launch"])
    calls = []
    func fails(_ task: CodexRelaunch) async {
        do {
            try await task.run(expected: old, timeout: .zero)
            fatalError("incorrectly reported desktop success")
        } catch { precondition(calls.isEmpty) }
    }
    await fails(happy)  // 进程在用户确认后被替换。
    app = old
    valid = false
    await fails(happy)
    valid = true
    for acceptsQuit in [false, true] {
        await fails(
            CodexRelaunch(
                current: { app }, requestQuit: { _ in acceptsQuit },
                launch: { fatalError("launched without exit") }, matchesLogin: { true }))
    }
    await fails(
        CodexRelaunch(
            current: { app },
            requestQuit: { _ in
                app = closed
                valid = false
                return true
            },
            launch: { fatalError("login changed while quitting") }, matchesLogin: { valid }))
    app = old
    await fails(
        CodexRelaunch(
            current: { app },
            requestQuit: { _ in
                app = closed
                return true
            },
            launch: { throw HubError("cannot open") }, matchesLogin: { true }))
    print(
        "PASS: Codex pending state, normal restart, cold launch, stale process, timeout, cancelled exit, login change and launch failure"
    )
}
