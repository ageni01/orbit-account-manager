import AppKit
import OrbitCore
import SwiftUI

extension View {
    func surface() -> some View {
        self.padding(20).frost()
    }
}
/// 渠道和网络代理分开绑定，切换单个工具不会修改全局网络设置。
struct Routes: View {
    @ObservedObject var model: Model
    let names = ["Codex CLI", "Claude Code", "Antigravity"]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: "point.3.connected.trianglepath.dotted").font(.title).foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("为每个工具独立选择渠道和代理").font(.headline)
                        Text("渠道决定请求发给谁，网络代理决定如何连接。仅切换网络代理不会转移用量。").foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(18).frost(18, tint: .blue)
                HStack {
                    Text("工具配置").font(.title3.bold())
                    Spacer()
                    Button("全部恢复默认") {
                        model.routing.reset()
                        model.history.insert("全部恢复默认", at: 0)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { i in
                        HStack(spacing: 18) {
                            Mark(s: Service.allCases[i])
                            VStack(alignment: .leading, spacing: 5) {
                                Text(names[i]).font(.headline)
                                Text(i == 2 ? "暂不支持" : "仅新启动会话").font(.caption).foregroundStyle(.secondary)
                            }.frame(width: 125, alignment: .leading)
                            VStack(alignment: .leading) {
                                Text("请求渠道").font(.caption).foregroundStyle(.secondary)
                                Picker("请求渠道", selection: $model.routing.routes[i]) {
                                    ForEach(model.routing.options(Service.allCases[i]), id: \.self) { Text($0) }
                                }.labelsHidden()
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading) {
                                Text("网络代理").font(.caption).foregroundStyle(.secondary)
                                Picker("网络代理", selection: $model.routing.proxies[i]) {
                                    ForEach(model.routing.nodes, id: \.self) { Text($0) }
                                }.labelsHidden()
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Button("恢复默认") { model.routing.reset(Service.allCases[i]) }.disabled(
                                model.routing.routes[i] == "工具默认" && model.routing.proxies[i] == "直连")
                            Button("启动") { model.sheet = .launch(Service.allCases[i]) }
                        }.disabled(i == 2).frame(height: 86).controlSize(.large)
                        if i != 2 { Divider() }
                    }
                }.surface()
                HStack(alignment: .top, spacing: 16) {
                    pool("中转渠道", Array(model.routing.channels.dropFirst()), "server.rack", .channel)
                    pool("网络代理", Array(model.routing.nodes.dropFirst()), "network", .proxy)
                }
                Label("选择只对本应用启动的新终端生效。“工具默认”沿用工具配置，不会覆盖其他管理器设置。", systemImage: "lock.shield").foregroundStyle(
                    .secondary
                ).font(.callout)
            }.padding(1)
        }
    }
    func pool(_ title: String, _ values: [String], _ icon: String, _ panel: Panel) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button {
                    model.sheet = panel
                } label: {
                    Image(systemName: "plus")
                }
            }
            ForEach(values, id: \.self) { value in
                HStack {
                    Image(systemName: icon).foregroundStyle(.blue)
                    Text(value)
                    if let item = model.routing.endpoints.first(where: { $0.name == value }) {
                        Button {
                            model.sheet = .remove(item)
                        } label: {
                            Image(systemName: "trash")
                        }.help("查看与删除配置")
                    }
                    Spacer()
                    let count = (title == "中转渠道" ? model.routing.routes : model.routing.proxies).filter {
                        $0 == value
                    }.count
                    Text(count == 0 ? "未使用" : "\(count) 个工具").foregroundStyle(.secondary).font(.callout)
                }
            }
        }.surface()
    }
}
