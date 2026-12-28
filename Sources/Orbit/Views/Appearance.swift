import SwiftUI

/// AppKit 的离屏位图无法合成独立的系统玻璃层。静态导出使用同色的半透明填充。
let exportingPreview = ProcessInfo.processInfo.environment["ORBIT_PREVIEW_PNG"] != nil

/// 预览只持久化外观；不把账号、搜索词或代理地址写入偏好文件。
struct Look: Codable, Equatable {
    var mode = 0
    var palette = 0
    var opacity = 0.38
    var cards = true
    var secondary = true
    var resets = true
    var compact = false
    var motion = true
    var sort = 0

    static let palettes: [[Color]] = [
        [Color(red: 0.19, green: 0.4, blue: 0.96), .cyan, .purple],
        [.teal, .mint, .blue],
        [.purple, .pink, .indigo],
        [.orange, .yellow, .pink],
        [.gray, .gray, .gray],
    ]
    var hues: [Color] { Self.palettes.indices.contains(palette) ? Self.palettes[palette] : Self.palettes[0] }
    var scheme: ColorScheme? { mode == 0 ? nil : mode == 1 ? .light : .dark }
    static func load() -> Self {
        if exportingPreview {
            return Look(mode: ProcessInfo.processInfo.environment["ORBIT_DARK"] == "1" ? 2 : 1)
        }
        guard let data = UserDefaults.standard.data(forKey: "workspace.look.v1"),
            let look = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return look
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "workspace.look.v1") }
}

private struct LookKey: EnvironmentKey { static let defaultValue = Look() }
extension EnvironmentValues {
    var look: Look {
        get { self[LookKey.self] }
        set { self[LookKey.self] = newValue }
    }
}

/// 只对用户触发的变化做短动画。系统减少动态效果设置高于应用偏好。
struct Motion: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.look) var look
    var enabled: Bool { look.motion && !reduce }
    var spring: Animation? { enabled ? .smooth(duration: 0.3, extraBounce: 0.03) : nil }
    var quick: Animation? { enabled ? .easeOut(duration: 0.15) : nil }
}

struct WorkspaceBackground: View {
    @Environment(\.colorScheme) var scheme
    @Environment(\.look) var look
    @Environment(\.accessibilityReduceTransparency) var solid
    var body: some View {
        let dark = scheme == .dark
        ZStack {
            (dark ? Color(red: 0.065, green: 0.078, blue: 0.12) : Color(red: 0.935, green: 0.955, blue: 0.995))
            if !solid {
                GeometryReader { geo in
                    let w = max(geo.size.width, geo.size.height)
                    ForEach(0..<3, id: \.self) { i in
                        let center = [UnitPoint(x: 0.48, y: 0.01), .bottomLeading, UnitPoint(x: 1, y: 0.32)][i]
                        RadialGradient(
                            colors: [look.hues[i].opacity(dark ? 0.38 : 0.32), .clear], center: center,
                            startRadius: 0, endRadius: w * 0.65)
                    }
                }
            }
        }.ignoresSafeArea()
    }
}

/// 信息面板用一层材质承载多行数据；不为每个滚动行单独创建背景模糊。
private struct Frost: ViewModifier {
    @Environment(\.look) var look
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var solid
    var radius: CGFloat
    var tint: Color
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content.background {
            if solid {
                shape.fill(Color(nsColor: .controlBackgroundColor))
            } else {
                shape.fill(
                    exportingPreview
                        ? AnyShapeStyle((dark ? Color.black : Color.white).opacity(0.12))
                        : AnyShapeStyle(.ultraThinMaterial)
                )
                .overlay(shape.fill((dark ? Color.black : Color.white).opacity(look.opacity)))
                .overlay(
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.16), .clear], startPoint: .topTrailing,
                            endPoint: .bottomLeading))
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(dark ? 0.32 : 0.95), .white.opacity(0.12), .white.opacity(0.46),
                            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                )
                .shadow(color: .black.opacity(dark ? 0.12 : 0.045), radius: 9, y: 4)
            }
        }
    }
}
extension View {
    func frost(_ radius: CGFloat = 18, tint: Color = .clear) -> some View {
        modifier(Frost(radius: radius, tint: tint))
    }
    @ViewBuilder func glassControl(primary: Bool = false) -> some View {
        if #available(macOS 26, *), !exportingPreview {
            if primary { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else if primary {
            self.buttonStyle(.borderedProminent)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}

struct Personalize: View {
    @Binding var look: Look
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("自定义工作台").font(.title3.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Picker("外观", selection: $look.mode) {
                Text("系统").tag(0)
                Text("浅色").tag(1)
                Text("深色").tag(2)
            }.pickerStyle(.segmented)
            HStack {
                Text("配色")
                Spacer()
                ForEach(0..<Look.palettes.count, id: \.self) { i in
                    let name = ["晴空", "海盐", "紫藤", "日落", "雾灰"][i]
                    Button {
                        look.palette = i
                    } label: {
                        Circle().fill(
                            LinearGradient(
                                colors: Look.palettes[i], startPoint: .bottomLeading, endPoint: .topTrailing)
                        )
                        .frame(width: 29, height: 29)
                        .overlay {
                            if i == look.palette {
                                Image(systemName: "checkmark").bold().foregroundStyle(.white).shadow(radius: 2)
                            }
                        }
                    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
                }
            }
            Slider(value: $look.opacity, in: 0...0.92) { Text("磨砂浓度") }
            Divider()
            Picker("账号排序", selection: $look.sort) {
                Text("默认").tag(0)
                Text("主要额度从低到高").tag(1)
                Text("当前账号优先").tag(2)
                Text("邮箱字母顺序").tag(3)
            }
            Toggle("显示平台概览", isOn: $look.cards)
            Toggle("显示其他额度", isOn: $look.secondary)
            Toggle("显示重置时间", isOn: $look.resets)
            Toggle("紧凑列表", isOn: $look.compact)
            Toggle("界面动效", isOn: $look.motion)
            Divider()
            HStack {
                Button("恢复默认") { look = Look() }
                Spacer()
                Text("自动保存到本机").font(.caption).foregroundStyle(.secondary)
            }
        }.toggleStyle(.switch).padding(20).frame(width: 330)
    }
}
