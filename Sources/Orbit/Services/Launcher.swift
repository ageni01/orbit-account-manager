import AppKit
import Foundation
import OrbitAdapters
import OrbitCore

/// Terminal 只收到一次性启动标识。密钥在同签名 helper 内读取，不写入脚本、日志或参数。
struct LaunchTicket: Codable {
    let service: Service
    let channel: UUID?
    let proxy: UUID?
    let claudeProfile: UUID?
    let expires: Date
    let workingDirectory: URL
    static func resolve(_ routing: Routing, service: Service) throws -> (Endpoint?, Endpoint?) {
        guard let i = Service.allCases.firstIndex(of: service), service != .ag else { throw HubError("不支持该工具") }
        let route = routing.routes[i]
        let node = routing.proxies[i]
        let channel = routing.endpoints.first { $0.name == route && $0.kind.tool == service }
        let proxy = routing.endpoints.first { $0.name == node && $0.kind.proxy }
        guard (channel != nil || route == "工具默认"), (proxy != nil || node == "直连") else {
            throw HubError("配置失效，已阻止启动")
        }
        return (channel, proxy)
    }
    @MainActor static func open(_ service: Service, routing: Routing, profile: Account?) throws {
        let (channel, proxy) = try resolve(routing, service: service)
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.prompt = "在此启动"
        picker.message = "选择本次会话的工作目录"
        guard picker.runModal() == .OK, let folder = picker.url, let exe = Bundle.main.executableURL else {
            return
        }
        let selected = service == .claude && channel == nil ? profile : nil
        if let selected { _ = try OfficialTools.claudeUser(selected) }
        let ticket = LaunchTicket(
            service: service, channel: channel?.id, proxy: proxy?.id, claudeProfile: selected?.id,
            expires: Date().addingTimeInterval(120), workingDirectory: folder)
        let name = UUID().uuidString
        try LocalStore.save(ticket, name + ".json")
        let script = LocalStore.dir.appendingPathComponent(name + ".command")
        let quoted = exe.path.replacingOccurrences(of: "'", with: "'\\''")
        let contents = "#!/bin/zsh -f\nexec '" + quoted + "' --orbit-launch " + name + "\n"
        try PrivateFile.write(Data(contents.utf8), to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Terminal", script.path]
        try p.run()
    }
    static func run(_ id: UUID) throws {
        let fm = FileManager.default
        let file = LocalStore.dir.appendingPathComponent(id.uuidString + ".json")
        let ticket = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        try fm.removeItem(at: file)
        try? fm.removeItem(at: LocalStore.dir.appendingPathComponent(id.uuidString + ".command"))
        guard ticket.expires > Date() else { throw HubError("启动请求已过期") }
        let routing = LocalStore.load("routes.json", fallback: Routing())
        let (channel, proxy) = try resolve(routing, service: ticket.service)
        guard channel?.id == ticket.channel, proxy?.id == ticket.proxy else { throw HubError("配置已发生变化，请重新确认") }
        let name = ticket.service == .codex ? "codex" : "claude"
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
        if ticket.service == .claude {
            let cli = try OfficialTools.binary(.claude)
            paths.insert(cli.deletingLastPathComponent().path, at: 0)
            env["CLAUDE_CONFIG_DIR"] = nil
            if let id = ticket.claudeProfile {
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
        let plan = try LaunchPlan(
            service: ticket.service, channel: channel, proxy: proxy,
            key: try channel.map { try ChannelVault.read($0.id) }
        )
        for k in [
            "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "all_proxy",
            "no_proxy", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL",
            "CLAUDE_CODE_OAUTH_TOKEN", "OPENAI_API_KEY", "OPENAI_BASE_URL", "CODEX_API_KEY", "ORBIT_PROVIDER_KEY",
        ] { env[k] = nil }
        env.merge(plan.environment) { _, new in new }
        // 直接替换终端 helper，保留前台进程组和 TTY；Swift Process 会另建进程组。
        guard fm.changeCurrentDirectoryPath(ticket.workingDirectory.path) else { throw HubError("项目目录不可用") }
        let argv = ([executable] + plan.arguments).map { strdup($0) } + [nil]
        let envp = env.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer { for pointer in argv + envp { free(pointer) } }
        execve(executable, argv, envp)
        throw HubError("无法启动工具")
    }
}
