import AppKit
import Foundation
import OrbitAdapters
import OrbitCore

/// 限定可执行文件与参数。授权由官方客户端完成，不代收验证码，不发送模型提示词。
enum OfficialTools {
    static var profiles: URL { LocalStore.dir.appendingPathComponent("ClaudeProfiles") }
    static func folder(_ id: UUID) -> URL { profiles.appendingPathComponent(id.uuidString) }
    static func binary(_ service: Service) throws -> URL {
        // 只查找签名包内或固定安装目录中的工具，避免从下载目录或当前工程隐式加载同名脚本。
        guard service == .ag || service == .claude else { throw HubError("当前工具不支持此登录方式") }
        let name = service == .ag ? "agy" : "claude"
        let choices = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/" + name),
            LocalStore.home.appendingPathComponent(".local/bin/" + name),
            URL(fileURLWithPath: "/opt/homebrew/bin/" + name), URL(fileURLWithPath: "/usr/local/bin/" + name),
        ]
        guard let url = choices.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw HubError("未找到官方 \(name) CLI。请安装到 ~/.local/bin、/opt/homebrew/bin 或 /usr/local/bin 后重试。")
        }
        return url
    }
    static func login(_ account: Account) throws {
        let isClaude = account.service == .claude
        let path = folder(account.id)
        if isClaude {
            try FileManager.default.createDirectory(
                at: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let file = LocalStore.dir.appendingPathComponent("login-" + account.id.uuidString + ".command")
        func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let executable = try binary(account.service)
        let config = isClaude ? "export CLAUDE_CONFIG_DIR=" + quote(path.path) : ""
        let action = isClaude ? "auth login --email " + quote(account.email) : "login"
        let script = """
            #!/bin/zsh -f
            cd "$HOME" || exit 1
            unset ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_API_KEY CLAUDE_CODE_OAUTH_TOKEN GOOGLE_API_KEY GEMINI_API_KEY
            \(config)
            exec \(quote(executable.path)) \(action)
            """
        try PrivateFile.write(Data(script.utf8), to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-a", "Terminal", file.path]
        try task.run()
    }

    struct ClaudeUser: Decodable {
        let accountUuid: String
        let emailAddress: String
        let organizationUuid: String?
        let planDisplayName: String?
    }
    struct ClaudeConfig: Decodable { let oauthAccount: ClaudeUser }
    static func config(_ id: UUID) -> URL { folder(id).appendingPathComponent(".claude.json") }
    static func claudeUser(_ a: Account) throws -> ClaudeUser {
        guard let bytes = try? Data(contentsOf: config(a.id)),
            let user = try? JSONDecoder().decode(ClaudeConfig.self, from: bytes).oauthAccount,
            user.emailAddress.caseInsensitiveCompare(a.email) == .orderedSame,
            a.externalID == nil || a.externalID == user.accountUuid
        else {
            throw HubError("Claude 登录尚未完成或身份不符。请在账号详情重新登录对应邮箱。")
        }
        return user
    }
    /// 每次登录检查和额度查询都使用同一个可执行文件、工作目录及环境。
    /// 不依赖 shell 的 PATH，避免同名的编辑器启动脚本遮蔽 agy CLI。
    static func antigravity() throws -> AntigravityQuota {
        let url = try binary(.ag)
        return AntigravityQuota(
            execute: { command in
                let result = try await run(url, arguments: command.arguments)
                if result.timedOut { throw AntigravityQuota.Failure.timeout }
                guard result.status == 0 else {
                    throw AntigravityQuota.Failure.classify(result.output + result.diagnostic, command: command)
                }
                return result.output
            }, slot: { KeySlot.agy.account })
    }

    static func claudeUsage(_ a: Account) async throws -> LimitSample {
        let user = try claudeUser(a)
        let result = try await run(
            binary(.claude),
            arguments: [
                "-p", "/usage", "--output-format", "json", "--tools", "", "--strict-mcp-config",
                "--setting-sources", "", "--no-session-persistence",
            ],
            environment: ["CLAUDE_CONFIG_DIR": folder(a.id).path, "DISABLE_AUTOUPDATER": "1"])
        guard !result.timedOut, result.status == 0 else { throw HubError("官方 CLI 查询失败，检查登录、网络或限流状态") }
        guard try claudeUser(a).accountUuid == user.accountUuid else { throw HubError("查询时 Claude 账号已变化") }
        return try LimitSample.claude(Data(contentsOf: config(a.id)), uuid: user.accountUuid)
    }

    private struct Output {
        let status: Int32
        let output, diagnostic: Data
        let timedOut: Bool
    }
    private static func run(_ executable: URL, arguments: [String], environment: [String: String] = [:])
        async throws -> Output
    {
        try Task.checkCancellation()
        return try await Task.detached(priority: .utility) {
            let p = Process()
            p.executableURL = executable
            let dir = LocalStore.dir.appendingPathComponent("UsageWork")
            try FileManager.default.createDirectory(
                at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            p.currentDirectoryURL = dir
            let env = ProcessInfo.processInfo.environment.filter {
                ["HOME", "USER", "LANG", "TMPDIR", "PATH", "LOGNAME", "SHELL"].contains($0.key)
            }
            p.arguments = arguments
            p.environment = env.merging(environment) { _, new in new }
            p.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            let errors = Pipe()
            p.standardOutput = pipe
            p.standardError = errors
            try p.run()
            // 分开并发读取，避免普通诊断污染 JSON 或写满管道导致 CLI 挂起。
            let diagnostic = Task.detached(priority: .utility) {
                errors.fileHandleForReading.readDataToEndOfFile()
            }
            let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
            let start = ContinuousClock.now
            DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
            defer { timeout.cancel() }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let timedOut = p.terminationStatus != 0 && start.duration(to: .now) >= .seconds(45)
            return Output(
                status: p.terminationStatus, output: data, diagnostic: await diagnostic.value, timedOut: timedOut)
        }.value
    }
}
