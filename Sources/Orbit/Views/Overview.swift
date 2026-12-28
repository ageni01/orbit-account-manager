import OrbitCore
import SwiftUI

struct OverviewCard: View {
    let service: Service
    let account: Account?
    let route: String
    let select: () -> Void
    @State private var hovered = false
    @State private var appeared = false
    var motion = Motion()
    var body: some View {
        let value = account?.quota ?? 0
        let ink = account?.low == true && value <= 20 ? Color.orange : service.tint
        Button(action: select) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: service.icon).foregroundStyle(service.tint)
                    Text(service.rawValue).font(.headline)
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(hovered ? service.tint : .secondary)
                }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let a = account, !a.alias.isEmpty { Text(a.alias).fontWeight(.medium).lineLimit(1) }
                        Text(verbatim: account?.email ?? "当前登录未确认").font(.callout).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }.help(account?.identity ?? "")
                    Spacer(minLength: 0)
                    ZStack {
                        Circle().stroke(ink.opacity(0.13), lineWidth: 5)
                        Circle().trim(from: 0, to: appeared ? CGFloat(value) / 100 : 0)
                            .stroke(ink.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(account?.quota.map { "\($0)%" } ?? "—").font(
                            .system(size: 14, weight: .bold, design: .rounded)
                        )
                        .contentTransition(.numericText())
                    }.frame(width: 49, height: 49).padding(3)
                }
                HStack {
                    Text((account?.quotaLabel ?? service.window) + "剩余")
                    Spacer()
                    Label(route, systemImage: "arrow.triangle.branch")
                }.lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 17).padding(.vertical, 14).frost(20, tint: service.tint).contentShape(
                RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain)
            .offset(y: hovered && motion.enabled ? -3 : 0)
            .overlay(
                RoundedRectangle(cornerRadius: 20).strokeBorder(service.tint.opacity(hovered ? 0.4 : 0)).offset(
                    y: hovered && motion.enabled ? -3 : 0
                ).allowsHitTesting(false)
            )
            .animation(motion.quick, value: hovered)
            .animation(motion.spring, value: value)
            .onHover { hovered = $0 }
            .onAppear { withAnimation(motion.enabled ? .easeOut(duration: 0.48) : nil) { appeared = true } }
    }
}
