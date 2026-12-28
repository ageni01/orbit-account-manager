#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
swift build --disable-automatic-resolution -c release --product orbit-import >&2
print -r -- "$(swift build -c release --show-bin-path)/orbit-import"
