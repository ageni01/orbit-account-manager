import Foundation

/// 系统进程只能证明桌面应用已重新打开。独立桌面会话的登录仍需在客户端里确认。
package struct CodexDesktopState: Equatable {
    package init(name: String, processID: Int32?, launchedAt: Date?) {
        self.name = name
        self.processID = processID
        self.launchedAt = launchedAt
    }

    package let name: String
    package let processID: Int32?
    package let launchedAt: Date?
    package var running: Bool { processID != nil }
    package var action: String { (running ? "重启 " : "打开 ") + name }
}

/// 用户选择稍后重启时仅保留账号库 ID 和切换时间，不在偏好设置里复制邮箱或令牌。
package struct PendingCodex: Codable, Equatable {
    package init(accountID: UUID, changedAt: Date) {
        self.accountID = accountID
        self.changedAt = changedAt
    }

    package let accountID: UUID
    package let changedAt: Date

    package enum Step { case unavailable, open, restart, verify }

    package func step(_ app: CodexDesktopState?) -> Step {
        guard let app else { return .unavailable }
        guard app.running else { return .open }
        guard let launched = app.launchedAt, launched >= changedAt else { return .restart }
        return .verify
    }
}

/// 只退出用户在确认框里看到的那个进程。退出被拒绝、超时或登录变动时停止，不强杀应用。
@MainActor
package struct CodexRelaunch {
    package init(
        current: @escaping () -> CodexDesktopState?, requestQuit: @escaping (Int32) -> Bool,
        launch: @escaping () async throws -> Void, matchesLogin: @escaping () -> Bool
    ) {
        self.current = current
        self.requestQuit = requestQuit
        self.launch = launch
        self.matchesLogin = matchesLogin
    }

    private let current: () -> CodexDesktopState?
    private let requestQuit: (Int32) -> Bool
    private let launch: () async throws -> Void
    private let matchesLogin: () -> Bool

    package func run(
        expected: CodexDesktopState, timeout: Duration = .seconds(20),
        opening: () -> Void = {}
    ) async throws {
        let clock = ContinuousClock()
        let limit = clock.now.advanced(by: timeout)
        func validate() throws {
            try Task.checkCancellation()
            guard matchesLogin() else { throw HubError("默认登录已变化，请刷新工作台并核对邮箱") }
        }
        try validate()
        guard current() == expected else { throw HubError("桌面应用状态已变化，请核对后重试") }
        if let pid = expected.processID {
            guard requestQuit(pid) else { throw HubError("桌面应用未接受退出请求，请保存任务后手动退出") }
            while current()?.processID == pid {
                guard clock.now < limit else { throw HubError("桌面应用还未退出。请处理保存提示或手动退出后再试。") }
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        try validate()
        opening()
        if current()?.running != true { try await launch() }
        try validate()
        guard let new = current(), new.running, new.processID != expected.processID else {
            throw HubError("没有检测到新启动的桌面应用，请手动打开后核对邮箱")
        }
    }
}
