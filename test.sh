#!/bin/zsh
# 在只有 Apple Command Line Tools 的机器上也能运行，无需 XCTest。
set -euo pipefail
cd "${0:A:h}"
exec swift run --disable-automatic-resolution -c debug orbit-checks "$@"
