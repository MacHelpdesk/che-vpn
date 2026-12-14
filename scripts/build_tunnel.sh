#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=$1
case "$(uname -m)" in
    arm64) prefix=/opt/homebrew ;;
    x86_64) prefix=/usr/local ;;
    *) echo "不支援這個處理器。" >&2; exit 1 ;;
esac
test -f "$prefix/opt/openconnect/include/openconnect.h" || {
    echo "請先安裝 OpenConnect。" >&2
    exit 1
}
xcrun clang -std=c11 -D_DARWIN_C_SOURCE -Wall -Wextra -Werror -O2 -fstack-protector-strong \
    -I Sources/LocalChannel/include -I "$prefix/opt/openconnect/include" \
    -DVPNC_SCRIPT="\"$prefix/etc/vpnc/vpnc-script\"" \
    Native/Tunnel.c Sources/LocalChannel/channel.c -L "$prefix/opt/openconnect/lib" -lopenconnect -o "$out"
