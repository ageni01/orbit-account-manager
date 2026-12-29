import AppKit
import OrbitCore
import SwiftUI

struct Mark: View {
    let s: Service
    var body: some View {
        Image(systemName: s.icon).font(.system(size: 17, weight: .medium))
            .foregroundStyle(s.tint).frame(width: 36, height: 36)
            .background(s.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
    }
}
/// 共用额度条。缺失值显示破折号，避免误判为已耗尽。
struct Meter: View {
    var motion = Motion()
    @Environment(\.look) var look
    let label: String
    let amount: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(label).lineLimit(1).help(label).foregroundStyle(.secondary).font(.system(size: 12))
                Spacer()
                Text(amount.map { "\($0)%" } ?? "—").monospacedDigit().fontWeight(.semibold)
                    .foregroundStyle((amount ?? 100) <= 20 ? Color.orange : Color.primary)
            }
            GeometryReader { g in
                Capsule().fill(.secondary.opacity(0.13)).overlay(alignment: .leading) {
                    Capsule().fill((amount ?? 100) <= 20 ? Color.orange : look.hues[0])
                        .frame(width: g.size.width * CGFloat(amount ?? 0) / 100)
                }
            }.frame(height: 5).animation(motion.spring, value: amount)
        }.frame(minWidth: 95, maxWidth: 170)
    }
}
struct Sidebar: View {
    @Namespace private var selection
    var motion = Motion()
    @State private var hovered: String?

    @ObservedObject var model: Model
    func link(_ name: String, _ icon: String, _ n: Int? = nil, _ color: Color = .accentColor) -> some View {
        let active = model.section == name
        return Button {
            model.select(name)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 20)
                Text(name).fontWeight(active ? .semibold : .regular)
                Spacer()
                if let n { Text("\(n)").font(.callout).foregroundStyle(.secondary) }
            }.padding(.horizontal, 11).frame(height: 34)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 12).fill(model.look.hues[0].opacity(0.16))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.35)))
                            .matchedGeometryEffect(id: "focus", in: selection)
                    } else if hovered == name {
                        RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.045))
                    }
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { inside in
            if inside { hovered = name } else if hovered == name { hovered = nil }

        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "circle.hexagongrid.fill").font(.system(size: 24)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(
                        model.look.hues[0].gradient, in: RoundedRectangle(cornerRadius: 11))
                Text("工作台").font(.system(size: 23, weight: .bold, design: .rounded))
            }.padding(.leading, 10).padding(.bottom, 16)
            link("账号总览", "square.grid.2x2.fill", model.accounts.count)
            link("用量统计", "chart.bar.xaxis")
            link("渠道与代理", "arrow.triangle.branch")
            link("低额度", "battery.25percent", model.accounts.filter(\.low).count, .orange)
            link(
                "暂无额度", "person.crop.circle.badge.exclamationmark",
                model.accounts.filter { $0.quota == nil }.count, .secondary)
            Text("平台").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 22).padding(.leading, 12)
                .padding(.bottom, 4)
            ForEach(Service.allCases) { s in
                link(s.rawValue, s.icon, model.accounts.filter { $0.service == s }.count, s.tint)
            }
            Spacer()
            link("操作记录", "clock.arrow.circlepath", nil, .secondary)
            Button {
                model.sheet = .settings
            } label: {
                Label("偏好设置", systemImage: "gearshape").frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }.buttonStyle(.plain).keyboardShortcut(",")
            Divider()
            Label("本机数据 · 5 分钟刷新", systemImage: "eye").foregroundStyle(.secondary).font(.caption).padding(10)
        }.padding(.horizontal, 12).padding(.vertical, 18).frame(width: 196).frost(22).padding(.leading, 14)
            .padding(.vertical, 14).animation(motion.spring, value: model.section)
    }
}
struct Dashboard: View {
    @State private var customization = false
    @State private var rotations = 0
    @State private var hovered: UUID?
    var motion = Motion()
    private var look: Look { model.look }

    @ObservedObject var model: Model
    func row(_ a: Account) -> some View {
        HStack(spacing: 16) {
            Button {
                model.sheet = .detail(a)
            } label: {
                HStack(spacing: 12) {
                    Mark(s: a.service)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(a.alias.isEmpty ? a.email : a.alias).font(.system(size: 14, weight: .semibold))
                                .lineLimit(1).truncationMode(.middle)
                            Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                            if a.current {
                                Text(a.service == .codex ? "默认登录" : "当前")
                                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.green)
                                    .padding(.horizontal, 6).padding(.vertical, 2).background(
                                        .green.opacity(0.11), in: Capsule()
                                    )
                                    .fixedSize().help(
                                        a.service == .codex ? "新启动的默认 Codex CLI 使用该账号，桌面端需另行核对" : "当前账号")
                            }
                        }
                        if !a.alias.isEmpty {
                            Text(verbatim: a.email).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        }
                        if !look.compact {
                            Text(a.service.rawValue + " · " + a.displayPlan).font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }.frame(width: 252, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(a.identity + " · 点击编辑名称")
            Meter(label: a.quotaLabel ?? a.service.window, amount: a.quota)
            if look.secondary { Meter(label: a.otherLabel ?? a.service.second, amount: a.weekly) }
            if look.resets {
                Text(a.reset).foregroundStyle(a.quota == nil ? Color.orange : .secondary).frame(
                    width: 98, alignment: .leading)
            }
            Spacer(minLength: 0)
            Button(a.current || !a.canSwitch ? "详情" : "切换") {
                model.sheet = a.current || !a.canSwitch ? .detail(a) : .change(a)
            }.glassControl().controlSize(.regular).frame(width: 70)
        }.padding(.horizontal, 18).frame(height: look.compact ? 54 : 70)
            .background(hovered == a.id ? look.hues[0].opacity(0.075) : .clear)
            .animation(motion.quick, value: hovered == a.id)
            .onHover { over in if over { hovered = a.id } else if hovered == a.id { hovered = nil } }
    }
    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text(model.section).font(.system(size: 25, weight: .bold))
                    Spacer()
                    Button {
                        customization.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .glassControl().help("自定义工作台")
                    .popover(isPresented: $customization, arrowEdge: .bottom) { Personalize(look: $model.look) }
                    if model.section == "渠道与代理" {
                        Button("添加代理") { model.sheet = .proxy }.disabled(model.routeError != nil)
                        Button("添加中转站") { model.sheet = .channel }.glassControl(primary: true).disabled(
                            model.routeError != nil)
                    } else if model.section == "用量统计" {
                        Picker("", selection: $model.period) {
                            Text("今日").tag(0)
                            Text("本周").tag(1)
                            Text("本月").tag(2)
                        }.pickerStyle(.segmented).frame(width: 215)
                    } else {
                        Button {
                            rotations += 1
                            Task { await model.refresh(forceAG: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise").rotationEffect(
                                .degrees(motion.enabled ? Double(rotations) * 360 : 0)
                            ).animation(motion.spring, value: rotations)
                        }.glassControl().disabled(model.busy).help("刷新本机与已启用的额度来源").keyboardShortcut("r")
                        if model.accounts.contains(where: { $0.service == .ag }) {
                            Button {
                                Task { await model.inspectActiveAG(updateKnown: true) }
                            } label: {
                                Image(systemName: "gauge.with.dots.needle.50percent")
                            }
                            .help("查询反重力当前额度并更新匹配的账号").disabled(model.busy).glassControl()
                        }
                        Button {
                            model.add(Service(rawValue: model.section) ?? .codex)
                        } label: {
                            Label("添加账号", systemImage: "plus")
                        }.glassControl(primary: true).keyboardShortcut("n")
                    }
                }.controlSize(.large)
                if let notice = model.agyNotice, model.section == "账号总览" || model.section == Service.ag.rawValue {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.questionmark").foregroundStyle(.orange)
                        Text(notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("重新查询") { Task { await model.inspectActiveAG(updateKnown: true) } }.disabled(
                            model.busy)
                    }.padding(12).frost(16, tint: .orange)
                }
                if let sample = model.temporaryQuota {
                    HStack {
                        Text("反重力 · 当前登录").font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(sample.windows.indices, id: \.self) { index in
                                    let w = sample.windows[index]
                                    Text("\(w.name)  \(w.percent)%").help(w.reset?.formatted() ?? "未知重置时间")
                                }
                            }
                        }
                        Text(sample.read.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
                        Button {
                            model.temporaryQuota = nil
                        } label: {
                            Image(systemName: "xmark")
                        }
                    }.padding(12).frost()
                }
                if let pending = model.pendingCodex,
                    let account = model.accounts.first(where: { $0.id == pending.accountID && $0.current }),
                    model.section == "账号总览" || model.section == Service.codex.rawValue
                {
                    CodexReminder(model: model, pending: pending, account: account)
                }
                page.id(model.section)
                    .transition(.opacity.combined(with: .offset(y: motion.enabled ? 7 : 0)))
            }.padding(.horizontal, 24).padding(.vertical, 20).frame(
                maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
            )
            .animation(motion.spring, value: model.section)
            .animation(motion.spring, value: look.cards)
            .animation(motion.spring, value: look.secondary)
            .animation(motion.spring, value: look.resets)
            .animation(motion.spring, value: look.compact)
            .animation(motion.spring, value: look.sort)
        }.background(WorkspaceBackground())
            .frame(minWidth: 1040, minHeight: 640)
            .alert(
                "工作台", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })
            ) {
                Button("知道了") { model.message = nil }
            } message: {
                Text(model.message ?? "")
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                model.observeCodex()
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            ) { _ in
                if model.pendingCodex != nil { model.codexDesktop = CodexDesktop.detect() }
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.didTerminateApplicationNotification)
            ) { _ in
                if model.pendingCodex != nil { model.codexDesktop = CodexDesktop.detect() }
            }
            .sheet(item: $model.sheet) { panel in
                Group {
                    if case .change(let account) = panel, account.service == .codex {
                        CodexSwitchPanel(model: model, account: account)
                    } else {
                        Inspector(model: model, panel: panel)
                    }
                }.presentationBackground(.thinMaterial)
            }
    }

    @ViewBuilder private var page: some View {
        if model.section == "用量统计" {
            Usage(model: model)
        } else if model.section == "渠道与代理" {
            Routes(model: model)
        } else if model.section == "操作记录" {
            List(model.history.indices, id: \.self) { Text(model.history[$0]) }.scrollContentBackground(.hidden)
                .frost()
        } else {
            VStack(spacing: 14) {
                if look.cards {
                    HStack(spacing: 14) {
                        ForEach(Service.allCases) { s in
                            let a = model.accounts.first { $0.service == s && $0.current }
                            let route = s == .ag ? "官方工具" : model.routing.selection(for: s)
                            OverviewCard(service: s, account: a, route: route) {
                                if model.accounts.contains(where: { $0.service == s }) {
                                    model.select(s.rawValue)
                                } else {
                                    model.add(s)
                                }
                            }
                        }
                    }.transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
                if model.accounts.isEmpty {
                    Welcome(model: model)
                } else {
                    HStack {
                        Text("账号列表").font(.headline)
                        Text("\(model.list.count)").foregroundStyle(.secondary)
                        Spacer()
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("搜索邮箱、名称或套餐", text: $model.search).textFieldStyle(.plain)
                        }.padding(.horizontal, 12).padding(.vertical, 8).frame(width: 226).frost(16)
                    }
                    VStack(spacing: 0) {
                        HStack(spacing: 16) {
                            Text("名称 / 邮箱 / 套餐").frame(width: 252, alignment: .leading)
                            Text("主要额度剩余").frame(minWidth: 95, maxWidth: 170, alignment: .leading)
                            if look.secondary {
                                Text("其他额度剩余").frame(minWidth: 95, maxWidth: 170, alignment: .leading)
                            }
                            if look.resets { Text("主要额度重置").frame(width: 98, alignment: .leading) }
                            Spacer(minLength: 0)
                            Text("操作").frame(width: 70)
                        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).frame(height: 35)
                            .background(.secondary.opacity(0.055))
                        Divider()
                        ScrollView {
                            let rows = model.list
                            LazyVStack(spacing: 0) {
                                ForEach(rows) { a in
                                    row(a)
                                    if a.id != rows.last?.id { Divider().padding(.horizontal, 18) }
                                }
                                if rows.isEmpty {
                                    Text(model.accounts.isEmpty ? "点击右上角「添加账号」，收录当前登录或创建 Claude 配置" : "没有匹配的账号")
                                        .foregroundStyle(.secondary).padding(40)
                                }
                            }
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 18)).frost()
                }
                HStack {
                    Label(model.busy ? "正在同步…" : "本机刷新 · " + model.stamp, systemImage: "clock")
                    Spacer()
                    Text(model.online ? "橙色表示剩余 ≤ 20%" : "联网额度已关闭 · 可在偏好设置开启")
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// 首次启动不读取第三方管理器的凭据库，用户决定收录哪个官方账号。
private struct Welcome: View {
    @ObservedObject var model: Model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                Text("连接你的账号").font(.title2.bold())
                Text("每个平台单独授权。点击账号名称可以查看全部额度、编辑名称或管理登录。").foregroundStyle(.secondary)
                ForEach(Service.allCases) { service in
                    Divider()
                    HStack(spacing: 14) {
                        Mark(s: service)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(service.rawValue).font(.headline)
                            Text(note(service)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if service == .ag {
                            Button("只查额度") { Task { await model.inspectActiveAG() } }.disabled(model.busy)
                        }
                        Button(service == .claude ? "登录账号" : "收录账号") { model.add(service) }.glassControl()
                    }
                }
                Divider()
                Button("查看本机 Token 统计") { model.select("用量统计") }.buttonStyle(.link)
            }.padding(26).frost()
        }
    }
    func note(_ service: Service) -> String {
        switch service {
        case .codex: return "保存默认 Codex CLI 登录，支持切换和额度查询"
        case .claude: return "通过官方 Claude Code 登录，桌面配置可单独切换"
        case .ag: return "直接查看当前登录额度，收录后可切换"
        }
    }
}
