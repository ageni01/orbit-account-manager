import OrbitCore
import SwiftUI

/// 登录、进程和桌面身份是三个独立结果。切换期间保持同一张表单，错误也留在原处。
struct CodexSwitchPanel: View {
    @ObservedObject var model: Model
    let account: Account
    @State private var progress: String?
    @State private var issue: String?
    @State private var confirmed = false
    @State private var changed = false
    @State private var showHelp = false
    var motion = Motion()

    private var target: Account { model.accounts.first { $0.id == account.id } ?? account }
    private var current: Account? { model.accounts.first { $0.service == .codex && $0.current } }
    private var selected: Bool { current?.id == account.id }
    private var outdated: Bool { !selected && (account.current || changed) }
    private var app: CodexDesktopState? { model.codexDesktop }
    private var step: PendingCodex.Step? {
        guard selected, let pending = model.pendingCodex, pending.accountID == account.id else { return nil }
        return pending.step(app)
    }
    private var title: String {
        if progress != nil { return "正在处理 Codex 登录" }
        if outdated { return "默认登录已变化" }
        if confirmed { return "Codex 切换成功" }
        if !selected { return "切换 Codex 账号" }
        if step == .verify { return "桌面已重新打开，请核对邮箱" }
        if step == .restart { return "默认登录已切换，桌面待重启" }
        if step == .open { return "默认登录已切换，桌面待打开" }
        return changed ? "Codex 默认登录已切换" : "Codex 默认登录"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                Mark(s: .codex)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title2.bold())
                    if !selected && !outdated {
                        Text("当前默认登录 · " + (current?.email ?? "尚未收录")).font(.callout)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(selected ? "默认账号" : "目标账号").foregroundStyle(.secondary)
                    if !target.alias.isEmpty { Text(target.alias).lineLimit(1) }
                    Spacer()
                    Text(target.displayPlan).fontWeight(.medium).foregroundStyle(Service.codex.tint)
                }
                Text(verbatim: target.email).textSelection(.enabled).font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let workspace = target.workspaceSuffix { Text(workspace).help(target.externalID ?? "") }
                    Spacer()
                    if let last = target.synced {
                        Text("额度更新 · " + last.formatted(date: .omitted, time: .standard))
                    }
                }.font(.caption).foregroundStyle(.secondary)
                if let amount = target.quota {
                    HStack(spacing: 20) {
                        Meter(label: (target.quotaLabel ?? "额度") + "剩余", amount: amount)
                        if let other = target.weekly {
                            Meter(label: (target.otherLabel ?? "其他") + "剩余", amount: other)
                        }
                    }
                }
            }.padding(16).frost(16, tint: Service.codex.tint)

            if let progress {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(progress)
                }
            } else if outdated {
                Label("已停止操作。请关闭此窗口，刷新后重新选择账号。", systemImage: "exclamationmark.triangle")
            } else if confirmed {
                Label("默认登录已核验，你已确认桌面账号一致。", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if step == .verify {
                Text("请在 \(app?.name ?? "桌面应用") 的头像菜单核对上方邮箱和工作区。桌面端可能保留独立登录。")
                if showHelp {
                    Text("请在桌面应用的账号菜单切换或重新登录目标账号。完成后再回到这里确认。").foregroundStyle(.orange)
                }
            } else {
                if !selected {
                    Text("先核对官方额度并备份当前登录，再更新默认登录。新开的 Codex CLI 会使用目标账号。")
                } else {
                    Label("新开的默认 Codex CLI 使用此账号。", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
                if let app {
                    if app.running {
                        Label {
                            Text("重启 \(app.name) 会关闭该应用的所有窗口，可能中断任务。请先保存工作。")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    } else {
                        Text("打开 \(app.name) 后，请在头像菜单核对账号。").foregroundStyle(.secondary)
                    }
                } else {
                    Text("未检测到 Codex 桌面应用。已打开的终端需重新启动 Codex。").foregroundStyle(.secondary)
                }
            }
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Divider()
            HStack {
                Button(confirmed || outdated || (selected && app == nil) ? "完成" : selected ? "稍后再说" : "取消") {
                    model.sheet = nil
                }.keyboardShortcut(.cancelAction).disabled(progress != nil)
                Spacer()
                if progress == nil && !confirmed && !outdated {
                    if model.busy {
                        ProgressView().controlSize(.small)
                        Text("正在同步账号，请稍候…").foregroundStyle(.secondary)
                    } else if step == .verify {
                        Button("仍是旧账号") { showHelp = true }
                        Button("邮箱和工作区一致") {
                            do {
                                try model.confirmCodex(target)
                                issue = nil
                                confirmed = true
                            } catch {
                                issue = error.localizedDescription
                            }
                        }.glassControl(primary: true)
                    } else if let app {
                        if !selected { Button("仅切换默认登录") { perform(reopen: nil) }.buttonStyle(.bordered) }
                        Button((selected ? "" : "切换并") + app.action) { perform(reopen: app) }.glassControl(
                            primary: true)
                    } else if !selected {
                        Button("确认切换") { perform(reopen: nil) }.glassControl(primary: true)
                    }
                }
            }.controlSize(.large)
        }
        .padding(24).frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled(progress != nil)
        .animation(motion.quick, value: title)
        .onAppear { model.observeCodex() }
    }

    private func perform(reopen: CodexDesktopState?) {
        guard progress == nil, !model.busy else { return }
        let write = !selected
        issue = nil
        progress = "正在准备…"
        Task { @MainActor in
            do {
                try await model.changeCodex(account, changeLogin: write, reopen: reopen) { progress = $0 }
            } catch {
                issue = error.localizedDescription
                model.history.insert("Codex · " + error.localizedDescription, at: 0)
            }
            if write && selected { changed = true }
            progress = nil
        }
    }
}

/// 跨窗口共享同一条待处理状态。重启后仍需核对，不能把进程已打开当作身份验证。
struct CodexReminder: View {
    @ObservedObject var model: Model
    let pending: PendingCodex
    let account: Account
    var body: some View {
        let step = pending.step(model.codexDesktop)
        HStack(spacing: 12) {
            Image(systemName: step == .verify ? "person.crop.circle.badge.questionmark" : "arrow.clockwise.circle")
                .font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(step == .verify ? "请核对 Codex 桌面账号" : step == .restart ? "Codex 桌面待重启" : "请打开 Codex 桌面端核对账号")
                    .fontWeight(.semibold)
                Text("默认登录 · " + account.email).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(step == .verify ? "核对账号" : "查看并继续") { model.sheet = .change(account) }.glassControl()
        }.padding(12).frost(16, tint: .orange)
    }
}
