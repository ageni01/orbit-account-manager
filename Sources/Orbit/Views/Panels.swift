import AppKit
import OrbitCore
import SwiftUI

/// 表单只创建配置数据。认证、检测和写入由对应服务执行。
struct Inspector: View {
    @ObservedObject var model: Model
    let panel: Panel
    @State var alias = ""
    @State var email = ""
    @State var provider = Service.codex
    @State var error = ""
    @State var desktopConfirm = false
    @State var removing = false
    @State var endpoint = ""
    @State var kind = Endpoint.Kind.responses
    @State var secret = ""
    @State var mapped = ""
    @State var timeout = 120
    @State var retries = 2
    @State var bearer = true
    @State var effort = "medium"
    var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    func perform(_ action: () throws -> Void) {
        do {
            try action()
            model.sheet = nil
        } catch { self.error = error.localizedDescription }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch panel {
            case .add:
                Text("添加账号").font(.title2.bold())
                Picker("平台", selection: $provider) { ForEach(Service.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).onAppear { provider = model.addService }
                if provider == .claude {
                    Text("每个邮箱有独立的 Claude Code 配置。完成官方登录后请点刷新，邮箱核对成功后才可切换。").foregroundStyle(.secondary)
                    TextField("登录邮箱", text: $email)
                    TextField("名称（可选）", text: $alias)
                    Button("打开 Claude 官方登录") {
                        perform {
                            guard
                                !model.accounts.contains(where: {
                                    $0.service == provider
                                        && $0.email.caseInsensitiveCompare(address) == .orderedSame
                                })
                            else { throw HubError("该邮箱已存在，请打开详情继续登录") }
                            let a = Account(
                                service: .claude, email: address, alias: alias, plan: "待登录", reset: "未登录",
                                source: "Claude Code 独立配置")
                            model.local.append(a)
                            try model.persist()
                            try OfficialTools.login(a)
                            model.select("账号总览")
                        }
                    }.disabled(!Account.validEmail(address))
                } else {
                    Text(
                        provider == .ag
                            ? "先保存当前反重力登录，再在官方客户端登录另一个账号并再次收录。使用系统钥匙串时 macOS 可能要求授权。"
                            : "请在默认 Codex CLI 中登录，再收录当前账号。添加其他账号前，请先保存当前登录。")
                    Text("点击收录会在本机钥匙串保存该账号的登录副本，供以后切换。不会上传给第三方。").foregroundStyle(.secondary)
                    Button("收录当前 " + provider.rawValue + " 登录") {
                        perform {
                            try model.capture(provider)
                            model.select("账号总览")
                        }
                    }.disabled(model.busy).glassControl(primary: true)
                    if provider == .ag {
                        Button("只查看当前额度，不收录") {
                            model.sheet = nil
                            Task { await model.inspectActiveAG() }
                        }.disabled(model.busy)
                        Button("打开 agy 官方登录") {
                            perform {
                                guard model.appClosed("Antigravity") else { throw HubError("请先完全退出反重力桌面端") }
                                try OfficialTools.login(
                                    Account(service: .ag, email: "", alias: "", plan: "", reset: ""))
                            }
                        }
                    }
                }
            case .detail(let original):
                // 刷新期间保留详情页，直接显示新快照，避免继续使用打开面板时的旧值。
                let a = model.accounts.first(where: { $0.id == original.id }) ?? original
                HStack {
                    Mark(s: a.service)
                    Text(a.service.rawValue + " · " + a.displayPlan).font(.title2.bold())
                }
                Text(verbatim: a.email).textSelection(.enabled).font(.headline)
                if let workspace = a.workspaceSuffix {
                    Text(workspace).font(.callout).foregroundStyle(.secondary).help(a.externalID ?? "")
                }
                if a.service == .ag {
                    Text("官方 agy · " + (a.synced?.formatted(date: .abbreviated, time: .standard) ?? "尚未查询"))
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(a.source + " · " + (a.synced?.formatted() ?? "暂无额度同步时间")).foregroundStyle(.secondary)
                }
                HStack {
                    TextField("名称", text: $alias).onAppear { alias = a.alias }
                    Button("保存名称") {
                        perform {
                            model.aliases[a.id.uuidString] = alias
                            try model.persist()
                        }
                    }
                }
                if a.service == .ag, let sample = model.samples[a.id.uuidString] {
                    AntigravityWindows(sample: sample, historical: !a.current || a.quota == nil)
                } else {
                    HStack {
                        Meter(label: a.quotaLabel ?? a.service.window, amount: a.quota)
                        Meter(label: a.otherLabel ?? a.service.second, amount: a.weekly)
                    }
                    Text("主要额度重置 · " + a.reset)
                }
                if let issue = model.failures[a.id] { Text(issue).foregroundStyle(.orange).font(.callout) }
                if a.service == .claude, let uuid = a.externalID {
                    Text(
                        (try? model.desktop.identity(model.desktop.live)) == uuid.lowercased()
                            ? "桌面端 · 当前配置" : "桌面端 · 未选中"
                    ).font(.callout)
                }
                if a.service != .ag, let sample = model.samples[a.id.uuidString] {
                    DisclosureGroup("全部额度窗口 · 上次查询") {
                        ScrollView {
                            ForEach(sample.windows.indices, id: \.self) { i in
                                let w = sample.windows[i]
                                HStack {
                                    Text(w.name)
                                    Spacer()
                                    Text("\(w.percent)%")
                                    Text(w.reset?.formatted() ?? "未知").foregroundStyle(.secondary)
                                }
                            }
                        }.frame(maxHeight: 120)
                    }
                }
                if a.canSwitch || a.service == .ag {
                    Button(model.busy ? "请稍候…" : "查询官方额度") { Task { await model.fetchOne(a) } }
                        .disabled(model.busy || (a.service == .ag && !a.current))
                    if a.service == .ag {
                        if a.current && a.externalID != KeySlot.agy.account {
                            Text("登录方式已变，查额度无需重新收录。若需切换账号，请先更新登录副本。")
                                .font(.callout).foregroundStyle(.secondary)
                            Button("更新登录副本") { model.add(.ag) }.disabled(model.busy)
                        } else if !a.current {
                            Text("当前登录与此账号未匹配，仅展示历史快照。").font(.callout).foregroundStyle(.secondary)
                            Button("重新匹配当前登录") { Task { await model.inspectActiveAG(updateKnown: true) } }
                                .disabled(model.busy)
                        }
                    }
                    if a.service == .codex && a.current {
                        Text("这是新终端的默认登录。桌面端若仍显示其他邮箱，请保存工作后重启并核对账号。")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("管理 Codex 桌面登录") { model.sheet = .change(a) }
                    }
                }
                if a.service == .claude {
                    Button("在独立配置中登录 Claude Code") { perform { try OfficialTools.login(a) } }
                    if a.canSwitch {
                        Text("Claude Desktop 独立于 CLI。退出桌面端后可交换整套本地配置，首次切到新账号会打开空白配置，请在官方窗口登录对应邮箱。原配置保留。").font(
                            .callout)
                        Button(desktopConfirm ? "确认切换并打开 Claude Desktop" : "切换桌面配置") {
                            guard desktopConfirm else {
                                desktopConfirm = true
                                return
                            }
                            perform { try model.switchDesktop(a) }
                        }
                    }
                }
                if a.service == .ag { Button("打开 Antigravity") { model.openDesktop("Antigravity") } }
                if removing && a.service == .claude {
                    Text("移除只删除工作台记录，独立配置仍保留。如需注销请先在对应 CLI 执行 /logout。").font(.caption)
                }
                Button(removing ? "确认移除工作台记录" : "移除账号", role: .destructive) {
                    guard removing else {
                        removing = true
                        return
                    }
                    perform {
                        if a.service != .claude { try KeySlot.saved(a.id).forget() }
                        model.local.removeAll { $0.id == a.id }
                        model.aliases[a.id.uuidString] = nil
                        model.samples[a.id.uuidString] = nil
                        try LocalStore.save(model.samples, "limits.json")
                        try model.persist()
                    }
                }
            case .change(let a):
                Text("切换 " + a.service.rawValue + " 登录").font(.title2.bold())
                Text("当前　" + (model.accounts.first { $0.service == a.service && $0.current }?.identity ?? "未识别"))
                Text("切换至　" + a.identity).bold()
                switch a.service {
                case .codex: EmptyView()  // 由 CodexSwitchPanel 处理独立的桌面重启流程。
                case .claude: Text("从本应用启动的 Claude Code 默认会话将使用目标配置。已有会话保持原登录。切换桌面端请点账号名称。")
                case .ag: Text("请先完全退出 Antigravity 和 agy 会话。将保留原登录副本、替换官方钥匙串登录，重启桌面端。若授权失效需重新登录。")
                }
                Button(model.busy ? "请稍候…" : "确认切换") { Task { await model.activate(a) } }.disabled(model.busy)
                    .glassControl(primary: true)
            case .channel: endpointForm(false)
            case .proxy: endpointForm(true)
            case .launch(let service):
                Text("启动 " + (service == .codex ? "Codex CLI" : "Claude Code")).font(.title2.bold())
                if let i = Service.allCases.firstIndex(of: service) {
                    Text("渠道 · " + model.routing.routes[i])
                    Text("网络 · " + model.routing.proxies[i])
                    if let item = model.routing.endpoints.first(where: { $0.name == model.routing.routes[i] }) {
                        Text(item.address + "\n" + item.model).textSelection(.enabled)
                        Text("第三方服务商可能收到你的提示、代码和上下文。请确认信任此地址及工作目录。").foregroundStyle(.orange)
                    } else {
                        Text("未指定自定义渠道，将沿用工具本身的配置（包括已有中转设置）。")
                    }
                }
                Button("选择项目并打开终端") {
                    perform {
                        try LaunchTicket.open(
                            service, routing: model.routing,
                            profile: model.accounts.first { $0.service == service && $0.current })
                    }
                }
            case .remove(let item):
                Text("删除“" + item.name + "”？").font(.title2.bold())
                Text(item.address).textSelection(.enabled)
                if !item.kind.proxy { Text("\(item.kind.rawValue) · \(item.model) · \(item.timeout) 秒") }
                Text("将移除该配置和对应密钥，关联选项恢复默认。已运行的进程不受影响。")
                Button("确认删除", role: .destructive) {
                    perform {
                        if !item.kind.proxy { try ChannelVault.remove(item.id) }
                        model.routing.remove(item)
                    }
                }
            case .settings:
                Text("偏好设置").font(.title2.bold())
                Toggle("定时查询已收录账号额度", isOn: $model.online)
                Text("主窗口打开时约每 10 分钟查询 Codex、Claude Code 和反重力当前登录。关闭后只刷新本机数据。").foregroundStyle(.secondary)
                Button("立即刷新") {
                    model.sheet = nil
                    Task { await model.refresh(forceAG: true) }
                }.disabled(model.busy)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            Divider()
            HStack {
                Text("本地工作台").foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { model.sheet = nil }.keyboardShortcut(.cancelAction)
            }
        }.textFieldStyle(.roundedBorder).padding(24).frame(width: 500)
    }
    func endpointForm(_ proxy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(proxy ? "网络代理" : "自定义中转").font(.title2.bold())
            TextField("名称", text: $alias)
            Picker("协议", selection: $kind) {
                ForEach(Endpoint.Kind.allCases.filter { $0.proxy == proxy }, id: \.self) {
                    Text($0.rawValue).tag($0)
                }
            }
            TextField(proxy ? "http://127.0.0.1:7890" : "完整 Base URL，按服务商要求填写路径", text: $endpoint)
            if !proxy {
                TextField("模型 ID", text: $mapped)
                SecureField("API 密钥 · 保存到 macOS 钥匙串", text: $secret)
                Stepper("超时 \(timeout) 秒", value: $timeout, in: 5...600, step: 5)
                if kind == .responses {
                    Stepper("请求重试 \(retries) 次", value: $retries, in: 0...5)
                    Picker("推理强度", selection: $effort) {
                        ForEach(["low", "medium", "high", "xhigh"], id: \.self) { Text($0) }
                    }
                } else {
                    Toggle("Bearer 认证（关闭时使用 x-api-key）", isOn: $bearer)
                }
            }
            Button("保存") {
                perform {
                    let entry = Endpoint(
                        name: alias.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, address: endpoint,
                        model: mapped, timeout: timeout, retries: retries, bearer: bearer, effort: effort)
                    try entry.validate()
                    guard !model.routing.endpoints.contains(where: { $0.name == entry.name }) else {
                        throw HubError("名称已存在")
                    }
                    if !proxy { try ChannelVault.put(secret, id: entry.id) }
                    var next = model.routing
                    next.endpoints.append(entry)
                    do { try LocalStore.save(next, "routes.json") } catch {
                        if !proxy { try? ChannelVault.remove(entry.id) }
                        throw error
                    }
                    model.routing = next
                    secret = ""
                }
            }.disabled(kind.proxy != proxy || (!proxy && secret.isEmpty)).glassControl(primary: true)
        }.onAppear { kind = proxy ? .http : .responses }
    }
}

/// 一行对应一组官方额度。模型、周期和重置时间保持在同一行，防止不同周期被误读。
private struct AntigravityWindows: View {
    let sample: LimitSample
    let historical: Bool
    var body: some View {
        let rows = historical ? sample.windows : sample.available
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(historical ? "上次查询 · 历史快照" : "官方剩余额度").font(.headline)
                Spacer()
                Text("重置时间").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 9) {
                    ForEach(rows.indices, id: \.self) { index in
                        let w = rows[index]
                        HStack(spacing: 10) {
                            Meter(label: w.name, amount: w.percent)
                            Spacer()
                            Text(w.reset?.formatted(date: .abbreviated, time: .shortened) ?? "官方未提供")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
            }.frame(height: min(CGFloat(rows.count) * 41, 210))
        }.padding(14).frost(14, tint: Service.ag.tint)
    }
}
