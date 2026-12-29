import OrbitCore
import SwiftUI

/// 确认面板只使用路由元数据。选好项目并交给终端后，启动助手才从钥匙串取密钥。
struct LaunchReview: View {
    @ObservedObject var model: Model
    let service: Service
    @State private var issue = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Mark(s: service)
                Text("启动 " + service.cliName).font(.title2.bold())
            }
            if let problem = model.routeError {
                Text(problem).foregroundStyle(.orange)
            } else {
                switch Result(catching: { try model.routing.resolve(service) }) {
                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle").foregroundStyle(
                        .orange)
                case .success(let route):
                    details(route)
                }
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func details(_ route: SessionRoute) -> some View {
        let active = model.accounts.first { $0.service == service && $0.current }
        return VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("请求渠道", value: route.channel?.name ?? Routing.defaultRoute)
                LabeledContent("网络代理", value: route.proxy.map { $0.name + " · " + $0.address } ?? "直连（不指定代理）")
                Divider()
                if let channel = route.channel, let address = try? channel.location() {
                    LabeledContent("模型", value: channel.model)
                    LabeledContent("认证", value: "中转站密钥 · " + channel.authentication)
                    Text("预计请求地址").foregroundStyle(.secondary).font(.caption)
                    RequestAddress(location: address)
                } else {
                    LabeledContent("当前记录", value: active?.email ?? "由客户端确认")
                    Text("没有指定中转站密钥。工具已有的登录和渠道配置仍可能生效。")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(15).frost(15, tint: service.tint)
            if let channel = route.channel {
                Label("中转站可能收到提示词、代码和上下文。请确认地址可信，费用以服务商账单为准。", systemImage: "exclamationmark.shield")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                if service == .claude {
                    Text(
                        "本次使用独立的 Claude 配置，不加载用户和项目设置。受管策略仍然生效。"
                            + (channel.bearer ? "" : "如客户端提示，请确认使用中转站 API 密钥。")
                    )
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else if route.proxy != nil {
                Label("代理只改变连接路径，不更换计费凭据。", systemImage: "network").font(.callout)
            }
            HStack {
                Spacer()
                Button("选择项目并打开终端", systemImage: "terminal") {
                    do {
                        if try LaunchTicket.open(route, profile: active) {
                            model.history.insert("已请求启动 \(service.cliName) · \(route.title)", at: 0)
                            model.sheet = nil
                        }
                    } catch { issue = error.localizedDescription }
                }.glassControl(primary: true)
            }
        }
    }
}

/// 长地址保留完整路径供复制核对，不让地址把确认按钮挤到窗口外。
struct RequestAddress: View {
    let location: EndpointAddress
    var body: some View {
        let line = Text(verbatim: location.request.map { "POST " + $0 } ?? location.base)
            .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        ViewThatFits(in: .vertical) {
            line
            ScrollView { line }.frame(height: 60)
        }.frame(maxHeight: 60, alignment: .topLeading)
    }
}
