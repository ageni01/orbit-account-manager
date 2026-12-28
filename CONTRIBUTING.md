# 参与开发

[返回首页](README.md) · [工程结构](docs/architecture.md) · [安全说明](SECURITY.md)

## 本机准备

使用带有 Swift 6.2 或更新版本、macOS 26 或更新 SDK 的 Xcode 或 Apple Command Line Tools。最低运行系统为 macOS 14，系统玻璃按钮仅在支持的系统上启用，旧系统使用标准按钮样式。

```sh
swift --version
xcrun --sdk macosx --show-sdk-version
make help
make check
```

首次解析依赖需要访问 GitHub。`Package.resolved` 应随源码一起提交。只在有意升级依赖时运行 `swift package resolve`，并审阅版本、提交号和许可变更。

| 命令 | 作用 |
| --- | --- |
| `swift build --product Orbit` | 快速编译调试版可执行文件 |
| `make build` | 编译发布版，组装并验证 `dist/Orbit.app` 的签名 |
| `./build.sh "/tmp/Orbit Dev.app"` | 指定本地输出路径，推荐与日常使用的应用分开 |
| `make test` | 使用临时目录和合成数据运行回归 |
| `make lint` / `make format` | 检查或就地整理 Swift 源码风格 |
| `make importer` | 仅编译[迁移工具](Migration/README.md)并显示帮助 |
| `make check` | 检查样式与脚本、运行回归、构建应用并验证导入器 |

使用 `make test` 或 `./test.sh` 运行回归套件。它通过 SwiftPM 的 `orbit-checks` 可执行目标运行，适用于没有 XCTest 和 Swift Testing 模块的命令行工具环境。默认测试不读取真实登录、不写入系统钥匙串，也不请求账号服务。

## 可选的本机检查

以下命令会使用本机数据，仅在本人设备上按需执行。提交问题时请使用合成样本，不要贴原始输出。

```sh
./test.sh --local                   # 只读扫描当前用户的用量日志
agy usage --json | ./test.sh --agy-json  # 用官方响应核对额度解析
```

标准构建不会附带官方 CLI。如确需在自己的 Apple Silicon Mac 上复用已安装的本地工具，`./build.sh --with-local-tools` 可从以下路径复制本地文件。该选项仅供本机调试，仓库不提供这些文件，请勿把工具或包含它们的应用包提交到 Git。

```text
Tools/agy
Tools/node_modules/@anthropic-ai/claude-code-darwin-arm64/claude
Tools/node_modules/@anthropic-ai/claude-code-darwin-arm64/LICENSE.md
```

## 提交前

1. 将规则、客户端格式和 macOS 系统调用放入对应的[模块](docs/architecture.md)。为身份核验、失败回退和跨进程状态变化补充说明。
2. 为行为变化补充回归。使用 `example.com` 或 `example.org` 地址、临时目录和可注入的服务调用。界面变化请附带使用虚构账号的预览。
3. 执行 `make format`、`make check` 和 `git diff --check`，确认无关文件未进入暂存区。
4. 在合并请求里写明变动、验证步骤和仍未验证的平台。请勿上传应用包、个人配置、会话日志或凭据。

如涉及账号泄露或越权问题，请先阅读[安全报告方式](SECURITY.md#如何报告)。
