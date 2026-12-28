import Foundation

/// 系统钥匙串和桌面缓存分两步更新。仅撤销本次写入，避免覆盖其他进程的新登录。
package struct LoginExchange {
    package init(read: @escaping () throws -> Data, write: @escaping (Data) throws -> Void, scope: URL) {
        self.read = read
        self.write = write
        self.scope = scope
    }

    private let read: () throws -> Data
    private let write: (Data) throws -> Void
    package let scope: URL
    package func apply(original: Data, next: Data) throws {
        let fm = FileManager.default
        let backup = scope.deletingLastPathComponent().appendingPathComponent(".orbit-scope-" + UUID().uuidString)
        let hadScope = fm.fileExists(atPath: scope.path)
        guard try read() == original else { throw HubError("登录已变化，切换已取消") }
        if hadScope { try fm.moveItem(at: scope, to: backup) }
        do {
            try write(next)
            guard try read() == next else { throw HubError("登录回读不一致") }
        } catch {
            let state = try? read()
            if state == next { try write(original) }
            guard (try? read()) == original else { throw HubError("无法核验登录回退，请先检查官方登录。原缓存保留在 " + backup.path) }
            if hadScope && !fm.fileExists(atPath: scope.path) { try fm.moveItem(at: backup, to: scope) }
            throw error
        }
        if hadScope { try? fm.removeItem(at: backup) }
    }
}
