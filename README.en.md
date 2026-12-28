# Orbit · Native account manager for macOS

Manage Codex, Claude and Antigravity accounts from a SwiftUI dashboard and the menu bar. Identify logins by email and an editable label, check quota windows, and inspect local token usage by day, week or month.

[简体中文](README.md) · [Usage guide (中文)](docs/usage.md) · [Architecture (中文)](docs/architecture.md) · [Security](SECURITY.md) · [MIT](LICENSE)

![Daily token usage in Orbit, using synthetic data](docs/assets/usage.png)

## Build from source

Orbit targets macOS 14 or later and has been tested on Apple Silicon. Use Xcode or Apple Command Line Tools with Swift 6.2 or later and the macOS 26 SDK or newer.

```sh
git clone https://github.com/ageni01/orbit-account-manager.git
cd orbit-account-manager
./build.sh
open dist/Orbit.app
```

The first build fetches the pinned Zstandard dependency through Swift Package Manager. The script builds a locally signed app. Install the official clients you use separately. Orbit runs independently of CC Switch and Codex Switcher. The interface is currently in Simplified Chinese.

## Switching accounts

| Service | What changes | Quota source |
| --- | --- | --- |
| Codex | The default login for new CLI sessions. Restarting the desktop app is optional. Verify its email and workspace after launch. | Account and usage data returned by the service |
| Claude | New Claude Code sessions started by Orbit. Desktop profiles are managed separately. | The official CLI's `/usage` and account-bound cache |
| Antigravity | Saved logins of the same type after the clients have exited | Current login only, via `agy usage --json` |

Save your work and enroll the active account before switching. Orbit stores login copies for Codex and Antigravity and third-party API keys in macOS Keychain. Local settings, profile folders and backup files may also contain sensitive information. Never attach them to a public issue.

Codex and Claude support custom providers and per-tool HTTP or HTTPS proxies for new sessions launched by Orbit. Pick providers you trust with your prompts and code. Token totals come from available local logs and may differ from billing data.

## Development

Run `make test` for the synthetic regression suite or `make check` to include formatting checks, packaging, signature verification and the optional importer build. The [contribution guide](CONTRIBUTING.md) explains the SwiftPM targets and test options.

Orbit is an independent project licensed under [MIT](LICENSE). See [third-party notices](Licenses/) for Zstandard and the projects that informed the integration work.
