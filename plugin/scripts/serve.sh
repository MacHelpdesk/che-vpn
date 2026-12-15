#!/bin/bash -p
# Starts Che VPN as an MCP server for Claude Code. Installs the release that belongs to this plugin first when
# the installed version is missing or older.
#
# Standard output belongs to the MCP protocol: every message goes to standard error.
# What is installed here is later run with administrator rights, so nothing that fails a check is kept or
# started, and an older installed version is never used instead.
# There is no switch to skip a check. The tests load this file and replace single functions.
#
# Runs with -p: bash then takes no functions and no start file from the environment. Either could stand in for
# codesign, and a script cannot undo a start file that has been read before its first line.
set -uo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
# Personal defaults of the tools used below. They could change what a check sees.
unset GREP_OPTIONS GREP_COLOR UNZIP UNZIPOPT ZIPINFO ZIPINFOOPT CDPATH

REPO="PsychQuant/che-vpn"
TEAM="6W377FS7BS"
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Without doubled slashes, as make install writes the path into its links. Empty when there is no home directory.
PERSON="$(cd "${HOME:-/nonexistent}" 2>/dev/null && pwd)"
PERSON="/${PERSON#"${PERSON%%[!/]*}"}"
BASE="$PERSON/.local/libexec"
ACTIVE="$BASE/che-vpn"
CLI="$PERSON/.local/bin/che-vpn"
DIGITS='[0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
WORK=""
DOWNLOAD=""
HOLDER=""

say() { printf 'che-vpn: %s\n' "$1" >&2; }
fail() {
    say "$1"
    say "沒有啟動任何版本。手動安裝的方式見 https://github.com/$REPO#安裝與第一次使用"
    exit 1
}
cleanup() {
    [ -z "$DOWNLOAD" ] || kill "$DOWNLOAD" 2>/dev/null
    if [ -n "$HOLDER" ]; then
        kill "$HOLDER" 2>/dev/null
        wait "$HOLDER" 2>/dev/null
    fi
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
    out="$("$1" --version 2>/dev/null </dev/null 4>&-)" || return 0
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
    # Always runs as a process of its own. exec: the signal that ends it then reaches curl itself.
    # -q comes first: the settings file of the person is not read.
    exec curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --max-time 300 \
        --output "$2" "https://github.com/$REPO/releases/download/v$1/che-vpn-$1-macos.zip" >&2
}

# Only the two expected items, and nothing that points elsewhere. The permissions are set here: those in the archive
# are not covered by any signature, and one of these programs is later run with administrator rights.
unpack() { # file directory
    local names others programs
    programs="$2/Che VPN.app/Contents/MacOS"
    names="$(zipinfo -1 "$1" 2>/dev/null)" || return 1
    if grep -qE '^/|(^|/)\.\.(/|$)' <<<"$names"; then return 1; fi
    if grep -qvE '^(che-vpn|Che VPN\.app/.*)$' <<<"$names"; then return 1; fi
    # -N: no access rules either, which a new file can take over from the directory above it.
    unzip -q "$1" -d "$2" >&2 && chmod -R u+rwX "$2" && chmod -R -N "$2" || return 1
    others="$(find "$2" ! -type f ! -type d)" && [ -z "$others" ] || return 1
    [ -f "$2/che-vpn" ] && [ -f "$programs/che-vpn-login" ] && [ -f "$programs/che-vpn-tunnel" ] || return 1
    find "$2" -type d -exec chmod 755 {} + && find "$2" -type f -exec chmod 644 {} + &&
        chmod 755 "$2/che-vpn" "$programs/che-vpn-login" "$programs/che-vpn-tunnel"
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

# True when no access rule (ACL) of the item, or of anything in it, lets someone else change it. Rules that deny are
# fine: every home directory has one.
no_rule_lets_others_write() { # path [find option...]
    local path="$1" rules
    shift
    rules="$(find -H "$path" "$@" -acl -exec ls -lde {} +)" || return 1
    ! grep -E '^ +[0-9]+: .* allow .*(write|append|add_|delete|chown)' <<<"$rules" |
        grep -qv "^ *[0-9]*: user:$(id -un) "
}
# True when nobody else owns or can write the item, or anything in it. A link is followed for the item itself.
private_to_person() { # path [find option...]
    local path="$1" others
    shift
    others="$(find -H "$path" "$@" \( ! -user "$(id -u)" -o -perm +022 \))" && [ -z "$others" ] &&
        no_rule_lets_others_write "$path" "$@"
}
# True when nobody else can exchange the directory for another one: each directory above it, as it really lies on
# the disk, belongs to the person or the system, and others cannot write it or, as in /tmp, only their own items.
way_is_safe() { # directory
    local place found
    place="$(cd "$1" 2>/dev/null && pwd -P)" || return 1
    while [ "$place" != / ]; do
        place="$(dirname "$place")"
        found="$(find "$place" -maxdepth 0 \( \( ! -user "$(id -u)" ! -user 0 \) -o \( -perm +022 ! -perm -1000 \) \))" &&
            [ -z "$found" ] && no_rule_lets_others_write "$place" -maxdepth 0 || return 1
    done
}

# Everything a directory has to pass before it is used. Nothing in it is run before it is known that nobody else can
# change it and that the publisher signed it. Both parts have to be the version asked for: an older part can carry a
# good signature too.
accept() { # directory version
    [ -d "$1" ] && [ ! -L "$1" ] || { say "安裝目錄是連結。"; return 1; }
    private_to_person "$1" || { say "其他帳號可以改寫裡面的檔案。"; return 1; }
    verify "$1" || { say "沒有通過簽章或公證檢查。"; return 1; }
    [ "$(program_version "$1/che-vpn")" = "$2" ] && [ "$(application_version "$1")" = "$2" ] || {
        say "內容不是 $2 版。"
        return 1
    }
}

# The two links of an installation. Each may be missing; anything else in its place belongs to someone else.
links_are_ours() {
    if [ -L "$ACTIVE" ]; then
        # shellcheck disable=SC2053
        [[ "$(readlink "$ACTIVE")" == "$BASE"/che-vpn-build-$DIGITS$DIGITS$DIGITS$DIGITS ]]
    else
        [ ! -e "$ACTIVE" ]
    fi || fail "$ACTIVE 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
    if [ -L "$CLI" ]; then [ "$(readlink "$CLI")" = "$ACTIVE/che-vpn" ]; else [ ! -e "$CLI" ]; fi ||
        fail "$CLI 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
}
# Nothing on the way to the installed program, and nothing beside it, can be changed by another account. Asked before
# the program is run for the first time, be it only for its version. A signature is not asked for here: a program that
# its user built with make install has none of the publisher.
installation_is_private() {
    local item
    for item in "$PERSON/.local" "$BASE" "$(dirname "$CLI")"; do
        [ ! -e "$item" ] || { private_to_person "$item" -maxdepth 0 && way_is_safe "$item"; } ||
            fail "其他帳號可以改寫 $item，沒有使用裡面的程式。"
    done
    [ -L "$ACTIVE" ] && [ -e "$ACTIVE" ] || return 0
    item="$(readlink "$ACTIVE")"
    [ ! -L "$item" ] && private_to_person "$item" || fail "其他帳號可以改寫 $item，沒有使用裡面的程式。"
}
link() { # target link
    rm -f "$WORK/link"
    ln -s "$1" "$WORK/link" && mv -fh "$WORK/link" "$2"
}

# One launcher at a time changes the installation. The lock belongs to a process that ends when this launcher does,
# however it ends, because it reads from a pipe that only this launcher keeps open. The pipe is opened here and not by
# that process: should this launcher be gone by the time it gets the lock, it finds the end of the pipe at once.
lock() {
    local tries
    mkfifo "$WORK/hold" && exec 4<>"$WORK/hold" || return 1
    lockf -s -k -t 60 "$BASE/.che-vpn-install.lock" /bin/sh -c ': >"$0/held"; exec cat >/dev/null' "$WORK" \
        <"$WORK/hold" 3>&- 4>&- &
    HOLDER=$!
    for ((tries = 0; tries < 700; tries++)); do
        [ ! -e "$WORK/held" ] || return 0
        kill -0 "$HOLDER" 2>/dev/null || break
        sleep 0.1
    done
    return 1
}

# Makes the directory the active version. The link of the command comes first: it leads through the other link, so
# that replacing that one link is the moment at which everything changes.
publish() { # directory
    local made=""
    if [ ! -L "$CLI" ]; then
        link "$ACTIVE/che-vpn" "$CLI" || return 1
        made=yes
    fi
    [ -z "$1" ] || link "$1" "$ACTIVE" || {
        [ -z "$made" ] || rm -f "$CLI"
        return 1
    }
}

install_release() { # version
    local archive digest destination="" present
    umask 022
    mkdir -p "$BASE" "$(dirname "$CLI")" || fail "無法建立安裝目錄。"
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM PIPE
    remove_leftovers
    WORK="$(mktemp -d "$BASE/.che-vpn-download.$$.XXXXXX")" || fail "無法建立暫存目錄。"
    present="$(program_version "$ACTIVE/che-vpn")"
    if [ -z "$present" ] || older "$present" "$1"; then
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
    fi

    lock || fail "另一個啟動程式正在安裝，等不到它完成。"
    links_are_ours
    installation_is_private
    # Another launcher may have installed this version or a newer one meanwhile. That one stays.
    present="$(program_version "$ACTIVE/che-vpn")"
    if [ -n "$present" ] && ! older "$present" "$1"; then
        publish "" || fail "無法更新連結。"
        return
    fi
    [ -n "$destination" ] || fail "安裝的版本在這段時間改變了。請再試一次。"
    if [ ! -e "$destination" ] && [ ! -L "$destination" ]; then
        mv "$WORK/package" "$destination" || fail "無法放到安裝目錄。"
    fi
    accept "$destination" "$1" 4>&- || fail "$destination 已存在，而且不能使用。請移除後再試。"
    publish "$destination" || fail "無法更新連結，沒有改變使用中的版本。"
    say "已安裝 Che VPN $1。使用中的連線不受影響，下次連線才使用新版。"
}

main() {
    local wanted installed system mask
    # Standard output is kept for the server: anything a tool below should print goes to standard error.
    exec 3>&1 1>&2
    [ "$PERSON" != / ] || fail "沒有設定家目錄。"
    [ "$(user_id)" != 0 ] || fail "請不要以系統管理員身分執行。"
    system="$(system_version 2>/dev/null)"
    [[ "$system" =~ ^([0-9]+)(\.|$) ]] && ((BASH_REMATCH[1] >= 14)) || fail "需要 macOS 14 以上。"
    wanted="$(wanted_version)"
    [[ "$wanted" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "讀不到 plugin 的版本。"
    links_are_ours
    installation_is_private
    installed="$(program_version "$CLI")"
    if [ -z "$installed" ] || older "$installed" "$wanted"; then
        mask="$(umask)"
        install_release "$wanted"
        umask "$mask"
        exec 4>&-
        cleanup
        trap - EXIT HUP INT TERM PIPE
        installed="$(program_version "$CLI")"
        [ -n "$installed" ] && ! older "$installed" "$wanted" || fail "安裝後的程式無法執行。"
    fi
    exec "$CLI" serve 1>&3 3>&-
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main; fi
