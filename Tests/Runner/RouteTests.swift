import Foundation
import OrbitAdapters
import OrbitCore

private func fixture(_ kind: Endpoint.Kind, _ address: String, name: String = "Relay") -> Endpoint {
    Endpoint(
        name: name, kind: kind, address: address, model: kind.proxy ? "" : "fixture-model",
        timeout: 100, retries: 3, bearer: true, effort: "high")
}

private func mustReject<T>(_ action: @autoclosure () throws -> T, line: UInt = #line) {
    do {
        _ = try action()
        preconditionFailure("expected routing error at line \(line)")
    } catch {}
}

func checkRouteAddresses() throws {
    let host = "https://relay.example.com"
    for suffix in ["/region/v1", "/region/v1/", "/region/v1/responses", "/region/v1/responses/"] {
        let target = try EndpointAddress(host + suffix, kind: .responses)
        precondition(target.base == host + "/region/v1")
        precondition(target.request == host + "/region/v1/responses")
        let second = try EndpointAddress(target.base, kind: .responses)
        precondition(second == target)
    }
    for suffix in ["/region", "/region/", "/region/v1", "/region/v1/", "/region/v1/messages/"] {
        let target = try EndpointAddress(host + suffix, kind: .messages)
        precondition(target.base == host + "/region")
        precondition(target.request == host + "/region/v1/messages")
        let second = try EndpointAddress(target.base, kind: .messages)
        precondition(second == target)
    }
    let direct = try EndpointAddress("http://[::1]:8081/v1", kind: .responses)
    precondition(direct.request == "http://[::1]:8081/v1/responses" && direct.isLoopback)
    let encoded = try EndpointAddress("https://xn--fsq.example.org/v1", kind: .messages)
    precondition(encoded.request == "https://xn--fsq.example.org/v1/messages" && !encoded.isLoopback)
    for input in [
        "http://external.example.com", "https://a@example.com", host + ":", host + ":0", host + ":65536",
        host + "/../target", host + "/%2e%2e/target", host + "//v1", host + "/v1/v1",
        host + "/v1/chat/completions", host + "/chat/completions/responses",
        host + ":9999999999999999999999999999999999999", host + ":080",
        host + "/v1?key=fake", host + "/bad#token", host + "/test%2Fbad", host + "/a%00b", "ftp://example.org",
    ] {
        mustReject(try EndpointAddress(input, kind: .responses))
    }
    mustReject(try EndpointAddress(host + "/v1/messages", kind: .responses))
    mustReject(try EndpointAddress(host + "/v1/responses", kind: .messages))
    mustReject(try EndpointAddress(host + "/v1/v1/messages", kind: .messages))
    mustReject(try EndpointAddress(host, kind: .https))
    mustReject(try EndpointAddress(host + ":443/path", kind: .https))
    mustReject(try EndpointAddress(host + ":443", kind: .http))
    for value in ["", " ", "Bearer example", "a\nb", "a\0b", "a b"] { mustReject(try Endpoint.validateKey(value)) }
    print("PASS: relay URL normalization, protocol mismatch, IPv6 loopback, proxy and credential validation")
}

func checkLaunchPlans() throws {
    let channel = fixture(.responses, "https://relay.example.com/router/v1/responses")
    let proxy = fixture(.http, "http://127.0.0.1:7890", name: "proxy")
    let key = "fake-credential-for-tests"
    var routing = try Routing().saving(channel, replacing: nil, replaceKey: true, selectNow: true)
    routing = try routing.saving(proxy, replacing: nil, replaceKey: false, selectNow: false)
    let before = try routing.resolve(.codex)
    try routing.select(proxy.name, for: .codex, proxy: true)
    mustReject(try before.verify(against: routing))
    let selected = try routing.resolve(.codex)
    let snapshot = try JSONEncoder().encode(selected)
    precondition(!String(decoding: snapshot, as: UTF8.self).contains(key))
    let confirmed = try JSONDecoder().decode(SessionRoute.self, from: snapshot)
    try confirmed.verify(against: routing)
    let plan = try LaunchPlan(route: confirmed, key: key)
    let provider = SessionRoute.codexProvider(channel.id)
    let settings = plan.arguments
    precondition(settings.contains("model_provider=\"\(provider)\""))
    precondition(settings.contains("model_providers.\(provider).base_url=\"https://relay.example.com/router/v1\""))
    precondition(settings.contains("model_providers.\(provider).requires_openai_auth=false"))
    precondition(settings.contains("model_providers.\(provider).request_max_retries=3"))
    precondition(settings.contains("model_providers.\(provider).stream_idle_timeout_ms=100000"))
    precondition(!settings.joined().contains(key))
    let stale = [
        "ANTHROPIC_API_KEY": "old", "ANTHROPIC_AUTH_TOKEN": "old", "CLAUDE_CODE_USE_BEDROCK": "1",
        "CLAUDE_CODE_OAUTH_TOKEN": "old", "ANTHROPIC_CUSTOM_HEADERS": "old", "OPENAI_API_KEY": "old",
        "ORBIT_PROVIDER_KEY": "old", "NO_PROXY": "*", "http_proxy": "old", "ALL_PROXY": "old", "PATH": "/bin",
    ]
    let env = plan.merging(stale)
    precondition(env["ORBIT_PROVIDER_KEY"] == key && env["OPENAI_API_KEY"] == nil && env["PATH"] == "/bin")
    for variable in ["HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"] {
        precondition(env[variable] == proxy.address)
    }
    precondition(env["NO_PROXY"] == nil && env["ALL_PROXY"] == nil)
    var edited = routing
    edited.endpoints[0].model = "new-model"
    mustReject(try confirmed.verify(against: edited))
    mustReject(try routing.resolve(.ag))
    mustReject(try routing.select(channel.name, for: .claude))
    mustReject(try LaunchPlan(route: confirmed, key: nil))
    mustReject(try LaunchPlan(service: .claude, channel: channel, proxy: nil, key: key))
    var messages = fixture(.messages, "https://relay.example.org/prefix/v1/messages", name: "Messages")
    for bearer in [true, false] {
        messages.bearer = bearer
        let claude = try LaunchPlan(service: .claude, channel: messages, proxy: nil, key: key)
        let values = claude.merging(stale)
        precondition(claude.arguments == ["--setting-sources", ""])
        precondition(values["ANTHROPIC_BASE_URL"] == "https://relay.example.org/prefix")
        precondition(values["ANTHROPIC_MODEL"] == messages.model && values["API_TIMEOUT_MS"] == "100000")
        precondition(values["ANTHROPIC_API_KEY"] == (bearer ? nil : key))
        precondition(values["ANTHROPIC_AUTH_TOKEN"] == (bearer ? key : nil))
        for variable in [
            "CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_USE_BEDROCK", "ANTHROPIC_CUSTOM_HEADERS",
            "ORBIT_PROVIDER_KEY", "http_proxy", "NO_PROXY", "OPENAI_API_KEY",
        ] {
            precondition(values[variable] == nil)
        }
    }
    let proxyOnly = try LaunchPlan(service: .claude, channel: nil, proxy: proxy, key: nil)
    precondition(proxyOnly.arguments.isEmpty && Set(proxyOnly.environment.values) == [proxy.address])
    let local = fixture(.messages, "http://localhost:9000")
    let remote = fixture(.https, "https://proxy.example.com:8443", name: "other")
    mustReject(try LaunchPlan(service: .claude, channel: local, proxy: remote, key: key))
    _ = try LaunchPlan(service: .claude, channel: local, proxy: proxy, key: key)
    _ = try LaunchPlan(service: .claude, channel: messages, proxy: remote, key: key)
    let defaults = try LaunchPlan(service: .codex, channel: nil, proxy: nil, key: nil)
    precondition(defaults.arguments.isEmpty && defaults.environment.isEmpty)
    precondition(stale["ORBIT_PROVIDER_KEY"] == "old")
    print("PASS: isolated launch plans, stale ticket rejection, process-only proxy and exclusive authentication")
}

func checkRouteChanges() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("routes.json")
    let store = RouteStore(file: file)
    var vault = [UUID: String]()
    func put(_ value: String, _ endpoint: Endpoint) throws { vault[endpoint.id] = value }
    func remove(_ id: UUID) throws { vault[id] = nil }
    let key = "fake-credential-1"
    let original = fixture(.messages, "https://example.org/v1/messages")
    let start = try store.load()
    precondition(start == Routing())
    let one = try start.saving(original, replacing: nil, replaceKey: true, selectNow: true)
    let saved = one.endpoints[0]
    precondition(saved.address == "https://example.org" && one.selection(for: .claude) == original.name)
    _ = try store.save(one, replacing: start, key: key, insert: put, remove: remove)
    let data = try Data(contentsOf: file)
    precondition(!String(decoding: data, as: UTF8.self).contains(key))
    var draft = saved
    draft.name = "Renamed"
    draft.model = "updated"
    let scope = try JSONEncoder().encode(saved.credentialScope())
    try draft.verifyStoredScope(scope)
    try original.verifyStoredScope(scope)
    try draft.verifyStoredScope(nil)
    mustReject(try draft.verifyStoredScope(Data("invalid".utf8)))
    let two = try one.saving(draft, replacing: saved, replaceKey: false, selectNow: false)
    _ = try store.save(two, replacing: one, key: nil, insert: put, remove: remove)
    precondition(two.endpoints[0].id == saved.id && vault == [saved.id: key])
    precondition(two.selection(for: .claude) == "Renamed" && two.selection(for: .codex) == Routing.defaultRoute)
    mustReject(try store.save(one, replacing: one, key: nil, insert: put, remove: remove))
    mustReject(try two.saving(draft, replacing: nil, replaceKey: true, selectNow: false))
    var moved = draft
    moved.bearer = false
    mustReject(try moved.verifyStoredScope(scope))
    mustReject(try two.saving(moved, replacing: draft, replaceKey: false, selectNow: false))
    moved.bearer = true
    moved.address = "https://new.example.org/router"
    mustReject(try moved.verifyStoredScope(scope))
    mustReject(try two.saving(moved, replacing: draft, replaceKey: false, selectNow: false))
    let three = try two.saving(moved, replacing: draft, replaceKey: true, selectNow: false)
    let newID = three.endpoints[0].id
    precondition(newID != saved.id)
    let replacement = "fake-credential-2"
    // 模拟钥匙串询问授权期间配置发生变化。只能撤销这次新增的条目。
    mustReject(
        try store.save(
            three, replacing: two, key: replacement,
            insert: { value, endpoint in
                try put(value, endpoint)
                try PrivateFile.write(data, to: file)
            }, remove: remove))
    let restored = try store.load()
    precondition(vault == [saved.id: key] && restored == one)
    _ = try store.save(two, replacing: one, key: nil, insert: put, remove: remove)
    _ = try store.save(three, replacing: two, key: replacement, insert: put, remove: remove)
    precondition(vault == [newID: replacement])
    var empty = three
    empty.remove(three.endpoints[0])
    _ = try store.save(empty, replacing: three, key: nil, insert: put, remove: remove)
    precondition(empty == start && vault.isEmpty)
    let damaged = Data(#"{"routes":[],"proxies":[],"endpoints":[]}"#.utf8)
    try PrivateFile.write(damaged, to: file)
    mustReject(try store.load())
    mustReject(try store.save(one, replacing: start, key: key, insert: put, remove: remove))
    let actual = try Data(contentsOf: file)
    precondition(actual == damaged && vault.isEmpty)
    print(
        "PASS: route edits, key rotation, rollback during concurrent changes, deletion and damaged configuration")
}

func checkRelayAttribution() async throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: home) }
    let profiles = home.appendingPathComponent("profiles")
    let id = UUID()
    let log = SessionRoute.claudeRelayFolder(profiles, id: id).appendingPathComponent("projects/sample/data.jsonl")
    func record(_ value: String) -> Data {
        Data(
            """
            {"type":"assistant","timestamp":"2026-01-01T00:00:01Z","message":{"id":"\(value)","usage":{"input_tokens":9,"output_tokens":3}}}
            """.utf8)
    }
    try PrivateFile.write(record("test"), to: log)
    try PrivateFile.write(record("other"), to: profiles.appendingPathComponent("other/projects/log.jsonl"))
    let rows = await NativeUsage.shared.scan(home: home, profiles: profiles, since: .distantPast)
    precondition(
        rows.count == 2 && rows.filter { $0.relay == true }.count == 1
            && rows.filter { $0.relay == nil }.count == 1)
    for (provider, expected) in [
        ("orbit", true as Bool?), (SessionRoute.codexProvider(id), true), ("openai", false),
        ("orbit_unknown", nil),
    ] {
        let input = Data(
            """
            {"type":"session_meta","timestamp":"2026-01-01T00:00:00Z","payload":{"id":"test","model_provider":"\(provider)"}}
            {"timestamp":"2026-01-01T00:00:01Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":8,"output_tokens":4}}}}
            """.utf8)
        let events = NativeUsage.parse(input, service: .codex, fallback: "test")
        precondition(events.count == 1 && events[0].relay == expected)
    }
    print("PASS: Claude relay directories, legacy and per-channel Codex logs, unclassified sources")
}
