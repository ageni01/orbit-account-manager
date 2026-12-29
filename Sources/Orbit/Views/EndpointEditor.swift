import OrbitCore
import SwiftUI

/// 编辑时只加载非敏感参数，钥匙串值不会反填到表单。
struct EndpointEditor: View {
    @ObservedObject var model: Model
    let original: Endpoint?
    @State private var draft: Endpoint
    @State private var secret = ""
    @State private var issue = ""

    init(model: Model, proxy: Bool, original: Endpoint? = nil) {
        self.model = model
        self.original = original
        _draft = State(
            initialValue: original
                ?? Endpoint(
                    name: "", kind: proxy ? .http : .responses, address: "", model: "",
                    timeout: 120, retries: 2, bearer: true, effort: "medium"))
    }

    private var proxy: Bool { draft.kind.proxy }
    private var isCodex: Bool { draft.kind == .responses }
    private var canKeep: Bool { original.map { draft.canReuseKey(from: $0) } ?? false }
    private var example: String {
        switch draft.kind {
        case .http: "http://127.0.0.1:7890"
        case .https: "https://proxy.example.com:443"
        case .responses: "https://relay.example.com/v1"
        case .messages: "https://relay.example.com"
        }
    }
    private var entry: Endpoint {
        var value = draft
        value.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        value.address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
        value.model = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text((original == nil ? "添加" : "编辑") + (proxy ? "网络代理" : "中转站")).font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 12) {
                GridRow {
                    Text("名称")
                    TextField(proxy ? "例如 本机代理" : "例如 工作中转", text: $draft.name)
                        .accessibilityLabel("名称")
                }
                GridRow {
                    Text(proxy ? "协议" : "工具与协议")
                    if original != nil, let service = draft.kind.tool {
                        Label(service.cliName + " · " + draft.kind.rawValue, systemImage: service.icon)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("协议", selection: $draft.kind) {
                            if proxy {
                                Text("HTTP").tag(Endpoint.Kind.http)
                                Text("HTTPS").tag(Endpoint.Kind.https)
                            } else {
                                Text("Codex · Responses").tag(Endpoint.Kind.responses)
                                Text("Claude · Messages").tag(Endpoint.Kind.messages)
                            }
                        }.labelsHidden().pickerStyle(.segmented)
                    }
                }
                GridRow {
                    Text(proxy ? "代理地址" : "服务地址")
                    TextField(example, text: $draft.address).accessibilityLabel(proxy ? "代理地址" : "服务地址")
                        .autocorrectionDisabled()
                }
            }
            addressPreview
            if proxy {
                Text("代理只负责连接。它不会替你选择中转站或更换计费密钥。").font(.callout).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 12) {
                    GridRow {
                        Text("模型 ID")
                        TextField("填写服务商提供的模型标识", text: $draft.model).accessibilityLabel("模型 ID")
                    }
                    GridRow {
                        Text("认证方式")
                        if isCodex {
                            Text("Bearer").foregroundStyle(.secondary)
                        } else {
                            Picker("认证方式", selection: $draft.bearer) {
                                Text("Bearer").tag(true)
                                Text("x-api-key").tag(false)
                            }.labelsHidden().pickerStyle(.segmented)
                        }
                    }
                    GridRow {
                        Text("渠道密钥")
                        SecureField(canKeep ? "留空保留原密钥" : "仅填密钥，不含认证前缀", text: $secret)
                            .accessibilityLabel("渠道密钥")
                    }
                }
                if original != nil && !canKeep {
                    Label("地址或认证方式已变更，请重新输入密钥。", systemImage: "key.fill")
                        .font(.callout).foregroundStyle(.orange)
                }
                HStack {
                    Stepper(
                        (isCodex ? "流空闲超时" : "请求超时") + " \(draft.timeout) 秒", value: $draft.timeout, in: 5...600,
                        step: 5)
                    if isCodex {
                        Divider().frame(height: 20)
                        Stepper("请求重试 \(draft.retries) 次", value: $draft.retries, in: 0...5)
                    }
                }
                if isCodex {
                    Picker("推理强度", selection: $draft.effort) {
                        ForEach(["low", "medium", "high", "xhigh"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented)
                }
                Label("密钥存入 macOS 钥匙串。保存和预览不会向中转站发送请求。", systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !issue.isEmpty {
                Text(issue).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if let service = draft.kind.tool, model.routing.selection(for: service) != original?.name {
                    Button("仅保存") { save(select: false) }
                    Button("保存并用于 \(service.rawValue)") { save(select: true) }
                        .glassControl(primary: true).keyboardShortcut(.defaultAction)
                } else {
                    Button("保存") { save(select: false) }.glassControl(primary: true).keyboardShortcut(
                        .defaultAction)
                }
            }
        }.onChange(of: draft.kind) { _, _ in
            // 切换协议时，要求再次明确本次要交给哪家工具的密钥。
            secret = ""
            issue = ""
        }
        .onChange(of: draft.address) { before, after in
            issue = ""
            guard !secret.isEmpty, !before.isEmpty else { return }
            let old = try? EndpointAddress(before, kind: draft.kind)
            let new = try? EndpointAddress(after, kind: draft.kind)
            if old != new {
                secret = ""
                issue = "地址已更改，请核对后再次填写密钥。"
            }
        }
        .onChange(of: secret) { _, value in if !value.isEmpty { issue = "" } }
    }

    @ViewBuilder private var addressPreview: some View {
        if entry.address.isEmpty {
            Text(
                proxy
                    ? "填写含端口的地址，不含账号或密码。"
                    : (isCodex ? "可粘贴 /v1 或 /v1/responses 地址，需要服务商支持 Responses。" : "可粘贴根地址或完整的 /v1/messages 地址。")
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            switch Result(catching: { try entry.location() }) {
            case .success(let location):
                VStack(alignment: .leading, spacing: 5) {
                    Label(proxy ? "代理地址预览" : "预计请求地址", systemImage: "arrow.up.right.circle")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    RequestAddress(location: location)
                    if isCodex, let url = URL(string: location.base), url.path.isEmpty {
                        Button("如果服务商要求 /v1，点此补上") { draft.address = location.base + "/v1" }
                            .buttonStyle(.link).font(.caption)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(11).frost(12, tint: .teal)
            case .failure(let error):
                Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func save(select: Bool) {
        do {
            let key = proxy || secret.isEmpty ? nil : secret
            let next = try model.routing.saving(
                entry, replacing: original, replaceKey: key != nil, selectNow: select)
            try model.saveRoutes(next, key: key)
            secret = ""
            model.sheet = nil
        } catch { issue = error.localizedDescription }
    }
}
