import AppKit
import OrbitAdapters
import OrbitCore

/// 桌面 Codex 可能显示为 ChatGPT。按 bundle ID 找到安装位置，并在确认框中使用系统实际名称。
/// 只请求主应用正常退出，不处理独立终端、帮助进程或同名应用。
@MainActor enum CodexDesktop {
    private static let identifier = "com.openai.codex"
    private static var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter { !$0.isTerminated }
    }
    // 直接从非标准目录启动的应用，退出后 Launch Services 可能临时无法按标识找到。
    private static var lastLocation: URL?
    private static var installation: URL? {
        let active = running.first?.bundleURL
        let registered = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
        lastLocation = [active, lastLocation, registered].compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.path) && Bundle(url: $0)?.bundleIdentifier == identifier
        }
        return lastLocation
    }
    static func detect() -> CodexDesktopState? {
        guard let url = installation, let bundle = Bundle(url: url), bundle.bundleIdentifier == identifier else {
            return nil
        }
        let app = running.first
        let displayName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let name = app?.localizedName ?? displayName ?? url.deletingPathExtension().lastPathComponent
        return CodexDesktopState(name: name, processID: app?.processIdentifier, launchedAt: app?.launchDate)
    }

    static func reopen(
        expected: CodexDesktopState, matchesLogin: @escaping () -> Bool,
        opening: () -> Void
    ) async throws {
        guard running.count <= 1, let url = installation else {
            throw HubError("无法唯一确定 Codex 桌面应用，请手动退出后打开")
        }
        let relaunch = CodexRelaunch(
            current: detect,
            requestQuit: { pid in
                guard running.count == 1, let app = running.first, app.processIdentifier == pid,
                    app.bundleURL == url
                else { return false }
                return app.terminate()
            },
            launch: {
                guard let liveBundle = Bundle(url: url), liveBundle.bundleIdentifier == identifier,
                    let executable = liveBundle.executableURL,
                    FileManager.default.isExecutableFile(atPath: executable.path)
                else {
                    throw HubError("桌面应用安装位置已变化，请手动打开")
                }
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.createsNewApplicationInstance = false
                configuration.activates = true
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                let limit = ContinuousClock.now.advanced(by: .seconds(20))
                while !app.isFinishedLaunching && !app.isTerminated && ContinuousClock.now < limit {
                    try await Task.sleep(for: .milliseconds(200))
                }
                guard app.isFinishedLaunching, !app.isTerminated else {
                    throw HubError("桌面应用尚未完成启动，请等它打开后核对邮箱")
                }
            }, matchesLogin: matchesLogin)
        try await relaunch.run(expected: expected, opening: opening)
    }
}
