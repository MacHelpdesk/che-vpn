SHELL := /bin/sh
.PHONY: build test install

build:
	swift build -c release
	/usr/bin/python3 scripts/package.py

test:
	# The tests of the plugin start many programs. Some of the others measure time.
	swift test --skip PluginTests
	swift test --filter PluginTests
	/usr/bin/python3 scripts/test_native.py
	/usr/bin/python3 scripts/test_mcp.py .build/debug/che-vpn
	/usr/bin/python3 scripts/test_flow.py .build/debug/che-vpn

install:
	swift build -c release
	/usr/bin/python3 scripts/package.py --install
