SHELL := /bin/sh
.PHONY: build test install release-sign release-notarize release-finish release-signed
# The steps of a release follow each other, also with make -j.
.NOTPARALLEL:
# The programs of a release run on both kinds of Mac.
UNIVERSAL := swift build -c release --arch arm64 --arch x86_64
# The fourth program is written in Go. It goes beside the others.
ENGINE := /bin/bash scripts/build-engine.sh

build:
	swift build -c release
	$(ENGINE) .build/release
	.build/release/che-vpn-package stage

test:
	# The tests of the plugin start many programs. Some of the others measure time: one after another, because on a
	# computer with few cores they would measure how long they waited for each other.
	$(ENGINE) "$$(swift build --show-bin-path)"
	cd wireguard && GOMODCACHE="$(CURDIR)/.build/go/pkg/mod" GOFLAGS=-modcacherw go test ./...
	swift test --no-parallel --skip PluginTests
	swift test --filter PluginTests

# Only a build that is signed with DEVELOPER_ID can connect: see below for what that is.
install:
	swift build -c release
	$(ENGINE) .build/release
	program="$$(.build/release/che-vpn-package stage $${DEVELOPER_ID:+--identity "$$DEVELOPER_ID"})" && "$$program" install
	@test -n "$$DEVELOPER_ID" || echo "這個版本沒有開發者簽章，不能建立 VPN 通道。要連線時，用 make install DEVELOPER_ID=<憑證> 重新安裝。" >&2

# A release, in three steps. All of them ask Apple for something: a time stamp, the notarization, the ticket. Only the
# second one uploads the programs.
#   DEVELOPER_ID    the Developer ID Application identity of the publisher, as codesign takes it
#   NOTARY_PROFILE  the name of the notarytool profile in the keychain
# Handed on in the environment, not written into the text of the commands: the shell would read quotes in them. And as
# they were given: make itself would read a "$" in them.
override DEVELOPER_ID := $(value DEVELOPER_ID)
override NOTARY_PROFILE := $(value NOTARY_PROFILE)
export DEVELOPER_ID
export NOTARY_PROFILE
release-sign:
	@test -n "$$DEVELOPER_ID" || { echo "請設定 DEVELOPER_ID（Developer ID Application 憑證）。" >&2; exit 1; }
	$(UNIVERSAL)
	$(ENGINE) "$$($(UNIVERSAL) --show-bin-path)" arm64 x86_64
	"$$($(UNIVERSAL) --show-bin-path)/che-vpn-package" release-sign --identity "$$DEVELOPER_ID" \
		--products "$$($(UNIVERSAL) --show-bin-path)"

release-notarize:
	@test -n "$$NOTARY_PROFILE" || { echo "請設定 NOTARY_PROFILE（鑰匙圈裡的公證設定名稱）。" >&2; exit 1; }
	"$$($(UNIVERSAL) --show-bin-path)/che-vpn-package" release-notarize --profile "$$NOTARY_PROFILE"

release-finish:
	"$$($(UNIVERSAL) --show-bin-path)/che-vpn-package" release-finish

release-signed: release-sign release-notarize release-finish
