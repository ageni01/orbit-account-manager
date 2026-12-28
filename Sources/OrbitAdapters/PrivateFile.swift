import Foundation
import OrbitCore

/// 在目标目录准备私有临时文件，完成写入后再原子替换，避免读到半份配置。
package enum PrivateFile {
    package static func write(_ data: Data, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = dir.appendingPathComponent(".orbit-" + UUID().uuidString)
        guard fm.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw HubError("不能创建私有文件")
        }
        defer { try? fm.removeItem(at: temp) }
        let file = try FileHandle(forWritingTo: temp)
        try file.write(contentsOf: data)
        try file.synchronize()
        try file.close()
        guard rename(temp.path, url.path) == 0 else { throw HubError("保存失败，原文件未替换") }
    }
}
