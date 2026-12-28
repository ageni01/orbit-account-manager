# 工程结构

[返回首页](../README.md) · [开发与测试](../CONTRIBUTING.md) · [本地数据与安全](../SECURITY.md)

Orbit 使用 Swift Package Manager 管理模块和依赖。应用由 SwiftUI 与 AppKit 实现，启动时不需要本地 HTTP 服务。`package` 访问级别用于模块间协作，避免把内部类型公开为外部 SDK。

## 模块边界

| SwiftPM 目标 | 目录 | 职责 |
| --- | --- | --- |
| `OrbitCore` | [Sources/OrbitCore](../Sources/OrbitCore/) | 账号与额度模型、按日历分段、用量去重、渠道参数、切换流程 |
| `OrbitAdapters` | [Sources/OrbitAdapters](../Sources/OrbitAdapters/) | 服务身份与额度解析、日志扫描、文件写入、Claude 桌面配置交换 |
| `Orbit` | [Sources/Orbit](../Sources/Orbit/) | SwiftUI 主窗口、菜单栏、状态调度、钥匙串、进程和终端 |
| `OrbitImportKit` | [Migration/ImportKit](../Migration/ImportKit/) | 一次性转换、身份去重、提交与失败回退 |
| `OrbitImport` | [Migration/CLI](../Migration/CLI/) | 可选的 `orbit-import` 命令行入口 |
| `OrbitChecks` | [Tests](../Tests/) | 读取合成样本、创建临时目录并验证跨模块行为 |

`OrbitCore` 只依赖 Foundation。`OrbitAdapters` 依赖核心模块和 Zstandard，`Orbit` 依赖核心模块和适配器。迁移工具与测试单独编译，两者都不会被链接到应用中。

## 主要流程

### 账号与额度

[Model](../Sources/Orbit/State.swift) 在主线程调度刷新和切换。主窗口和菜单栏共享状态。服务返回的原始内容留在适配器内，UI 使用 [Account](../Sources/OrbitCore/Accounts.swift) 和 [LimitSample](../Sources/OrbitCore/LimitSample.swift)。

- **Codex** 用邮箱加工作区 ID 核验身份。[切换事务](../Sources/OrbitAdapters/CodexChange.swift) 在联网前后比对登录文件，校验目标额度，再保存原登录并执行带锁的文件替换。[桌面重启流程](../Sources/OrbitCore/CodexDesktopState.swift) 单独处理用户推迟、拒绝退出、超时与重新核对。
- **Claude** 每个账号使用一份独立 CLI 配置。[额度解析器](../Sources/OrbitAdapters/ClaudeQuota.swift) 检查 UUID、时间和可用窗口。桌面端由 [DesktopProfiles](../Sources/OrbitAdapters/DesktopProfiles.swift) 负责同卷目录交换。
- **Antigravity** 的用量响应没有可直接绑定的邮箱。[额度适配器](../Sources/OrbitAdapters/AntigravityQuota.swift) 在查询前后分别确认登录。邮箱唯一时支持升级后的登录类型，同邮箱有多份记录时进一步匹配登录类型。实际切换仍要求同类型登录。

### 本地统计

[NativeUsage](../Sources/OrbitAdapters/NativeUsage.swift) 读取本地文件，缓存文件修改时间、大小和计量行。压缩日志通过 [Zstandard](../Sources/OrbitAdapters/Zstd.swift) 在内存中解压。累计计数转为增量后，`Reading` 按 [Period](../Sources/OrbitCore/Periods.swift) 划入时间段，再由 [UsageReport](../Sources/OrbitCore/Usage.swift) 去重和汇总。

[测试样本](../Tests/Fixtures/events.json) 约定 `id` 带有来源标识，`bucket` 从零开始。`relay` 为 `true` 表示中转，为 `false` 表示官方，缺失或 `null` 表示未知。历史记录不根据当前的渠道配置重新归类。

### 渠道与进程

[LaunchPlan](../Sources/OrbitCore/Profiles.swift) 校验协议、地址和参数。[LaunchTicket](../Sources/Orbit/Services/Launcher.swift) 通过一次性标识把启动请求交给终端，票据有效期为 120 秒。启动时再次核对所选渠道和代理，再按需从钥匙串读取密钥并放入目标进程环境。渠道密钥不会拼接到终端命令行。

## 其他平台

当前应用只支持 macOS。后续平台可以复用领域模型、事件格式和测试样本。AppKit、SwiftUI、Security、桌面进程检测和目录交换各自依赖 macOS 行为，移植时需要对应的界面和系统适配实现。核心模块不应引入这些框架。

## 依赖与参考

- [Zstandard 1.5.7](https://github.com/facebook/zstd/tree/v1.5.7) 由 SwiftPM 获取，版本和提交见 [Package.resolved](../Package.resolved)。项目保留了上游 [BSD 许可声明](../Licenses/zstd.txt)。
- [CC Switch](https://github.com/farion1231/cc-switch) 的 Claude 用量与 Antigravity 登录流程提供了参考。[许可声明](../Licenses/cc-switch.txt)
- [Codex Switcher](https://github.com/Lampese/Codex-Switcher) 的额度与桌面配置流程提供了参考。[许可声明](../Licenses/Codex-Switcher.txt)
