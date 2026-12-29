import Foundation
import OrbitAdapters
import OrbitCore

// 同一份 JSON 可作为 Windows 客户端的回归测试输入。
let events = try JSONDecoder().decode(
    [UsageEvent].self,
    from: Data(
        contentsOf: Bundle.module.url(forResource: "events", withExtension: "json", subdirectory: "Fixtures")!))
let report = UsageReport(events: events, buckets: 2)
precondition(report.overall == Totals(input: 145, output: 65, official: 170))
precondition(report.series.map(\.total) == [150, 60])
precondition(report.tools[.codex]?.relay == 40)
precondition(UsageReport(events: events, buckets: 2, filter: .claude).overall.total == 20)
precondition(UsageReport(events: [], buckets: 0).overall.total == 0)

var routing = Routing()
routing.proxies[1] = "本机代理"
routing.reset(.codex)
precondition(routing.proxies[1] == "本机代理")
routing.reset()
precondition(routing.routes.allSatisfy { $0 == "工具默认" })
precondition(UsageReport(events: events, buckets: 2).overall.relay == 40)

var accounts = [
    Account(service: .codex, email: "a@example.com", alias: "A", plan: "", quota: 20, reset: "", current: true),
    Account(service: .codex, email: "b@example.com", alias: "B", plan: "", quota: 50, reset: ""),
    Account(service: .claude, email: "c@example.com", alias: "C", plan: "", quota: 90, reset: "", current: true),
    Account(service: .claude, email: "d@example.com", alias: "D", plan: "", reset: ""),
]
precondition(accounts[0].low && !accounts[3].low)
let target = accounts[1].id
precondition(accounts.selectAccount(target, for: .codex))
precondition(!accounts.selectAccount(target, for: .claude))
precondition(!accounts.selectAccount(UUID(), for: .codex))
precondition(accounts.map(\.current) == [false, true, true, false])
let withoutQuota = accounts[3].id
precondition(accounts.selectAccount(withoutQuota, for: .claude))
precondition(accounts.map(\.current) == [false, true, false, true])
let expected = [144000, 533000, 1_862_000]
for period in 0...2 {
    let all = SampleUsage.report(period: period, tool: 0)
    precondition(all.overall.total == expected[period])
    precondition(all.series.map(\.total).reduce(0, +) == all.overall.total)
    precondition(
        (1...3).map { SampleUsage.report(period: period, tool: $0).overall.total }.reduce(0, +)
            == all.overall.total)
}
print("PASS: token totals, deduplication, filters, route isolation, account selection, daily/weekly/monthly views")
let old = accounts[0]
accounts[0].rename(" 新名称 ")
precondition(accounts[0].identity == "新名称 · a@example.com")
accounts[0].rename("   ")
precondition(accounts[0].identity == old.email && accounts[0].id == old.id)
precondition(Account.validEmail("a+b@example.org"))
for invalid in ["", "@example.com", "user@", "a b@example.com", "a@@example.com", "a@.net"] {
    precondition(!Account.validEmail(invalid))
}
print("PASS: email validation, editable alias, identity fallback")

func checkLiveSources() async throws {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let rows = await NativeUsage.shared.scan(
        home: home,
        profiles: home.appendingPathComponent("Library/Application Support/OrbitNative/ClaudeProfiles"),
        since: min(Period(1).start, Period(2).start))
    for kind in 0...2 {
        let period = Period(kind)
        let report = UsageReport(events: rows.compactMap { $0.event(period) }, buckets: period.buckets)
        print("Local logs", kind, report.overall.total, report.overall.unknown, report.series.count)
    }
}
if CommandLine.arguments.contains("--local") { try await checkLiveSources() }

func checkSwitcher() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let adapter = Switcher(home: home)
    let one = Switcher.Tokens(id_token: "a", access_token: "b", refresh_token: "c", account_id: "1")
    let two = Switcher.Tokens(id_token: "d", access_token: "e", refresh_token: "f", account_id: "2")
    let old = try JSONEncoder().encode(Switcher.Login(tokens: one, last_refresh: nil))
    try PrivateFile.write(old, to: adapter.auth)
    try adapter.switchCLI(to: two, expected: old, saved: one)
    precondition(adapter.current() == two)
    let mode = try FileManager.default.attributesOfItem(atPath: adapter.auth.path)[.posixPermissions] as? NSNumber
    precondition(mode?.intValue == 0o600)
    let saved = try Data(
        contentsOf: adapter.auth.deletingLastPathComponent().appendingPathComponent("orbit.previous.json"))
    precondition(saved == old)
    do {
        try adapter.switchCLI(to: one, expected: old, saved: one)
        fatalError("stale write")
    } catch {}
    precondition(adapter.current() == two)
    print("PASS: switch, backup, permissions, stale-write protection")
}
try checkSwitcher()
var profile = Endpoint(
    name: "sample", kind: .responses, address: "https://example.com/v1", model: "example", timeout: 60, retries: 2,
    bearer: false, effort: "high")
let plan = try LaunchPlan(service: .codex, channel: profile, proxy: nil, key: "not-real-secret")
precondition(!plan.arguments.joined().contains("not-real-secret") && plan.environment["ORBIT_PROVIDER_KEY"] != nil)
profile.kind = .messages
let other = try LaunchPlan(service: .claude, channel: profile, proxy: nil, key: "test")
precondition(other.environment["ANTHROPIC_API_KEY"] == "test")
for bad in ["http://example.com", "https://example.com?token=1", "https://abc@example.com"] {
    profile.address = bad
    do {
        try profile.validate()
        fatalError("invalid address")
    } catch {}
}
let payload = Data(
    #"{"rate_limit":{"primary_window":{"limit_window_seconds":604800,"used_percent":42,"reset_at":1900000000}}}"#
        .utf8)
let q = try JSONDecoder().decode(CodexQuota.self, from: payload)
try q.snapshot(for: accounts[0]).sample.display(&accounts[0])
precondition(accounts[0].quotaLabel == "每周" && accounts[0].quota == 58 && accounts[0].weekly == nil)
print("PASS: profiles, URL validation, weekly-only quota")

let agData = Data(
    #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"Gemini","buckets":[{"window":"5h","remaining_fraction":0.82},{"window":"weekly","remaining_fraction":0.0}]}]}}}"#
        .utf8)
let ag = try LimitSample.agy(agData)
precondition(ag.windows.map(\.percent) == [82, 0])
let fake = Data(#"{"id_token_email":"someone@example.com","token":{"refresh_token":"example"}}"#.utf8)
let mail = try Identity.agy(Data(("go-keyring-base64:" + fake.base64EncodedString()).utf8))
precondition(mail == "someone@example.com")
let cache = Data(
    #"{"cachedUsageUtilization":{"fetchedAtMs":1710000000000,"accountUuid":"a","utilization":{"five_hour":{"utilization":14.1},"seven_day":{"utilization":50}}}}"#
        .utf8)
let now = Date(timeIntervalSince1970: 1_710_000_010)
let limits = try LimitSample.claude(cache, uuid: "a", now: now)
precondition(limits.windows.map(\.percent) == [86, 50])
precondition((try? LimitSample.claude(cache, uuid: "b", now: now)) == nil)
precondition((try? LimitSample.claude(cache, uuid: "a", now: now.addingTimeInterval(1000))) == nil)
func testDesktop() throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let profiles = DesktopProfiles(
        live: base.appendingPathComponent("Claude"), store: base.appendingPathComponent("slots"))
    let a = UUID().uuidString.lowercased()
    let b = UUID().uuidString.lowercased()
    func login(_ uuid: String) throws {
        try PrivateFile.write(
            JSONEncoder().encode(["lastKnownAccountUuid": uuid]),
            to: profiles.live.appendingPathComponent("config.json"))
    }
    try login(a)
    do {
        try profiles.switchTo(b) { false }
        fatalError("running app")
    } catch {}
    try profiles.switchTo(b) { true }
    let empty = try profiles.identity(profiles.live)
    precondition(empty == nil)
    try login(b)
    try profiles.switchTo(a) { true }
    let restored = try profiles.identity(profiles.live)
    precondition(restored == a)
    try profiles.switchTo(b) { true }
    let last = try profiles.identity(profiles.live)
    precondition(last == b)
}
try testDesktop()
let cx = Data(
    """
    {"timestamp":"2026-01-01T00:00:00Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":10,"output_tokens":2}}}}
    {"timestamp":"2026-01-01T00:00:01Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":10,"output_tokens":2}}}}
    {"timestamp":"2026-01-01T00:00:02Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":13,"output_tokens":3}}}}
    """.utf8)
precondition(NativeUsage.parse(cx, service: .codex, fallback: "a").map(\.input) == [10, 3])
let cl = Data(
    #"{"type":"assistant","timestamp":"2026-01-01T00:00:01Z","message":{"id":"m","usage":{"input_tokens":12,"cache_creation_input_tokens":4,"cache_read_input_tokens":7,"output_tokens":9}}}"#
        .utf8)
precondition(NativeUsage.parse(cl, service: .claude, fallback: "b").first?.input == 23)
print("PASS: AG quota, Claude quota, account binding, desktop swap/restore, independent token readers")

func checkExchange() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let scope = dir.appendingPathComponent("scope")
    defer { try? fm.removeItem(at: dir) }
    let a = Data("login-a".utf8)
    let b = Data("login-b".utf8)
    var live = a
    try PrivateFile.write(a, to: scope)
    let failing = LoginExchange(
        read: { live },
        write: { raw in
            live = raw
            if raw == b { throw HubError("simulated failure") }
        }, scope: scope)
    do {
        try failing.apply(original: a, next: b)
        fatalError("failed swap")
    } catch {}
    let rolledBack = try Data(contentsOf: scope)
    precondition(live == a && rolledBack == a)
    let exchange = LoginExchange(read: { live }, write: { live = $0 }, scope: scope)
    try exchange.apply(original: a, next: b)
    precondition(live == b && !fm.fileExists(atPath: scope.path))
    do {
        try exchange.apply(original: a, next: b)
        fatalError("state changed")
    } catch {}
    print("PASS: AG account exchange, rollback after partial writes, concurrent change")
}
try checkExchange()
if CommandLine.arguments.contains("--agy-json") {
    do {
        let real = try LimitSample.agy(FileHandle.standardInput.readDataToEndOfFile())
        print("Official Antigravity response parsed:", real.windows.count, "windows")
    } catch {
        print("Antigravity unavailable")
        exit(1)
    }
}

try checkMigration()
try checkRouteAddresses()
try checkLaunchPlans()
try checkRouteChanges()
try await checkRelayAttribution()
try await checkUsageFiles()
checkUsagePeriods()
try await checkCodexChange()
try await checkCodexDesktop()
try await checkAntigravityQuota()
