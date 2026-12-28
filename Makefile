SWIFT_FILES := Package.swift Sources Tests Migration

.PHONY: help build test lint format importer check

help:
	@printf '%s\n' \
	  'make build     构建并验证 dist/Orbit.app' \
	  'make test      运行离线回归，不使用真实登录' \
	  'make lint      检查 Swift 样式、脚本语法和 Info.plist' \
	  'make format    统一 Swift 源码格式' \
	  'make importer  构建可选的 Codex Switcher 迁移工具' \
	  'make check     完成上述只读检查、回归测试和发布构建'

build:
	./build.sh

test:
	./test.sh

lint:
	xcrun swift-format lint --strict --recursive $(SWIFT_FILES)
	zsh -n build.sh
	zsh -n test.sh
	zsh -n Migration/compile.sh
	plutil -lint Resources/Info.plist

format:
	xcrun swift-format format --in-place --recursive $(SWIFT_FILES)

importer:
	@importer=$$(./Migration/compile.sh) && "$$importer" --help

check: lint test build importer
