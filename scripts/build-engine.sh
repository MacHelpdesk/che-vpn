#!/bin/bash
# Builds che-vpn-wireguard, the program that carries the traffic of an outward connection, beside the other programs:
#   build-engine.sh <directory> [arm64] [x86_64]
# For this kind of Mac when none is named. Needs Go. The modules are those of wireguard/go.sum, kept in .build.
set -euo pipefail
cd "$(dirname "$0")/.."
output="$1"
shift
command -v go >/dev/null || { echo "建置 che-vpn-wireguard 需要 Go（brew install go）。" >&2; exit 1; }
version="$(sed -nE 's/^package let cheVPNVersion = "([0-9]+\.[0-9]+\.[0-9]+)"$/\1/p' Sources/Version/Version.swift)"
[ -n "$version" ] || { echo "Sources/Version/Version.swift 沒有版本。" >&2; exit 1; }
# None of the person's own settings for Go, and no C: the program links nothing but the system.
export GOENV=off GOWORK=off GOTOOLCHAIN=local GOFLAGS="-mod=readonly -modcacherw" CGO_ENABLED=0 GOOS=darwin
export GOMODCACHE="$PWD/.build/go/pkg/mod"
mkdir -p "$output" .build/go
work="$(mktemp -d .build/go/build.XXXXXX)"
trap 'rm -rf "$work"' EXIT
# All of them, also one that only another system needs: the notices hold their licences.
(cd wireguard && go mod download)
[ $# -gt 0 ] || set -- "$(uname -m)"
parts=()
for kind in "$@"; do
    case "$kind" in
        arm64) export GOARCH=arm64 ;;
        x86_64) export GOARCH=amd64 ;;
        *) echo "不認得的架構 ${kind}。" >&2; exit 1 ;;
    esac
    (cd wireguard && go build -trimpath -ldflags "-s -w -X main.version=$version" -o "../$work/$kind" .)
    parts+=("$work/$kind")
done
# A new file each time: packaging compares its date with the sources.
/usr/bin/lipo -create "${parts[@]}" -output "$work/che-vpn-wireguard"
mv -f "$work/che-vpn-wireguard" "$output/che-vpn-wireguard"
