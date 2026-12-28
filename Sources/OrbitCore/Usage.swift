import Foundation

/// 跨平台计量输入。采集器先将累计计数转换成增量，敏感请求内容不进入模型。
/// id 必须包含来源命名空间。缓存与推理子项若已计入输入/输出，不再重复相加。
package struct UsageEvent: Codable {
    package init(id: String, service: Service, bucket: Int, relay: Bool?, input: Int, output: Int) {
        self.id = id
        self.service = service
        self.bucket = bucket
        self.relay = relay
        self.input = input
        self.output = output
    }

    package let id: String
    package let service: Service
    package let bucket: Int
    package let relay: Bool?
    package let input: Int
    package let output: Int
}

package struct Totals: Equatable {
    package init(input: Int = 0, output: Int = 0, official: Int = 0, unknown: Int = 0) {
        self.input = input
        self.output = output
        self.official = official
        self.unknown = unknown
    }

    package var input = 0
    package var output = 0
    package var official = 0
    package var unknown = 0
    package var total: Int { input + output }
    package var relay: Int { total - official - unknown }

    package mutating func include(_ event: UsageEvent) {
        input += event.input
        output += event.output
        if event.relay == nil { unknown += event.input + event.output }
        if event.relay == false { official += event.input + event.output }
    }
}

/// 调用方按本地时区划分时间桶。计量层只依赖事件本身，不读取当前渠道配置。
/// 切换渠道不能把此前的官方请求重新归类为中转流量。
package struct UsageReport {
    package private(set) var overall = Totals()
    package private(set) var tools: [Service: Totals] = [:]
    package private(set) var series: [Totals]

    package init(events: [UsageEvent], buckets: Int, filter: Service? = nil) {
        series = Array(repeating: Totals(), count: buckets)
        var seen = Set<String>()
        for event in events {
            guard series.indices.contains(event.bucket), event.input >= 0, event.output >= 0,
                filter == nil || event.service == filter, seen.insert(event.id).inserted
            else { continue }
            overall.include(event)
            series[event.bucket].include(event)
            tools[event.service, default: Totals()].include(event)
        }
    }
}
