import AppKit
import Foundation
import OrbitAdapters
import OrbitCore

/// Terminal 只收到一次性启动标识。密钥在同签名 helper 内读取，不写入脚本、日志或参数。
struct LaunchTicket: Codable {
    let route: SessionRoute
    let claudeProfile: UUID?
    let expires: Date
    let workingDirectory: URL

    private static var store: RouteStore {
        RouteStore(file: LocalStore.dir.appendingPathComponent("routes.json"))
    }

    @MainActor static func open(_ route: SessionRoute, profile: Account?) throws -> Bool {
        try route.verify(against: store.load())
        if route.service == .claude { _ = try OfficialTools.binary(.claude) }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.prompt = "在此启动"
        picker.message = "选择本次会话的工作目录"
        guard picker.runModal() == .OK, let folder = picker.url, let exe = Bundle.main.executableURL else {
            return false
        }
        try route.verify(against: store.load())
        let selected = route.service == .claude && route.channel == nil ? profile : nil
        if let selected { _ = try OfficialTools.claudeUser(selected) }
        let ticket = LaunchTicket(
            route: route, claudeProfile: selected?.id,
            expires: Date().addingTimeInterval(120), workingDirectory: folder)
        let name = UUID().uuidString
        let script = LocalStore.dir.appendingPathComponent(name + ".command")
        let quoted = exe.path.replacingOccurrences(of: "'", with: "'\\''")
        let contents = "#!/bin/zsh -f\nexec '" + quoted + "' --orbit-launch " + name + "\n"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Terminal", script.path]
        do {
            try LocalStore.save(ticket, name + ".json")
            try PrivateFile.write(Data(contents.utf8), to: script)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw HubError("无法打开终端，请检查 Terminal 应用。") }
        } catch {
            try? FileManager.default.removeItem(at: script)
            try? FileManager.default.removeItem(at: LocalStore.dir.appendingPathComponent(name + ".json"))
            throw error
        }
        return true
    }
    static func run(_ id: UUID) throws {
        let fm = FileManager.default
        let file = LocalStore.dir.appendingPathComponent(id.uuidString + ".json")
        let ticket = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        try fm.removeItem(at: file)
        try? fm.removeItem(at: LocalStore.dir.appendingPathComponent(id.uuidString + ".command"))
        guard ticket.expires > Date() else { throw HubError("启动请求已过期") }
        let route = ticket.route
        try route.verify(against: store.load())
        let name = route.service == .codex ? "codex" : "claude"
        var env = ProcessInfo.processInfo.environment
        var paths =
            (env["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") } + [
                "/opt/homebrew/bin", "/usr/local/bin", LocalStore.home.appendingPathComponent(".local/bin").path,
            ]
        let nvm = LocalStore.home.appendingPathComponent(".nvm/versions/node")
        let installed = (try? fm.contentsOfDirectory(atPath: nvm.path)) ?? []
        paths += installed.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map {
            nvm.appendingPathComponent($0 + "/bin").path
        }
        if route.service == .claude {
            let cli = try OfficialTools.binary(.claude)
            paths.insert(cli.deletingLastPathComponent().path, at: 0)
            env["CLAUDE_CONFIG_DIR"] = nil
            if let relay = route.channel {
                // 中转会话不接入官方账号的独立目录，日志也能按本次渠道归类。
                let folder = SessionRoute.claudeRelayFolder(OfficialTools.profiles, id: relay.id)
                try fm.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                env["CLAUDE_CONFIG_DIR"] = folder.path
            } else if let id = ticket.claudeProfile {
                let accounts = LocalStore.load("local.json", fallback: [Account]())
                guard let a = accounts.first(where: { $0.service == .claude && $0.id == id && $0.current }) else {
                    throw HubError("Claude 账号已变更")
                }
                _ = try OfficialTools.claudeUser(a)
                env["CLAUDE_CONFIG_DIR"] = OfficialTools.folder(id).path
            }
        }
        guard let executable = paths.map({ $0 + "/" + name }).first(where: { fm.isExecutableFile(atPath: $0) })
        else { throw HubError("未找到 " + name + " 命令，请先安装客户端") }
        env["PATH"] =
            URL(fileURLWithPath: executable).deletingLastPathComponent().path + ":" + paths.joined(separator: ":")
        let plan = try LaunchPlan(route: route, key: try route.channel.map(ChannelVault.read))
        // 钥匙串授权可能耗时，再次比对配置，避免在等待期间误用已被替换的地址。
        try route.verify(against: store.load())
        env = plan.merging(env)
        // 直接替换终端 helper，保留前台进程组和 TTY；Swift Process 会另建进程组。
        guard fm.changeCurrentDirectoryPath(ticket.workingDirectory.path) else { throw HubError("项目目录不可用") }
        let argv = ([executable] + plan.arguments).map { strdup($0) } + [nil]
        let envp = env.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer { for pointer in argv + envp { free(pointer) } }
        execve(executable, argv, envp)
        throw HubError("无法启动工具")
    }
}
