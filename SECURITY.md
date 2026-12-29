# 本地数据与安全

[返回首页](README.md) · [使用指南](docs/usage.md)

## 如何报告

发现凭据暴露、账号错配或越权读写等问题时，请不要公开发布复现细节。优先使用仓库 [Security](https://github.com/ageni01/orbit-account-manager/security) 页面上的私密报告入口。如果该入口不可用，请先在 Issues 请求私下联系，只写受影响的版本与功能名称。

普通问题可使用虚构数据复现。请勿附带真实邮箱、工作区标识、账号目录、原始日志、钥匙串导出、登录文件、授权头、代理地址或未脱敏的截图。

**For security reports**, use GitHub's private reporting option if available. Otherwise request a private contact channel without disclosing sensitive details. Never post credentials, session files or raw logs in public issues.

## 哪些内容保存在本机

| 位置 | 内容 |
| --- | --- |
| macOS 钥匙串 | Orbit 保存的 Codex 和 Antigravity 登录副本，以及第三方渠道密钥 |
| `~/Library/Application Support/OrbitNative/` | 账号元数据、别名、额度快照、渠道和代理配置、临时启动文件 |
| `OrbitNative/ClaudeProfiles/` | 按账号独立保存的 Claude Code 配置 |
| `OrbitNative/ClaudeProfiles/Relays/<UUID>/` | 各中转站的独立 Claude Code 设置和项目日志，更换密钥或删除渠道后仍可能保留历史记录 |
| `OrbitNative/DesktopProfiles/` | 交换后暂存的 Claude Desktop 完整配置，可能包含会话数据 |
| `OrbitNative/Backups/` | 迁移工具创建的元数据备份 |
| `~/.codex/auth.json` 和 `~/.codex/orbit.previous.json` | 默认 Codex 登录及切换时生成的上一次登录备份 |
| 系统偏好设置 | 外观、定时刷新开关、待核对的 Codex 账号记录 ID 与切换时间 |

Orbit 读取本机客户端的用量日志。账号移除与官方注销是分开的操作，Claude 独立配置和桌面配置不会随工作台记录自动删除。备份和配置目录同样需要妥善保管。

## 什么时候会联网

- 本机统计读取设备上的日志。点击查询、切换时的身份核验和启用的定时额度查询可能访问官方服务，或启动已安装的官方命令行工具。
- 自定义渠道会改变目标会话的请求地址。该服务可能收到模型请求、提示词和代码。请确认域名、接口路径、协议和认证方式。
- 官方登录通过客户端完成。Orbit 不要求在 GitHub Issue 中提供验证码、令牌或私钥。

## 使用第三方中转站

- 预览地址和保存配置均在本机进行。Orbit 不安装根证书、不解密 HTTPS、不修改系统代理。中转站会作为所选模型请求的接收方，请只使用可信的中转站、代理和工作目录。
- 密钥存入钥匙串，启动时通过目标 CLI 的进程环境传递。工具、插件及其子进程可能读取或继承环境变量。避免在项目脚本中打印环境、公开诊断包或粘贴完整日志。渠道名称、地址和模型 ID 以明文保存在本机，不能填写密钥。
- 修改地址或认证方式需要重新输入密钥。自 0.2.0 起，新写入的密钥在钥匙串里关联了地址、协议和认证方式。手动改动配置后若与记录不符，助手会停止启动。旧密钥仍可使用，重新填写并保存后即可启用此校验。
- 远程中转只接受 HTTPS。本机回环地址可以使用 HTTP，必须直连或选择本机代理。不要在代理地址里写入账号和密码。
- Claude 中转会话使用独立配置目录，并通过 [CLI 设置来源](https://code.claude.com/docs/en/cli-reference) 跳过用户、项目和本地设置，以减少请求目标被覆盖的风险。受管策略仍会生效。此设置不隔离工作目录、工具执行或文件访问。
- 恢复默认、删除渠道或轮换密钥只影响之后的启动。要立即停用密钥，请关闭仍在使用它的会话，并在签发方撤销该密钥。

## 提交与分发

只提交源码、公开说明和合成测试数据。`.gitignore` 已排除本机工具、应用包、登录文件、日志与备份，提交前仍需检查实际暂存内容。默认构建使用本机临时签名。重新构建后 macOS 可能再次询问钥匙串授权，请确认应用来源和目标路径。
