#!/bin/bash
# Starts Che VPN as an MCP server for Claude Code. Installs the release that belongs to this plugin first when
# the installed version is missing or older.
#
# Standard output belongs to the MCP protocol: every message goes to standard error.
# What is installed here is later run with administrator rights, so nothing that fails a check is kept or
# started, and an older installed version is never used instead.
# There is no switch to skip a check. The tests load this file and replace single functions.
set -uo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
# Personal defaults of the tools used below. They could change what a check sees.
unset GREP_OPTIONS GREP_COLOR UNZIP UNZIPOPT ZIPINFO ZIPINFOOPT BASH_ENV ENV CDPATH

REPO="PsychQuant/che-vpn"
TEAM="6W377FS7BS"
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${HOME:-}/.local/libexec"
ACTIVE="$BASE/che-vpn"
CLI="${HOME:-}/.local/bin/che-vpn"
DIGITS='[0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
WORK=""
DOWNLOAD=""

say() { printf 'che-vpn: %s\n' "$1" >&2; }
fail() {
    say "$1"
    say "沒有啟動任何版本。手動安裝的方式見 https://github.com/$REPO#安裝與第一次使用"
    exit 1
}
cleanup() {
    [ -z "$DOWNLOAD" ] || kill "$DOWNLOAD" 2>/dev/null
    [ -z "$WORK" ] || rm -rf "$WORK"
}
# Left by a launcher that was killed and could not clean up. Its process number is in the name.
remove_leftovers() {
    local directory owner
    for directory in "$BASE"/.che-vpn-download.*; do
        owner="${directory##*/.che-vpn-download.}"
        owner="${owner%%.*}"
        [[ "$owner" =~ ^[0-9]+$ ]] && [ -d "$directory" ] && [ ! -L "$directory" ] || continue
        kill -0 "$owner" 2>/dev/null || rm -rf "$directory"
    done
}

system_version() { sw_vers -productVersion; }
user_id() { id -u; }

wanted_version() { plutil -extract version raw -o - "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null; }

# The version of the program at the path, or nothing when it cannot be read.
program_version() {
    local out
    [ -x "$1" ] && [ ! -d "$1" ] || return 0
    out="$("$1" --version 2>/dev/null </dev/null)" || return 0
    if [[ "$out" =~ ^che-vpn\ ([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then printf '%s' "${BASH_REMATCH[1]}"; fi
}

# True when the first version is lower than the second.
older() {
    local a b i
    IFS=. read -r -a a <<<"$1"
    IFS=. read -r -a b <<<"$2"
    for i in 0 1 2; do
        if ((10#${a[i]} < 10#${b[i]})); then return 0; fi
        if ((10#${a[i]} > 10#${b[i]})); then return 1; fi
    done
    return 1
}

download() { # version file
    # -q comes first: the settings file of the person is not read.
    curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --max-time 300 \
        --output "$2" "https://github.com/$REPO/releases/download/v$1/che-vpn-$1-macos.zip" >&2
}

# Only the two expected items, and nothing that points elsewhere. The permissions are set here: those in the archive
# are not covered by any signature, and one of these programs is later run with administrator rights.
unpack() { # file directory
    local names
    names="$(zipinfo -1 "$1" 2>/dev/null)" || return 1
    if grep -qE '^/|(^|/)\.\.(/|$)' <<<"$names"; then return 1; fi
    if grep -qvE '^(che-vpn|Che VPN\.app/.*)$' <<<"$names"; then return 1; fi
    unzip -q "$1" -d "$2" >&2 || return 1
    [ -z "$(find "$2" ! -type f ! -type d)" ] || return 1
    chmod -R u=rwX,go=rX "$2" || return 1
    [ -f "$2/che-vpn" ] && [ -f "$2/Che VPN.app/Contents/MacOS/che-vpn-login" ] &&
        [ -f "$2/Che VPN.app/Contents/MacOS/che-vpn-tunnel" ]
}

requirement() { # identifier
    printf '%s' "=anchor apple generic and identifier \"$1\"" \
        " and certificate 1[field.1.2.840.113635.100.6.2.6] exists" \
        " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists" \
        " and certificate leaf[subject.OU] = \"$TEAM\""
}
signed_as() { # path identifier
    codesign --verify --strict --deep -R "$(requirement "$2")" "$1" >&2
}
notarized() { codesign --verify --strict --check-notarization -R '=notarized' "$1" >&2; }

# The three programs carry the Developer ID signature of the publisher, each under its own name, and are notarized.
verify() { # directory
    local app="$1/Che VPN.app"
    signed_as "$1/che-vpn" org.psychquant.che-vpn.cli && signed_as "$app" org.psychquant.che-vpn.login &&
        signed_as "$app/Contents/MacOS/che-vpn-tunnel" org.psychquant.che-vpn.tunnel &&
        notarized "$1/che-vpn" && notarized "$app"
}

application_version() { # directory
    plutil -extract CFBundleShortVersionString raw -o - "$1/Che VPN.app/Contents/Info.plist" 2>/dev/null
}

# Everything a directory has to pass before it is used: signatures first, then that both parts are the version asked
# for (an older part can carry a good signature too), and that nobody else can change it.
accept() { # directory version
    [ -d "$1" ] && [ ! -L "$1" ] || { say "安裝目錄是連結。"; return 1; }
    verify "$1" || { say "沒有通過簽章或公證檢查。"; return 1; }
    [ "$(program_version "$1/che-vpn")" = "$2" ] && [ "$(application_version "$1")" = "$2" ] || {
        say "內容不是 $2 版。"
        return 1
    }
    [ -z "$(find "$1" \( ! -user "$(id -u)" -o -perm +022 \))" ] || { say "其他帳號可以改寫裡面的檔案。"; return 1; }
}

# A link made by an installation of Che VPN, or nothing at all. Anything else belongs to someone else.
replaceable() { # link pattern
    if [ -L "$1" ]; then
        # shellcheck disable=SC2053
        [[ "$(readlink "$1")" == $2 ]]
    else
        [ ! -e "$1" ]
    fi
}
link() { # target link
    local pending
    pending="$WORK/link"
    ln -s "$1" "$pending" && mv -fh "$pending" "$2" || {
        rm -f "$pending"
        return 1
    }
}

install_release() { # version
    local archive digest destination present
    replaceable "$ACTIVE" "$BASE/che-vpn-build-$DIGITS$DIGITS$DIGITS$DIGITS" ||
        fail "$ACTIVE 不是 Che VPN 建立的連結，沒有覆寫。"
    replaceable "$CLI" "$ACTIVE/che-vpn" || fail "$CLI 不是 Che VPN 建立的連結，沒有覆寫。"
    mkdir -p "$BASE" "$(dirname "$CLI")" || fail "無法建立安裝目錄。"
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM PIPE
    remove_leftovers
    WORK="$(mktemp -d "$BASE/.che-vpn-download.$$.XXXXXX")" || fail "無法建立暫存目錄。"
    archive="$WORK/release.zip"
    say "正在下載 Che VPN $1…"
    # In the background, so that a signal ends the wait at once and not when the download is over.
    # It does not keep the output for the server open, should this launcher be killed.
    download "$1" "$archive" 3>&- &
    DOWNLOAD=$!
    wait "$DOWNLOAD" || fail "下載 Che VPN $1 失敗。請確認網路，以及這個版本已經發布。"
    DOWNLOAD=""
    mkdir "$WORK/package" && unpack "$archive" "$WORK/package" || fail "下載的檔案內容不符，已刪除。"
    accept "$WORK/package" "$1" || fail "下載的檔案不能使用，已刪除。"
    digest="$(shasum -a 256 "$archive" | cut -c1-16)"
    [[ "$digest" =~ ^[0-9a-f]{16}$ ]] || fail "無法計算檔案的摘要。"
    destination="$BASE/che-vpn-build-$digest"
    if [ ! -e "$destination" ] && [ ! -L "$destination" ]; then
        mv "$WORK/package" "$destination" || fail "無法放到安裝目錄。"
        # Another launcher was faster with the same release: mv then put this copy inside its directory.
        [ ! -e "$destination/package" ] || rm -rf "$destination/package"
    fi
    accept "$destination" "$1" || fail "$destination 已存在，而且不能使用。請移除後再試。"
    # Another launcher may have installed a newer version meanwhile. It stays.
    present="$(program_version "$CLI")"
    if [ -z "$present" ] || older "$present" "$1"; then
        link "$destination" "$ACTIVE" && link "$ACTIVE/che-vpn" "$CLI" || fail "無法更新連結。"
        say "已安裝 Che VPN $1。使用中的連線不受影響，下次連線才使用新版。"
    fi
}

main() {
    local wanted installed system
    # Standard output is kept for the server: anything a tool below should print goes to standard error.
    exec 3>&1 1>&2
    [ -n "${HOME:-}" ] || fail "沒有設定家目錄。"
    [ "$(user_id)" != 0 ] || fail "請不要以系統管理員身分執行。"
    system="$(system_version 2>/dev/null)"
    [[ "$system" =~ ^([0-9]+)(\.|$) ]] && ((BASH_REMATCH[1] >= 14)) || fail "需要 macOS 14 以上。"
    wanted="$(wanted_version)"
    [[ "$wanted" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "讀不到 plugin 的版本。"
    installed="$(program_version "$CLI")"
    if [ -z "$installed" ] || older "$installed" "$wanted"; then
        install_release "$wanted"
        cleanup
        trap - EXIT HUP INT TERM PIPE
        installed="$(program_version "$CLI")"
        [ -n "$installed" ] && ! older "$installed" "$wanted" || fail "安裝後的程式無法執行。"
    fi
    exec "$CLI" serve 1>&3 3>&-
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main; fi
