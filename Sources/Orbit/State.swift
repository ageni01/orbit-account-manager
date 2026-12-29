import AppKit
import OrbitAdapters
import OrbitCore
import SwiftUI

extension Service {
    var tint: Color {
        switch self {
        case .codex: Color(red: 0.05, green: 0.58, blue: 0.49)
        case .claude: Color(red: 0.84, green: 0.39, blue: 0.2)
        case .ag: Color.indigo
        }
    }
    var icon: String {
        switch self {
        case .codex: "terminal.fill"
        case .claude: "sun.max.fill"
        case .ag: "mountain.2.fill"
        }
    }
    var window: String { self == .ag ? "主要额度" : "5 小时" }
    var second: String { self == .ag ? "其他额度" : "每周" }
}
/// 仅负责应用状态与任务调度。文件格式、额度协议和日志解析都留在适配器中。
@MainActor final class Model: ObservableObject {
    @Published var look = Look.load() { didSet { look.save() } }
    @Published var accounts: [Account] = []
    @Published var section = "账号总览"
    @Published private(set) var routing = Routing()
    @Published private(set) var routeError: String?
    private let routeStore = RouteStore(file: LocalStore.dir.appendingPathComponent("routes.json"))

    init() { reloadRoutes() }

    func reloadRoutes() {
        do {
            routing = try routeStore.load()
            routeError = nil
        } catch {
            routeError = error.localizedDescription
        }
    }

    func saveRoutes(_ next: Routing, key: String? = nil) throws {
        if let routeError { throw HubError(routeError) }
        let notice = try routeStore.save(
            next, replacing: routing, key: key,
            insert: ChannelVault.put, remove: ChannelVault.remove)
        routing = next
        if let notice { message = notice }
    }

    private func updateRoutes(_ edit: (inout Routing) throws -> Void) {
        var next = routing
        do {
            try edit(&next)
            try saveRoutes(next)
        } catch {
            message = error.localizedDescription
            reloadRoutes()
        }
    }

    func selection(for service: Service, proxy: Bool = false) -> Binding<String> {
        Binding(
            get: { self.routing.selection(for: service, proxy: proxy) },
            set: { choice in
                self.updateRoutes { try $0.select(choice, for: service, proxy: proxy) }
            })
    }

    func resetRoutes(for service: Service? = nil) {
        updateRoutes { $0.reset(service) }
    }
    @Published var period = 1 { didSet { aggregate() } }
    @Published var tool = 0 { didSet { aggregate() } }
    @Published var search = ""
    @Published var sheet: Panel?
    @Published var history: [String] = []
    @Published var stamp = "尚未同步"
    @Published var message: String?
    @Published var busy = false
    @Published var failures: [UUID: String] = [:]
    @Published var addService: Service = .codex
    @Published var temporaryQuota: LimitSample?
    @Published private(set) var agyNotice: String?
    @Published var codexDesktop = CodexDesktop.detect()
    @Published var pendingCodex: PendingCodex? = UserDefaults.standard.data(forKey: "codex.pending")
        .flatMap { try? JSONDecoder().decode(PendingCodex.self, from: $0) }
    {
        didSet {
            if let pendingCodex {
                UserDefaults.standard.set(try? JSONEncoder().encode(pendingCodex), forKey: "codex.pending")
            } else {
                UserDefaults.standard.removeObject(forKey: "codex.pending")
            }
        }
    }
    func add(_ service: Service) {
        addService = service
        sheet = .add
    }
    // “只查看”不写账号库。工具栏只为核验成功且已收录的账号更新快照。
    func inspectActiveAG(updateKnown: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if updateKnown {
                try await syncAntigravity(showPreview: true)
            } else {
                temporaryQuota = try await OfficialTools.antigravity().preview()
            }
        } catch {
            temporaryQuota = nil
            message = error.localizedDescription
        }
    }
    // 只在数据刷新、周期或工具变化时重算，避免每次输入和悬停都遍历整月记录。
    private var rows: [Reading] = []
    @Published var range = Period(1)
    @Published var report = UsageReport(events: [], buckets: 1)
    func aggregate() {
        let window = Period(period)
        range = window
        let service: Service? = tool == 0 ? nil : Service.allCases[tool - 1]
        report = UsageReport(
            events: rows.compactMap { $0.event(window) }, buckets: window.buckets, filter: service)
    }
    @Published var usageStatus = "正在读取本机会话"
    @Published var online = UserDefaults.standard.bool(forKey: "independentQuota") {
        didSet { UserDefaults.standard.set(online, forKey: "independentQuota") }
    }
    let switcher = Switcher(home: LocalStore.home)
    var local: [Account] = LocalStore.load("local.json", fallback: [Account]())
    var aliases = LocalStore.load("names.json", fallback: [String: String]())
    var list: [Account] {
        let result = accounts.filter { item in
            (section == "账号总览" || section == item.service.rawValue || (section == "低额度" && item.low)
                || (section == "暂无额度" && item.quota == nil))
                && (search.isEmpty
                    || [
                        item.email, item.alias, item.plan, item.displayPlan, item.workspaceSuffix ?? "",
                        item.service.rawValue,
                    ].joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
        switch look.sort {
        case 1: return result.sorted { ($0.quota ?? 101) < ($1.quota ?? 101) }
        case 2: return result.sorted { $0.current && !$1.current }
        case 3: return result.sorted { $0.email.localizedCaseInsensitiveCompare($1.email) == .orderedAscending }
        default: return result
        }
    }
    func select(_ name: String) {
        section = name
        search = ""
    }
    let desktop = DesktopProfiles(
        live: LocalStore.home.appendingPathComponent("Library/Application Support/Claude"),
        store: LocalStore.dir.appendingPathComponent("DesktopProfiles"))
    @Published var samples = LocalStore.load("limits.json", fallback: [String: LimitSample]())
    var monitored: [Account] { accounts.filter { $0.canSwitch && $0.service != .ag } }

    func loadAccounts() {
        let active = switcher.current()
        var updated = false
        for i in local.indices where local[i].service == .claude {
            guard let user = try? OfficialTools.claudeUser(local[i]) else {
                if local[i].canSwitch {
                    local[i].canSwitch = false
                    local[i].current = false
                    local[i].reset = "需重新登录"
                    updated = true
                }
                continue
            }
            if !local[i].canSwitch {
                local[i].externalID = user.accountUuid
                local[i].canSwitch = true
                local[i].source = "Claude Code 独立配置"
                local[i].plan = user.planDisplayName ?? "Claude Code"
                local[i].reset = "未查询"
                local[i].current = !local.contains(where: { $0.service == .claude && $0.current })
                updated = true
            }
        }
        if updated {
            do { try LocalStore.save(local, "local.json") } catch { message = error.localizedDescription }
        }
        accounts = local.map { original in
            var a = original
            if let alias = aliases[a.id.uuidString] { a.rename(alias) }
            if a.service == .codex {
                a.current = active?.belongs(to: a) == true
            }
            if a.service == .ag && agyNotice != nil { a.current = false }
            if a.canSwitch || a.service == .ag, let sample = samples[a.id.uuidString] {
                sample.display(&a)
                if Date().timeIntervalSince(sample.read) > 900 {
                    a.reset = "历史快照"
                    a.quota = nil
                    a.weekly = nil
                }
            }
            if a.service == .ag && !a.current && a.synced != nil {
                a.reset = "历史快照"
                a.quota = nil
                a.weekly = nil
            }
            if failures[a.id] != nil {
                a.reset = "查询失败"
                a.quota = nil
                a.weekly = nil
            }
            return a
        }
        if let pendingCodex, !accounts.contains(where: { $0.id == pendingCodex.accountID && $0.current }) {
            self.pendingCodex = nil
        }
    }
    func capture(_ service: Service) throws {
        let a = try ManagedSession.capture(service, accounts: local)
        if service == .ag {
            agyNotice = nil
            temporaryQuota = nil
            failures[a.id] = nil
        }
        local.removeAll { $0.id == a.id }
        for i in local.indices where local[i].service == service { local[i].current = false }
        local.append(a)
        try persist()
        history.insert("收录 · " + a.identity, at: 0)
    }
    /// 官方客户端可能切换了登录方式或账号。仅把结果绑定给本次前后两次校验一致的邮箱。
    /// 旧的钥匙串登录副本及其类型保持不变，查询额度无需迁移或重新收录凭据。
    private func syncAntigravity(expected: UUID? = nil, showPreview: Bool = false) async throws {
        let previous = local.first { $0.service == .ag && $0.current }
        do {
            let result = try await OfficialTools.antigravity().read(accounts: local, expected: expected)
            temporaryQuota = showPreview ? result.sample : nil
            guard let match = result.account, local.selectAccount(match.id, for: .ag)
            else {
                agyNotice = "当前反重力登录未匹配到唯一的已收录邮箱。可以只查看额度，或收录当前登录。"
                loadAccounts()
                return
            }
            agyNotice = nil
            for i in local.indices where local[i].service == .ag {
                failures[local[i].id] = nil
            }
            try publish(result.sample, for: match)
        } catch {
            temporaryQuota = nil
            if let issue = error as? AntigravityQuota.Failure {
                switch issue {
                case .wrongAccount, .changed, .signIn, .unknownIdentity: agyNotice = issue.localizedDescription
                default: break
                }
            }
            if let id = expected ?? previous?.id { failures[id] = error.localizedDescription }
            loadAccounts()
            history.insert("反重力额度 · " + error.localizedDescription, at: 0)
            throw error
        }
    }
    func query(_ a: Account) async throws {
        if a.service == .ag {
            try await syncAntigravity(expected: a.id)
            return
        }
        let sample: LimitSample
        if a.service == .codex {
            // 默认客户端可能已刷新令牌。当前账号优先使用刚核对的本机登录，其他账号读取各自的钥匙串副本。
            let credential: Switcher.Tokens
            if let active = switcher.current(), active.belongs(to: a) {
                credential = active
            } else {
                credential = try ManagedSession.codex(a)
            }
            let result = try await CodexQuota.fetch(credential)
            let snapshot = try result.snapshot(for: a)
            sample = snapshot.sample
            if let i = local.firstIndex(where: { $0.id == a.id }) { local[i].plan = snapshot.plan }
        } else {
            sample = try await OfficialTools.claudeUsage(a)
        }
        try publish(sample, for: a)
    }
    /// 先更新可见状态，再保存元数据。登录文件已写入时，缓存落盘错误不能误报成登录失败。
    private func publish(_ sample: LimitSample, for a: Account) throws {
        guard local.contains(where: { $0.id == a.id }) else { return }
        failures[a.id] = nil
        samples[a.id.uuidString] = sample
        loadAccounts()
        try LocalStore.save(local, "local.json")
        try LocalStore.save(samples, "limits.json")
    }
    func fetchOne(_ a: Account) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await query(a)
            if a.service != .ag { sheet = nil }
        } catch {
            // 反重力详情直接显示错误，用户可以在原处重试。
            if a.service == .ag { return }
            failures[a.id] = error.localizedDescription
            loadAccounts()
            sheet = nil
            message = error.localizedDescription
            history.insert("查询失败 · " + a.identity + " · " + error.localizedDescription, at: 0)
        }
    }
    func refresh(forceAG: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        loadAccounts()
        let start = min(Period(1).start, Period(2).start)
        rows = await NativeUsage.shared.scan(home: LocalStore.home, profiles: OfficialTools.profiles, since: start)
        aggregate()
        let skipped = await NativeUsage.shared.skipped
        usageStatus = "来自三家本机会话 · 含缓存 · 无法确认渠道的记录单列" + (skipped > 0 ? " · 跳过 \(skipped) 个文件" : "")
        if online {
            // 一次刷新只查一遍当前登录。之前的选择过期或失效也能在下次成功时自动恢复。
            if !Task.isCancelled, accounts.contains(where: { $0.service == .ag }) {
                let active = accounts.first { $0.service == .ag && $0.current }
                let fresh =
                    active.map {
                        failures[$0.id] == nil && $0.quota != nil
                            && Date().timeIntervalSince($0.synced ?? .distantPast) < 590
                    } ?? false
                if forceAG || !fresh {
                    do { try await syncAntigravity() } catch { /* syncAntigravity 已将错误显示在该账号及操作记录中。 */  }
                }
            }
            for a in monitored {
                if !online || Task.isCancelled { break }
                if let date = a.synced, Date().timeIntervalSince(date) < 590 { continue }
                do { try await query(a) } catch {
                    failures[a.id] = error.localizedDescription
                    loadAccounts()
                    history.insert("额度 · " + a.identity + " · " + error.localizedDescription, at: 0)
                }
            }
        }
        stamp = Date().formatted(date: .omitted, time: .standard)
        history = Array(history.prefix(100))
    }
    func appClosed(_ app: String) -> Bool {
        !NSWorkspace.shared.runningApplications.contains {
            $0.bundleURL?.lastPathComponent == app + ".app" && !$0.isTerminated
        }
    }
    func observeCodex() {
        codexDesktop = CodexDesktop.detect()
        if !busy { loadAccounts() }
    }

    /// 只有用户明确选择了带应用名称的按钮，才传入 reopen。稍后重启时不重复写入凭据。
    func changeCodex(
        _ account: Account, changeLogin: Bool, reopen: CodexDesktopState?,
        progress: (String) -> Void
    ) async throws {
        guard !busy else { throw HubError("正在同步，请稍后再试") }
        busy = true
        defer {
            busy = false
            observeCodex()
        }
        if changeLogin {
            guard let original = accounts.first(where: { $0.service == .codex && $0.current }),
                account.canSwitch, local.contains(where: { $0.id == account.id })
            else {
                throw HubError("请先收录当前 Codex 登录")
            }
            progress("正在核对邮箱、工作区和官方额度…")
            let change = CodexChange(store: switcher, original: original, target: account)
            let snapshot = try await change.apply(credential: ManagedSession.codex(account)) { before in
                progress("正在备份并更新默认登录…")
                try KeySlot.saved(original.id).write(before, allowCreate: true)
            }
            guard local.selectAccount(account.id, for: .codex),
                let index = local.firstIndex(where: { $0.id == account.id && $0.service == .codex })
            else {
                throw HubError("默认登录已写入，但本地账号列表已变化。请刷新并核对邮箱。")
            }
            local[index].plan = snapshot.plan
            codexDesktop = CodexDesktop.detect()
            pendingCodex = codexDesktop == nil ? nil : PendingCodex(accountID: account.id, changedAt: Date())
            history.insert("已切换 Codex 默认登录 · " + account.identity, at: 0)
            do { try publish(snapshot.sample, for: account) } catch {
                throw HubError("默认登录已写入，工作台数据保存失败。请检查磁盘空间后刷新。")
            }
        }
        guard let app = reopen else { return }
        let matches = { [switcher] in switcher.current()?.belongs(to: account) == true }
        guard matches() else { throw HubError("登录已发生变化，已停止重启") }
        if pendingCodex?.accountID != account.id {
            pendingCodex = PendingCodex(accountID: account.id, changedAt: Date())
        }
        progress(app.running ? "正在等待 \(app.name) 退出…" : "正在打开 \(app.name)…")
        try await CodexDesktop.reopen(expected: app, matchesLogin: matches) { progress("正在打开 \(app.name)…") }
        history.insert("已打开 \(app.name) · 待核对桌面邮箱", at: 0)
    }

    func confirmCodex(_ account: Account) throws {
        observeCodex()
        guard let pendingCodex, pendingCodex.accountID == account.id,
            pendingCodex.step(codexDesktop) == .verify,
            switcher.current()?.belongs(to: account) == true
        else {
            throw HubError("桌面应用或登录已变化，请重新核对")
        }
        self.pendingCodex = nil
        history.insert("已确认 Codex 桌面账号 · " + account.identity, at: 0)
    }
    func activate(_ account: Account) async {
        guard !busy, account.canSwitch else { return }
        busy = true
        defer { busy = false }
        do {
            switch account.service {
            case .codex: throw HubError("请在 Codex 切换面板选择是否重启")
            case .claude:
                _ = try OfficialTools.claudeUser(account)
            case .ag:
                guard appClosed("Antigravity") else { throw HubError("请先完全退出 Antigravity 后重试") }
                try ManagedSession.switchAgy(account, accounts: local)
                agyNotice = nil
                temporaryQuota = nil
            }
            guard local.selectAccount(account.id, for: account.service) else {
                throw HubError("本地账号列表已变化，请刷新并核对邮箱。")
            }
            try persist()
            history.insert("已切换 · " + account.identity, at: 0)
            sheet = nil
            if account.service == .ag { openDesktop("Antigravity") }
        } catch {
            sheet = nil
            message = "切换未完成 · " + error.localizedDescription
        }
    }
    func openDesktop(_ name: String) {
        if !NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/" + name + ".app")) {
            message = "请手动打开 " + name
        }
    }
    func switchDesktop(_ account: Account) throws {
        let user = try OfficialTools.claudeUser(account)
        try desktop.switchTo(user.accountUuid) { self.appClosed("Claude") }
        history.insert("打开 Claude Desktop 配置 · " + account.identity, at: 0)
        openDesktop("Claude")
    }
    func persist() throws {
        try LocalStore.save(local, "local.json")
        try LocalStore.save(aliases, "names.json")
        loadAccounts()
    }
}
enum Panel: Identifiable {
    case add
    case detail(Account)
    case change(Account)
    case settings, channel, proxy
    case edit(Endpoint)
    case launch(Service)
    case remove(Endpoint)
    var id: String { String(describing: self) }
}
