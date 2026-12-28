import Foundation
import OrbitCore

/// 切换事务开始时记录原始登录。网络请求返回后必须再次比对，防止覆盖期间发生的登录或刷新。
/// 注入网络和钥匙串操作，测试只需临时目录。返回值不包含任何登录凭据。
package struct CodexChange {
    package init(store: Switcher, original: Account, target: Account) {
        self.store = store
        self.original = original
        self.target = target
    }

    private let store: Switcher
    private let original: Account
    private let target: Account

    @MainActor
    package func apply(
        credential: Switcher.Tokens,
        fetch: (Switcher.Tokens) async throws -> CodexQuota = CodexQuota.fetch,
        saveOriginal: (Data) throws -> Void
    ) async throws -> (plan: String, sample: LimitSample) {
        guard target.id != original.id, target.canSwitch, credential.belongs(to: target) else {
            throw HubError("请刷新工作台并重新选择目标账号")
        }
        let before = try Data(contentsOf: store.auth)
        guard let old = try? JSONDecoder().decode(Switcher.Login.self, from: before).tokens,
            old.belongs(to: original)
        else { throw HubError("当前登录已变化，请刷新后重试") }

        let result = try await fetch(credential)
        let snapshot = try result.snapshot(for: target)
        try Task.checkCancellation()
        guard try Data(contentsOf: store.auth) == before else { throw HubError("查询期间登录已变化，已取消切换") }
        try saveOriginal(before)
        try store.switchCLI(to: credential, expected: before, saved: old)
        return snapshot
    }
}
