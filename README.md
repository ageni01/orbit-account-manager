# Orbit · macOS 多账号管理器

在一个原生 SwiftUI 工作台里管理 **Codex、Claude 和 Antigravity（反重力）**。通过邮箱和自定义名称辨认账号，查看剩余额度、重置时间和本机 Token 用量，在菜单栏切换账号、渠道与代理。

[English](README.en.md) · [使用指南](docs/usage.md) · [迁移账号](Migration/README.md) · [工程结构](docs/architecture.md) · [参与开发](CONTRIBUTING.md) · [MIT](LICENSE)

![Orbit 账号总览，三个平台概览卡片和五个示例账号的剩余额度](docs/assets/overview.png)

*界面预览使用虚构邮箱和示例数据。实际额度窗口由各服务返回。*

## 快速开始

适用于 **macOS 14 及以上**。已在 Apple Silicon 验证。构建需要 Git、Swift 6.2 及以上和 macOS 26 或更新的 SDK，可使用对应的 Xcode 或 Apple Command Line Tools。

```sh
git clone https://github.com/ageni01/orbit-account-manager.git
cd orbit-account-manager
./build.sh
open dist/Orbit.app
```

首次构建由 Swift Package Manager 获取锁定版本的 [Zstandard](https://github.com/facebook/zstd)。脚本会组装应用并检查本机临时签名。仓库提供源码，未附带厂商客户端、登录凭据或已公证的安装包。

按需安装并登录对应的官方工具，然后在 Orbit 点击 **添加账号**。只使用一个平台时，无需安装另外两个。Orbit 独立运行，无需启动 CC Switch、Codex Switcher 或本地网页服务。

## 支持范围

| 平台 | 切换影响范围 | 额度查询 | 自定义渠道与代理 |
| --- | --- | --- | --- |
| Codex | 新开的默认 CLI，可选择重启桌面应用并核对账号 | 按邮箱和工作区核验套餐与用量窗口 | Responses、HTTP / HTTPS 代理 |
| Claude | 从 Orbit 启动的 Claude Code。桌面端单独切换配置 | 官方 CLI 的 `/usage`，验证账号和缓存时间 | Messages、HTTP / HTTPS 代理 |
| Antigravity | 同一登录类型的已收录账号，切换前需退出客户端 | 官方 `agy` 只查询当前登录，可查看多个模型组 | 暂不支持 |

- **账号总览** 支持搜索邮箱、名称和套餐，筛选低额度账号，调整排序、配色、透明度和列表密度。
- **用量统计** 按今日、本周、本月汇总输入和输出，区分官方、中转和未归类的记录。[查看深色统计界面](docs/assets/usage.png)
- **渠道与代理** 为 Codex CLI 和 Claude Code 分别选择中转站、模型、认证方式和可选网络代理。启动前可预览目标地址。仅影响从 Orbit 新启动的终端，不拦截流量或修改系统代理。[接入指南](docs/usage.md#渠道与代理) · [查看界面](docs/assets/routes.png)

> [!IMPORTANT]
> 切换前请先收录当前登录并保存工作。桌面客户端可能保留独立登录，重启后请核对邮箱和工作区。自定义渠道可能接收代码和提示词，请仅使用可信服务。详见[本地数据与安全说明](SECURITY.md)。

## 开发与验证

```sh
make test    # 使用模拟账号和临时目录运行回归测试
make lint    # 检查 Swift 样式、脚本和 Info.plist
make check   # 一并验证发布构建、签名和可选迁移工具
```

可在 Xcode 打开 [Package.swift](Package.swift) 阅读和调试源码。核心模型、服务适配器和 macOS 界面分属独立模块，当前只提供 macOS 应用。详见[工程结构](docs/architecture.md)和[贡献指南](CONTRIBUTING.md)。

## 许可与致谢

Orbit 采用 [MIT 许可证](LICENSE)。感谢 [CC Switch](https://github.com/farion1231/cc-switch) 和 [Codex Switcher](https://github.com/Lampese/Codex-Switcher) 提供流程参考。相关许可及 Zstandard 声明保留在 [Licenses](Licenses/)。Orbit 是独立开源项目，与上述服务提供商没有隶属关系。
