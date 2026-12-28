import AppKit
import OrbitCore
import SwiftUI

/// 卡片、图表与工具明细必须读同一份汇总，避免筛选后出现口径差异。
struct Usage: View {
    var motion = Motion()
    @ObservedObject var model: Model
    func tile(_ name: String, _ value: Int, _ hue: Color, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.headline).foregroundStyle(.secondary)
            Text(value.formatted()).contentTransition(.numericText()).font(
                .system(size: 28, weight: .semibold, design: .rounded)
            ).foregroundStyle(hue).minimumScaleFactor(0.7).lineLimit(1)
            Text(note).font(.callout).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).frost(18, tint: hue)
    }
    var body: some View {
        let period = model.range
        let report = model.report
        let samples = report.series.map(\.total)
        let total = report.overall.total
        let official = report.overall.official
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(
                        period.start.formatted(date: .abbreviated, time: .omitted) + " – "
                            + period.end.formatted(date: .abbreviated, time: .omitted)
                    ).foregroundStyle(.secondary)
                    Spacer()
                    Picker("工具", selection: $model.tool) {
                        Text("全部工具").tag(0)
                        Text("Codex CLI").tag(1)
                        Text("Claude Code").tag(2)
                        Text("Antigravity").tag(3)
                    }.labelsHidden().frame(width: 162)
                }
                HStack(spacing: 14) {
                    tile(
                        "总消耗 · Token", total, .primary,
                        "输入 \((report.overall.input).formatted())  ·  输出 \((report.overall.output).formatted())")
                    tile("官方渠道", official, .blue, "占总量 \(official*100/max(1,total))%")
                    tile("中转渠道", report.overall.relay, .teal, "占总量 \(report.overall.relay*100/max(1,total))%")
                }
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("消耗趋势").font(.headline)
                        Spacer()
                        Circle().fill(.secondary).frame(width: 9, height: 9)
                        Text("未归类 \(report.overall.unknown.formatted())")
                        Circle().fill(.blue).frame(width: 9, height: 9)
                        Text("官方")
                        Circle().fill(.teal).frame(width: 9, height: 9)
                        Text("中转")
                    }
                    HStack(alignment: .bottom, spacing: 10) {
                        let peak = samples.max() ?? 1
                        let maxK = Double(peak) / 1000
                        VStack(alignment: .trailing) {
                            Text(String(format: "%.1fK", maxK))
                            Spacer()
                            Text(String(format: "%.1fK", maxK / 2))
                            Spacer()
                            Text("0")
                        }.frame(height: 160).padding(.bottom, 22)
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(samples.indices, id: \.self) { i in
                                let height = CGFloat(samples[i]) * 160 / CGFloat(max(1, peak))
                                let base =
                                    height * CGFloat(report.series[i].official) / CGFloat(max(1, samples[i]))
                                let relay = height * CGFloat(report.series[i].relay) / CGFloat(max(1, samples[i]))
                                VStack(spacing: 8) {
                                    VStack(spacing: 0) {
                                        Rectangle().fill(.secondary.opacity(0.55)).frame(
                                            height: max(0, height - base - relay))
                                        Rectangle().fill(.teal).frame(height: relay)
                                        Rectangle().fill(.blue).frame(height: base)
                                    }.frame(maxWidth: 42).clipShape(RoundedRectangle(cornerRadius: 5))
                                    Text(samples.count > 16 && i % 3 != 0 ? "" : period.label(i)).lineLimit(1)
                                        .minimumScaleFactor(0.65).frame(height: 14)
                                }.frame(maxWidth: .infinity).help("\(samples[i]) Token")
                            }
                        }.frame(height: 182, alignment: .bottom).background {
                            VStack {
                                Divider()
                                Spacer()
                                Divider()
                                Spacer()
                                Divider()
                            }.padding(.bottom, 22)
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }.surface()
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("工具明细").font(.headline)
                        Spacer()
                        ForEach(["输入", "输出", "总计"], id: \.self) {
                            Text($0).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                        }
                    }
                    if report.tools.isEmpty { Text("所选时段暂无可用明细").foregroundStyle(.secondary) }
                    ForEach(0..<3, id: \.self) { i in
                        if let detail = report.tools[Service.allCases[i]] {
                            HStack {
                                Image(systemName: Service.allCases[i].icon).foregroundStyle(
                                    Service.allCases[i].tint)
                                Text(["Codex CLI", "Claude Code", "Antigravity"][i])
                                Spacer()
                                ForEach([detail.input, detail.output, detail.total].indices, id: \.self) {
                                    column in
                                    Text([detail.input, detail.output, detail.total][column].formatted())
                                        .monospacedDigit().frame(width: 110, alignment: .trailing)
                                }
                            }
                        }
                    }
                }.surface()
                Text(model.usageStatus).font(.callout).foregroundStyle(.secondary)
            }.padding(1).animation(motion.spring, value: model.period).animation(motion.spring, value: model.tool)
        }
    }
}
