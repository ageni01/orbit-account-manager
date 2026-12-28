#!/bin/zsh
# 从 SwiftPM 的发布产物组装本地 macOS 应用，不会启动客户端或读取账号。
set -euo pipefail
cd "${0:A:h}"

usage() {
  print '用法  ./build.sh [--with-local-tools] [输出路径.app]'
  print '默认生成 dist/Orbit.app，仅显式指定 --with-local-tools 时才复制本机官方 CLI。'
}

with_tools=0
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --with-local-tools) with_tools=1; shift ;;
esac
if (( $# > 1 )) || [[ "${1:-}" == -* ]]; then
  usage >&2
  exit 2
fi
output="${1:-dist/Orbit.app}"
if [[ "$output" != *.app || -L "$output" ]]; then
  print -u2 '请指定以 .app 结尾的路径，不支持符号链接。'
  exit 2
fi
if [[ -e "$output" ]]; then
  bundle_id=$(plutil -extract CFBundleIdentifier raw -o - "$output/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$bundle_id" != local.orbit.native ]]; then
    print -u2 '目标已存在且无法确认为 Orbit，请选择其他路径。'
    exit 2
  fi
fi

# 这两个文件只供本机开发使用，公开的源码构建不需要 Tools 目录。
claude_dir=Tools/node_modules/@anthropic-ai/claude-code-darwin-arm64
if (( with_tools )) && [[ ! -x Tools/agy || ! -x "$claude_dir/claude" || ! -f "$claude_dir/LICENSE.md" ]]; then
  print -u2 '本机 Tools 目录不完整。可省略 --with-local-tools，使用系统已安装的官方 CLI。'
  exit 2
fi

swift build --disable-automatic-resolution -c release --product Orbit
bin=$(swift build -c release --show-bin-path)
mkdir -p "${output:h}"
work=$(mktemp -d "${output:h}/.orbit-build.XXXXXXXX")
# 中断时若旧应用仍在暂存区，优先保留它以便恢复。
cleanup() {
  if [[ -e "$work/previous.app" ]]; then
    print -u2 "原应用保留在 $work/previous.app"
  else
    rm -rf -- "$work"
  fi
}
trap cleanup EXIT
app="$work/Orbit.app"
bundle="$app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources/Licenses"
cp "$bin/Orbit" "$bundle/MacOS/"
cp Resources/Info.plist "$bundle/"
cp LICENSE "$bundle/Resources/"
cp Licenses/*.txt "$bundle/Resources/Licenses/"
if (( with_tools )); then
  mkdir -p "$bundle/Helpers"
  cp Tools/agy "$claude_dir/claude" "$bundle/Helpers/"
  cp "$claude_dir/LICENSE.md" "$bundle/Resources/Licenses/Claude-CLI-LICENSE.md"
fi
plutil -lint "$bundle/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

# 先完成签名核验再替换输出。只清理已识别的旧构建，不触及账号库。
if [[ -e "$output" ]]; then
  mv "$output" "$work/previous.app"
fi
if ! mv "$app" "$output"; then
  if [[ -e "$work/previous.app" && ! -e "$output" ]]; then
    mv "$work/previous.app" "$output"
  fi
  exit 1
fi
if [[ -e "$work/previous.app" ]]; then
  rm -rf -- "$work/previous.app"
fi
print "已构建并验证 $output"
