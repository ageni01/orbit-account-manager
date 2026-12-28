import Foundation

/// 日、周、月的边界使用本地日历。按日期计算天数，避免夏令时的 23/25 小时偏差。
package struct Period {
    package let start: Date
    package let end: Date
    package let kind: Int
    package let calendar: Calendar
    package let buckets: Int
    package init(_ kind: Int, now: Date = Date(), calendar: Calendar = .current) {
        self.kind = kind
        var c = calendar
        c.firstWeekday = 2
        self.calendar = c
        start = c.dateInterval(of: [Calendar.Component.day, .weekOfYear, .month][kind], for: now)!.start
        end = now
        buckets = kind == 0 ? 8 : (c.dateComponents([.day], from: start, to: now).day ?? 0) + 1
    }
    package func bucket(_ date: Date) -> Int {
        if kind == 0 { return calendar.component(.hour, from: date) / 3 }
        return calendar.dateComponents([.day], from: start, to: date).day ?? 0
    }
    package func label(_ index: Int) -> String {
        if kind == 0 { return "\(index*3)时" }
        return "\(calendar.component(.day,from:calendar.date(byAdding:.day,value:index,to:start)!))日"
    }
}

package struct Reading {
    package init(id: String, time: Date, service: Service, relay: Bool?, input: Int, output: Int) {
        self.id = id
        self.time = time
        self.service = service
        self.relay = relay
        self.input = input
        self.output = output
    }

    package let id: String
    package let time: Date
    package let service: Service
    package let relay: Bool?
    package let input: Int
    package let output: Int
    package func event(_ period: Period) -> UsageEvent? {
        guard time >= period.start && time <= period.end else { return nil }
        return UsageEvent(
            id: id, service: service, bucket: period.bucket(time), relay: relay, input: input, output: output)
    }
}
package struct HubError: LocalizedError {
    package let errorDescription: String?
    package init(_ message: String) { errorDescription = message }
}
