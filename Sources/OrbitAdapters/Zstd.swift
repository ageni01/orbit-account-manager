import Foundation
import OrbitCore
import libzstd

/// 只在内存中解压。允许拼接帧，限制单文件大小，不把会话副本写入临时目录。
enum CompressedLog {
    static func read(_ url: URL) throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard url.pathExtension == "zst" else { return data }
        let failure = HubError("压缩日志不完整或超出单文件上限")
        guard let stream = ZSTD_createDStream() else { throw failure }
        defer { ZSTD_freeDStream(stream) }
        guard ZSTD_isError(ZSTD_initDStream(stream)) == 0 else { throw failure }
        var result = Data()
        var chunk = Data(count: ZSTD_DStreamOutSize())
        try data.withUnsafeBytes { bytes in
            var input = ZSTD_inBuffer(src: bytes.baseAddress, size: bytes.count, pos: 0)
            var remaining = 1
            while input.pos < input.size {
                let before = input.pos
                let count = try chunk.withUnsafeMutableBytes { buffer in
                    var output = ZSTD_outBuffer(dst: buffer.baseAddress, size: buffer.count, pos: 0)
                    remaining = ZSTD_decompressStream(stream, &output, &input)
                    guard ZSTD_isError(remaining) == 0, output.pos > 0 || before != input.pos else {
                        throw failure
                    }
                    return output.pos
                }
                guard result.count + count < 512 * 1024 * 1024 else { throw failure }
                result.append(chunk.prefix(count))
            }
            guard remaining == 0 else { throw failure }
        }
        return result
    }
}
