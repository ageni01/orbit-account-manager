import OrbitCore
import SwiftUI

extension View {
    func surface() -> some View {
        self.padding(20).frost()
    }
}

/// 主窗口、菜单栏和终端共用 Routing，不维护第二份界面选择。
struct Routes: View {
    @ObservedObject var model: Model
    @State private var showHelp = false
    private var configured: Bool {
        model.routing.routes.contains { $0 != Routing.defaultRoute }
            || model.routing.proxies.contains { $0 != Routing.direct }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 13) {
                    Image(systemName: "arrow.triangle.branch").font(.title2.weight(.medium)).foregroundStyle(.blue)
                        .frame(width: 36, height: 36).background(
                            .blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 5) {
                        Text("中转站决定请求发给谁，代理决定怎么连接").font(.headline)
                        Text("仅影响从 Orbit 新启动的终端。不会拦截流量，也不会更改系统代理或桌面应用。")
                            .foregroundStyle(.secondary).font(.callout).fixedSize(
                                horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button("接入说明", systemImage: "questionmark.circle") { showHelp.toggle() }
                        .glassControl()
                        .popover(isPresented: $showHelp) { RouteGuide() }
                }.padding(16).frost(18, tint: .blue)
                if let problem = model.routeError {
                    HStack {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        Spacer()
                        Button("重新载入") { model.reloadRoutes() }
                    }.surface()
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        ToolRouteCard(model: model, service: .codex)
                        ToolRouteCard(model: model, service: .claude)
                    }
                    HStack(spacing: 8) {
                        Label("Antigravity 暂不支持中转和启动代理。官方额度查询独立进行。", systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(
                                horizontal: false, vertical: true)
                        Spacer()
                        Button("重新载入", systemImage: "arrow.clockwise") { model.reloadRoutes() }
                            .labelStyle(.iconOnly).help("重新读取已保存的渠道与代理")
                        Button("全部恢复默认") { model.resetRoutes() }.disabled(!configured)
                    }.padding(.horizontal, 5)
                    HStack(alignment: .top, spacing: 16) {
                        EndpointLibrary(model: model, proxy: false)
                        EndpointLibrary(model: model, proxy: true)
                    }
                }
            }.padding(2)
        }
    }
}

extension Service {
    var cliName: String {
        switch self {
        case .codex: "Codex CLI"
        case .claude: "Claude Code"
        case .ag: "Antigravity"
        }
    }
}

struct RouteGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("从中转站接入工具").font(.title3.bold())
            Text("1. 选择中转站支持的协议，填入服务地址、模型 ID 和该站签发的密钥。")
            Text("2. 核对预览中的 POST 地址，保存并选用。若需要额外的网络代理，可为工具单独选择。")
            Text("3. 点“启动”，核对去向并选择项目目录。已打开的终端需重新从 Orbit 启动。")
            Divider()
            Label("仅选代理不会改用中转站的密钥。", systemImage: "network").fontWeight(.medium)
            Text("“工具默认”可能已有第三方配置。费用取决于实际提供服务的渠道和凭据。Orbit 不做协议转换，也不安装证书。")
                .foregroundStyle(.secondary)
        }.frame(width: 330, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(20)
    }
}

private struct ToolRouteCard: View {
    @ObservedObject var model: Model
    let service: Service
    var motion = Motion()
    private var usingDefault: Bool {
        model.routing.selection(for: service) == Routing.defaultRoute
            && model.routing.selection(for: service, proxy: true) == Routing.direct
    }

    var body: some View {
        let result = Result { try model.routing.resolve(service) }
        let route = try? result.get()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Mark(s: service)
                Text(service.cliName).font(.headline)
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(route == nil ? Color.orange : service.tint).frame(width: 7, height: 7)
                    Text(route?.title ?? "待修复").font(.callout.weight(.medium))
                }
                .padding(.vertical, 5).padding(.horizontal, 10)
                .background((route == nil ? Color.orange : service.tint).opacity(0.11), in: Capsule())
                .contentTransition(.opacity)
            }
            picker("请求渠道", options: model.routing.options(service), proxy: false)
            picker("网络代理", options: model.routing.nodes, proxy: true)
            Group {
                switch result {
                case .success(let current):
                    RouteSummary(route: current)
                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.primary.opacity(0.042), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button("恢复默认") { model.resetRoutes(for: service) }.disabled(usingDefault)
                Spacer()
                Button("启动", systemImage: "terminal") { model.sheet = .launch(service) }
                    .glassControl(primary: true).disabled(route == nil)
            }
        }.padding(17).frame(maxWidth: .infinity, alignment: .leading).frost(20, tint: service.tint)
            .animation(motion.quick, value: route)
    }

    private func picker(_ name: String, options: [String], proxy: Bool) -> some View {
        let binding = model.selection(for: service, proxy: proxy)
        return HStack(spacing: 12) {
            Text(name).foregroundStyle(.secondary).fixedSize()
            Picker(name, selection: binding) {
                if !options.contains(binding.wrappedValue) {
                    Text("配置已失效").tag(binding.wrappedValue)
                }
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }.labelsHidden().controlSize(.large)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(name).accessibilityValue(binding.wrappedValue).help(binding.wrappedValue)
        }
    }
}

/// 使用和启动时相同的目的地址，优先保留主机名。密钥不进入预览。
private struct RouteSummary: View {
    let route: SessionRoute
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "terminal").foregroundStyle(route.service.tint)
                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                if let proxy = route.proxy {
                    Text(proxy.name).lineLimit(1).truncationMode(.middle).help(proxy.address)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                }
                if let channel = route.channel, let location = try? channel.location() {
                    Text(verbatim: location.host).lineLimit(1).truncationMode(.middle).fontWeight(.semibold)
                        .help(location.request ?? location.base)
                } else {
                    Text("客户端配置").fixedSize()
                }
            }
            if let channel = route.channel {
                Text("\(channel.model) · \(channel.authentication) · 中转站密钥").lineLimit(1).truncationMode(.middle)
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(route.proxy == nil ? "沿用工具配置，可能包含已有的中转设置。" : "只更改网络路径，仍由工具决定认证方式。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct EndpointLibrary: View {
    @ObservedObject var model: Model
    let proxy: Bool
    private var items: [Endpoint] { model.routing.endpoints.filter { $0.kind.proxy == proxy } }
    private var title: String { proxy ? "网络代理" : "中转站" }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Text("\(items.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("添加" + title, systemImage: "plus") { model.sheet = proxy ? .proxy : .channel }
                    .labelStyle(.iconOnly).help("添加" + title)
            }
            if items.isEmpty {
                Button {
                    model.sheet = proxy ? .proxy : .channel
                } label: {
                    VStack(spacing: 7) {
                        Image(systemName: proxy ? "network" : "server.rack").font(.title2).foregroundStyle(
                            .secondary)
                        Text(proxy ? "添加网络代理" : "接入第一个中转站").fontWeight(.medium)
                        Text(proxy ? "HTTP 或 HTTPS，按工具选用" : "支持 Responses 和 Messages")
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 84)
                        .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12).strokeBorder(
                                .secondary.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            ForEach(items) { item in
                if item.id != items.first?.id { Divider() }
                let count = (proxy ? model.routing.proxies : model.routing.routes).filter { $0 == item.name }.count
                HStack(spacing: 10) {
                    Image(systemName: item.kind.tool?.icon ?? "network")
                        .foregroundStyle(item.kind.tool?.tint ?? .blue)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(item.name).lineLimit(1).fontWeight(.medium)
                            if count > 0 {
                                Text(proxy ? "\(count) 个工具" : "已选用").font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                        let detail = (try? item.location().host) ?? "请检查地址"
                        Text(item.kind.rawValue + " · " + detail).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(detail)
                    }
                    Spacer(minLength: 2)
                    Button("编辑" + item.name, systemImage: "pencil") { model.sheet = .edit(item) }.help("编辑配置")
                    Button("删除" + item.name, systemImage: "trash") { model.sheet = .remove(item) }.help("移除配置")
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
        }.padding(17).frame(maxWidth: .infinity, alignment: .leading).frost(18)
    }
}
