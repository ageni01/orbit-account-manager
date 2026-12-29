import Foundation
import OrbitCore

/// 服务自身 JSONL 是唯一来源。跳过对话行；缓存只有时间、计数与去重键。
package actor NativeUsage {
    struct Cached {
        let stamp: Date
        let size: Int
        let rows: [Reading]
    }
    package private(set) var skipped = 0
    var cache: [URL: Cached] = [:]
    package static let shared = NativeUsage()
    package func scan(home: URL, profiles: URL, since: Date) -> [Reading] {
        let fm = FileManager.default
        // 在 macOS 上，同一个目录可能以 /var 与 /private/var 两种形式出现。
        // 对根目录和枚举结果都解析真实路径，不能按未解析路径的长度直接截取。
        let relayRoot = SessionRoute.claudeRelayRoot(profiles).resolvingSymlinksInPath().pathComponents
        func isClaudeRelayLog(_ file: URL) -> Bool {
            let path = file.resolvingSymlinksInPath().pathComponents
            guard path.starts(with: relayRoot), path.count > relayRoot.count + 1 else { return false }
            return UUID(uuidString: path[relayRoot.count]) != nil
        }
        var results: [Reading] = []
        var seen = Set<URL>()
        skipped = 0
        let roots: [(URL, Service)] = [
            (home.appendingPathComponent(".codex/sessions"), .codex),
            (home.appendingPathComponent(".codex/archived_sessions"), .codex),
            (home.appendingPathComponent(".claude/projects"), .claude), (profiles, .claude),
            (home.appendingPathComponent(".gemini/antigravity/brain"), .ag),
        ]
        for (root, service) in roots {
            guard
                let files = fm.enumerator(
                    at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                    options: service == .ag ? [] : [.skipsHiddenFiles])
            else { continue }
            for case let file as URL in files
            where file.pathExtension == "jsonl" || file.lastPathComponent.hasSuffix(".jsonl.zst") {
                var fallback = file.lastPathComponent
                if service == .ag {
                    guard fallback == "transcript_full.jsonl" || fallback == "transcript.jsonl" else { continue }
                    fallback =
                        file.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                        .lastPathComponent
                }
                guard
                    let meta = try? file.resourceValues(forKeys: [
                        .contentModificationDateKey, .fileSizeKey, .isSymbolicLinkKey,
                    ]),
                    meta.isSymbolicLink != true, let stamp = meta.contentModificationDate, stamp >= since,
                    let size = meta.fileSize, seen.insert(file).inserted
                else { continue }
                if cache[file]?.stamp != stamp || cache[file]?.size != size {
                    guard let bytes = try? CompressedLog.read(file) else {
                        skipped += 1
                        continue
                    }
                    // 只认 Orbit 独立创建的中转目录。旧日志无法确认渠道，继续归入“未归类”。
                    let knownRelay = root == profiles && isClaudeRelayLog(file)
                    cache[file] = Cached(
                        stamp: stamp, size: size,
                        rows: Self.parse(bytes, service: service, fallback: fallback, claudeRelay: knownRelay))
                }
                results.append(contentsOf: cache[file]?.rows ?? [])
            }
        }
        cache = cache.filter { seen.contains($0.key) }
        return results.filter { $0.time >= since }
    }

    package static func parse(_ data: Data, service: Service, fallback: String, claudeRelay: Bool = false)
        -> [Reading]
    {
        var rows: [Reading] = []
        var session = fallback
        var previousIn = 0
        var previousOut = 0
        var relay: Bool?
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        let markers =
            (service == .codex
            ? ["\"session_meta\"", "\"token_count\""]
            : service == .ag ? ["\"input_tokens\"", "\"output_tokens\""] : ["\"usage\""]).map { Data($0.utf8) }
        var start = data.startIndex
        while start < data.endIndex {
            let end = data[start...].firstIndex(of: 10) ?? data.endIndex
            let line = data[start..<end]
            start = end + 1
            guard markers.contains(where: { line.range(of: $0) != nil }),
                let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                let raw = (obj["timestamp"] ?? obj["created_at"]) as? String,
                let date = format.date(from: raw) ?? plain.date(from: raw)
            else { continue }
            if service == .codex {
                guard let p = obj["payload"] as? [String: Any] else { continue }
                if obj["type"] as? String == "session_meta" {
                    session = p["id"] as? String ?? session
                    switch p["model_provider"] as? String {
                    case "openai": relay = false
                    case let provider? where SessionRoute.isCodexRelay(provider): relay = true
                    default: relay = nil
                    }
                    continue
                }
                guard p["type"] as? String == "token_count", let info = p["info"] as? [String: Any],
                    let totals = info["total_token_usage"] as? [String: Any],
                    let i = totals["input_tokens"] as? Int, let o = totals["output_tokens"] as? Int, i >= 0, o >= 0
                else { continue }
                guard i >= previousIn, o >= previousOut else {
                    previousIn = i
                    previousOut = o
                    continue
                }
                let deltaIn = i - previousIn
                let deltaOut = o - previousOut
                previousIn = i
                previousOut = o
                // 子代理或恢复会话可能继承父会话累计值。只计当前请求的实际消耗。
                let last = info["last_token_usage"] as? [String: Any]
                let billedIn = min(deltaIn, last?["input_tokens"] as? Int ?? deltaIn)
                let billedOut = min(deltaOut, last?["output_tokens"] as? Int ?? deltaOut)
                if billedIn + billedOut > 0 {
                    rows.append(
                        Reading(
                            id: "cx:\(session):\(i):\(o)", time: date, service: .codex, relay: relay,
                            input: billedIn, output: billedOut))
                }
            } else if service == .ag {
                guard obj["status"] as? String == "DONE", let step = obj["step_index"] as? Int else { continue }
                let count =
                    (obj["input_tokens"] as? Int ?? 0) + (obj["cache_read_tokens"] as? Int ?? 0)
                    + (obj["cache_creation_tokens"] as? Int ?? 0)
                let out = obj["output_tokens"] as? Int ?? 0
                if count + out > 0 {
                    rows.append(
                        Reading(
                            id: "ag:\(session):\(step)", time: date, service: service, relay: nil, input: count,
                            output: out))
                }
            } else {
                guard obj["type"] as? String == "assistant", let msg = obj["message"] as? [String: Any],
                    let id = msg["id"] as? String, let usage = msg["usage"] as? [String: Any],
                    let i = usage["input_tokens"] as? Int, let o = usage["output_tokens"] as? Int
                else { continue }
                let all =
                    i + (usage["cache_read_input_tokens"] as? Int ?? 0)
                    + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                rows.append(
                    Reading(
                        id: "cl:" + id, time: date, service: .claude, relay: claudeRelay ? true : nil, input: all,
                        output: o))
            }
        }
        return rows
    }
}
