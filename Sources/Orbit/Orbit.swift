import AppKit
import OrbitCore
import SwiftUI

@main struct EntryPoint {
    static func main() {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--orbit-launch", let id = UUID(uuidString: args[2]) {
            do { try LaunchTicket.run(id) } catch {
                print(error.localizedDescription)
                exit(1)
            }
        } else {
            OrbitNative.main()
        }
    }
}
struct OrbitNative: App {
    @StateObject var model = Model()
    var body: some Scene {
        Window("账号工作台 · 独立版", id: "main") {
            Dashboard(model: model)
                .environment(\.look, model.look)
                .preferredColorScheme(model.look.scheme)
                .tint(model.look.hues[0])
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
                .task {
                    while !Task.isCancelled {
                        await model.refresh()
                        do { try await Task.sleep(for: .seconds(300)) } catch { break }
                    }
                }
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 1160, height: 845).windowResizability(.contentMinSize)
        MenuBarExtra("账号工作台", systemImage: "circle.hexagongrid.fill") {
            QuickMenu(model: model)
        }
    }
}
/// 菜单栏与主窗口共享同一个 Model，避免两处展示不同的账号状态。
struct QuickMenu: View {
    @Environment(\.openWindow) var open
    @ObservedObject var model: Model
    var body: some View {
        Text("账号工作台 · 独立版")
        ForEach(Service.allCases) { s in
            Menu(s.rawValue) {
                if s != .ag {
                    Picker("渠道", selection: model.selection(for: s)) {
                        ForEach(model.routing.options(s), id: \.self) { Text($0) }
                    }.disabled(model.routeError != nil)
                    Picker("代理", selection: model.selection(for: s, proxy: true)) {
                        ForEach(model.routing.nodes, id: \.self) { Text($0) }
                    }.disabled(model.routeError != nil)
                    Button("启动工具") {
                        open(id: "main")
                        model.sheet = .launch(s)
                    }.disabled(model.routeError != nil)
                }
                Divider()
                ForEach(model.accounts.filter { $0.service == s }) { a in
                    Button(
                        (a.current ? (s == .codex ? "默认 · " : "✓ ") : "") + a.identity + "   "
                            + (a.quota.map { "\($0)%" } ?? "暂无额度")
                    ) {
                        open(id: "main")
                        NSApp.activate(ignoringOtherApps: true)
                        if model.pendingCodex?.accountID == a.id {
                            model.sheet = .change(a)
                        } else {
                            model.sheet = a.current || !a.canSwitch ? .detail(a) : .change(a)
                        }
                    }.disabled(model.busy)
                }
            }
        }
        Divider()
        Button("显示主窗口") {
            open(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("退出工作台") { NSApp.terminate(nil) }
    }
}
