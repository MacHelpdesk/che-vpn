#!/bin/bash -p
# Starts Che VPN as an MCP server for Claude Code. Installs the release that belongs to this plugin first when
# the installed version is missing or older.
#
# Standard input and output belong to the MCP protocol: every message goes to standard error, and no tool reads.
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
unset GREP_OPTIONS GREP_COLOR UNZIP UNZIPOPT ZIPINFO ZIPINFOOPT CDPATH PERL5OPT PERL5LIB PERLLIB PERL5DB

REPO="MacHelpdesk/che-vpn"
TEAM="6W377FS7BS"
PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The home directory as make install writes it into its links. It drops empty and "." parts of a path and keeps
# "..", and a name may end with a line break, which $(...) would drop: so neither cd nor pwd. "/" when there is none.
home_path() { # path
    local rest="$1" name out=""
    case "$rest" in /*) ;; *) return 1 ;; esac
    while [ -n "$rest" ]; do
        rest="${rest#/}"
        name="${rest%%/*}"
        if [ "$name" = "$rest" ]; then rest=""; else rest="/${rest#*/}"; fi
        case "$name" in '' | .) ;; *) out="$out/$name" ;; esac
    done
    printf '%sx' "${out:-/}"
}
PERSON="$(home_path "${HOME:-}")" && PERSON="${PERSON%x}" || PERSON=/
BASE="$PERSON/.local/libexec"
ACTIVE="$BASE/che-vpn"
CLI="$PERSON/.local/bin/che-vpn"
DIGITS='[0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
# The number of the person's account. Asked for once, so that one place can see whether the answer is one.
ME="$(id -u)" && [[ "$ME" =~ ^[0-9]+$ ]] || ME=""
WORK=""
DOWNLOAD=""
HOLDER=""
SEEN=()
REAL=""
TARGET=""
MOVED=""
MADE=""
WANTED=""

say() { printf 'che-vpn: %s\n' "$1" >&2; }
# From here on nothing but the end: whoever stops a program often sends two signals, and one that comes while bash ends
# would end it before cleanup began.
no_signals() { trap '' HUP INT TERM PIPE; }
fail() {
    no_signals
    say "$1"
    say "沒有啟動任何版本。也可以手動安裝，但要先有 Swift 工具鏈與 Xcode 命令列工具，見 https://github.com/$REPO#安裝與第一次使用"
    exit 1
}
# True when the version that this launcher wanted is in its place and the active one. Asked of the disk, not of a note
# that the launcher makes for itself: a signal can come between a change and the note about it.
in_use() { [ -n "$WANTED" ] && [ -d "$WANTED" ] && linked "$ACTIVE" && [ "$TARGET" = "$WANTED" ]; }
cleanup() {
    # A signal can come before the number of the download is known. It is then the only job there is.
    [ "$DOWNLOAD" != unknown ] || DOWNLOAD="$(jobs -p)"
    [ -z "$DOWNLOAD" ] || kill "$DOWNLOAD" 2>/dev/null
    if ! in_use; then
        # Put in place by this launcher and not in use: the link after that failed. Before the lock is given up.
        # Out of its place in one step: a part of it that stayed would stop the next start.
        [ -z "$MOVED" ] || mv "$MOVED" "$WORK/failed" 2>/dev/null || rm -rf "$MOVED"
        # The link of the command that this launcher made, for a version that did not become active.
        # With mv as well: the lock waits for it, should this launcher be killed meanwhile.
        if [ -n "$MADE" ] && linked "$CLI" && [ "$TARGET" = "$ACTIVE/che-vpn" ]; then
            mv "$CLI" "$WORK/command" 2>/dev/null || rm -f "$CLI"
        fi
    fi
    [ "$HOLDER" != unknown ] || HOLDER="$(jobs -p)"
    if [ -n "$HOLDER" ]; then
        kill "$HOLDER" 2>/dev/null
        wait "$HOLDER" 2>/dev/null
    fi
    # Also ends what holds the lock for the case that it is not gone yet.
    [ -z "$WORK" ] || rm -rf "$WORK"
    DOWNLOAD="" MOVED="" MADE="" WANTED="" HOLDER="" WORK=""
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
user_id() { printf '%s' "$ME"; }

wanted_version() { plutil -extract version raw -o - "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null; }

# The version of the program at the path, or nothing when it cannot be read.
program_version() {
    local out
    [ -x "$1" ] && [ ! -d "$1" ] || return 0
    out="$("$1" --version 2>/dev/null </dev/null 3>&- 5<&-)" || return 0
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

# What a link holds, in TARGET. $(...) alone drops line breaks at the end, and the system does not: the path that is
# checked would then not be the one that is used.
read_link() { # link
    TARGET="$(readlink -n "$1" && printf x)" && TARGET="${TARGET%x}" && [ -n "$TARGET" ]
}

# True when no line of the names matches: grep then prints 0 and ends with 1. As bytes: with a language set, grep does
# not see a name that is not valid text. Both are asked for: a grep that cannot run prints no 0, and one that fails
# after it printed its count has not looked at everything.
no_name() { # grep options pattern names
    local count status
    count="$(LC_ALL=C grep "$1" "$2" <<<"$3")"
    status=$?
    [ "$count" = 0 ] && [ "$status" -eq 1 ]
}

# Only the two expected items, and nothing that points elsewhere. The permissions are set here: those in the archive
# are not covered by any signature, and one of these programs is later run with administrator rights.
unpack() { # file directory
    local names others programs twice
    programs="$2/Che VPN.app/Contents/MacOS"
    names="$(zipinfo -1 "$1" 2>/dev/null)" || return 1
    no_name -cE '^/|(^|/)\.\.?(/|$)' "$names" || return 1
    # Only the letters of the names of the release: two names that differ elsewhere could be one name on the disk.
    no_name -cvE '^(che-vpn|Che VPN\.app(/[A-Za-z0-9._+-][A-Za-z0-9 ._+-]*)*/?)$' "$names" || return 1
    # One name for two items: unzip would ask which to keep. The disk may not tell capital letters from small ones.
    twice="$(LC_ALL=C sed 's#/$##' <<<"$names" | LC_ALL=C sort -f | LC_ALL=C uniq -di)" && [ -z "$twice" ] || return 1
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
# fine: every home directory has one. The path must not be a link: ls does not show the rules of what it leads to.
no_rule_lets_others_write() { # path [find option...]
    local path="$1" rules found person
    shift
    person="$(id -un)" || return 1
    rules="$(find "$path" "$@" -acl -exec ls -lde {} +)" || return 1
    # All of it is read before anything is decided. Lines are like " 0: group:staff inherited allow write,append".
    found="$(awk -v person="user:$person" '
        /^ +[0-9]+: / && / allow / {
            who = $0; sub(/^ +[0-9]+: /, "", who)
            rights = who; sub(/ allow .*/, "", who); sub(/ inherited$/, "", who)
            sub(/.* allow /, "", rights)
            if (who != person && rights ~ /write|append|add_|delete|chown/) print
        }' <<<"$rules")" && [ -z "$found" ]
}
# True when the disk of the item keeps owners. Where they are ignored, everything seems to belong to whoever looks.
keeps_owners() { # path
    local device mounts
    # The name of the disk can have spaces, like "map auto_home". It ends where the four numbers begin.
    device="$(df -P "$1" | awk 'NR == 2 { sub(/( +[0-9]+)( +[0-9]+)( +[0-9]+)( +[0-9]+%) +\/.*$/, ""); print }')" && [ -n "$device" ] && mounts="$(mount)" || return 1
    awk -v start="$device on " '
        index($0, start) == 1 {
            found = 1
            kind = $0; sub(/^.* \(/, "", kind); sub(/[,)].*$/, "", kind)
            # Only these keep owners that this computer does not make up. On SMB, WebDAV, FAT or FUSE disks a
            # program or this computer chooses them, and others may be able to write.
            if ($0 ~ /[(,] *noowners[,)]/ || kind !~ /^(apfs|hfs|nfs|autofs)$/) ignored = 1
            # NFS from this computer itself is a program too: that is how FUSE-T works. A server is believed.
            if (kind == "nfs" && tolower(start) !~ /^[^:]+:/ || kind == "nfs" && tolower(start) ~ /^(localhost|127\.0\.0\.1|\[::1\]|fuse-t):/) ignored = 1
        }
        END { exit !(found && !ignored) }' <<<"$mounts"
}
# True when nobody else owns or can write the item, or anything in it, and no link leads out of it.
private_to_person() { # path [find option...]
    local path="$1" others disks
    shift
    [ ! -L "$path" ] && keeps_owners "$path" || return 1
    others="$(find "$path" "$@" \( ! -user "$ME" -o -perm +022 -o -type l \))" && [ -z "$others" ] &&
        no_rule_lets_others_write "$path" "$@" || return 1
    # All on the disk that was checked: another one mounted inside would not be.
    disks="$(find "$path" "$@" -exec stat -f %d {} +)" && [ -n "$disks" ] &&
        disks="$(LC_ALL=C sort -u <<<"$disks" | wc -l | tr -d ' ')" && [ "$disks" = 1 ]
}
# True when nobody else can exchange what is in the directory: it belongs to the person or the system, and others
# cannot write it or, as in /tmp, only their own items.
holds_its_items() { # directory
    local found seen
    for seen in ${SEEN[@]+"${SEEN[@]}"}; do [ "$seen" != "$1" ] || return 0; done
    found="$(find "$1" -maxdepth 0 \( \( ! -user "$ME" ! -user 0 \) -o \( -perm +022 ! -perm -1000 \) \))" &&
        [ -z "$found" ] && keeps_owners "$1" && no_rule_lets_others_write "$1" -maxdepth 0 && SEEN+=("$1")
}
# Walks the path from the root as the system does, through every link on it, and checks each directory that is passed:
# whoever can exchange one item on the way decides what is found at its end. Leaves the real path in REAL.
walk() { # absolute path
    local rest="$1" here="" name links=0 owner
    REAL=""
    while [ -n "$rest" ]; do
        rest="${rest#/}"
        name="${rest%%/*}"
        if [ "$name" = "$rest" ]; then rest=""; else rest="/${rest#*/}"; fi
        case "$name" in
            '' | .) continue ;;
            # The system goes up from where it went in: that directory has to be one that nobody else can exchange.
            ..)
                holds_its_items "${here:-/}" || return 1
                here="${here%/*}"
                continue
                ;;
        esac
        holds_its_items "${here:-/}" || return 1
        if [ -L "$here/$name" ]; then
            owner="$(stat -f %u "$here/$name")" && { [ "$owner" = "$ME" ] || [ "$owner" = 0 ]; } || return 1
            read_link "$here/$name" && ((++links <= 20)) || return 1
            rest="/$TARGET$rest"
            [ "${TARGET#/}" = "$TARGET" ] || here=""
        else
            [ -e "$here/$name" ] || return 1
            here="$here/$name"
        fi
    done
    REAL="${here:-/}"
}

# Everything a directory has to pass before it is used. Nothing in it is run before it is known that nobody else can
# change it and that the publisher signed it. Both parts have to be the version asked for: an older part can carry a
# good signature too.
accept() { # directory version
    local application
    SEEN=()
    [ -d "$1" ] && [ ! -L "$1" ] || { say "安裝目錄是連結，或不是目錄。"; return 1; }
    walk "$1" && private_to_person "$REAL" || { say "裡面有連結，或其他帳號可以改寫。"; return 1; }
    verify "$1" || { say "沒有通過簽章或公證檢查。"; return 1; }
    [ "$(program_version "$1/che-vpn")" = "$2" ] && application="$(application_version "$1")" &&
        [ "$application" = "$2" ] || {
        say "內容不是 $2 版。"
        return 1
    }
}

# The two links of an installation. Each may be missing; anything else in its place belongs to someone else.
links_are_ours() {
    if [ -L "$ACTIVE" ]; then
        # shellcheck disable=SC2053
        linked "$ACTIVE" && [[ "$TARGET" == "$BASE"/che-vpn-build-$DIGITS$DIGITS$DIGITS$DIGITS ]]
    else
        [ ! -e "$ACTIVE" ]
    fi || fail "$ACTIVE 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
    if [ -L "$CLI" ]; then linked "$CLI" && [ "$TARGET" = "$ACTIVE/che-vpn" ]; else [ ! -e "$CLI" ]; fi ||
        fail "$CLI 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
}
# As read_link, with one slash at the start: make install keeps two when the home directory was given with two.
linked() { # link
    read_link "$1" && case "$TARGET" in //*) TARGET="/${TARGET#"${TARGET%%[!/]*}"}" ;; esac
}
# Nothing on the way to the installed program, and nothing beside it, can be changed by another account. Asked before
# the program is run for the first time, be it only for its version. A signature is not asked for here: a program that
# its user built with make install has none of the publisher.
installation_is_private() {
    local item
    SEEN=()
    # The home directory first: the others may not exist yet, and are then made in it. So it is not enough that
    # others cannot exchange what is there, as in /tmp: they could make what is missing.
    walk "$PERSON" && private_to_person "$REAL" -maxdepth 0 || others_can_write "$PERSON"
    for item in "$PERSON/.local" "$BASE" "$(dirname "$CLI")"; do
        { [ ! -e "$item" ] && [ ! -L "$item" ]; } || { walk "$item" && private_to_person "$REAL" -maxdepth 0; } ||
            others_can_write "$item"
    done
    [ -L "$ACTIVE" ] && [ -e "$ACTIVE" ] || return 0
    read_link "$ACTIVE" || fail "無法讀取 ${ACTIVE}。"
    item="$TARGET"
    [ ! -L "$item" ] && walk "$item" && private_to_person "$REAL" || others_can_write "$item"
}
others_can_write() { # path
    if [ -L "$1" ] && [ ! -e "$1" ]; then fail "$1 是指向不存在位置的連結。請移除或修正它。"; fi
    say "其他帳號可以改寫 ${1} 或通往它的目錄，或裡面有連結或另一個磁碟，或所在的磁碟不記錄擁有者，所以沒有使用。"
    say "磁碟忽略擁有者時，請用 sudo diskutil enableOwnership 加上磁碟的位置；SMB、WebDAV、AFP、FAT、exFAT 與 FUSE 的磁碟（包括 FUSE-T 這類由本機程式以 NFS 提供的）不能使用。"
    fail "請用 chmod go-w（安裝的版本用 chmod -R go-w）拿掉群組與其他人的寫入權限，並移除 ls -le 列出的、允許別人寫入的規則。裡面有連結時請重新安裝。"
}
link() { # target link
    rm -f "$WORK/link"
    ln -s "$1" "$WORK/link" && mv -fh "$WORK/link" "$2"
}

# One launcher at a time changes the installation. The lock is held by a process that watches this launcher: it ends
# soon after the launcher does, however that ends, but not while an mv or ln of this account that was started with a
# name in the working directory runs: these two put things into place. Any other program cannot keep the lock, also when
# it hangs, belongs to someone else or only names that directory.
# It also ends when the working directory is gone, as the server keeps the process number of this launcher.
# bash -p: a function in the environment could stand in for kill or the test.
lock() {
    local tries status pattern
    pattern="$(printf '%s/' "$WORK" | LC_ALL=C sed 's/[][\.*^$()+?{}|]/\\&/g')" && [ -n "$pattern" ] || return 2
    # In a group of its own (-m): a signal for all programs in the group of this launcher, such as Ctrl-C, would else free
    # the lock before the launcher has put things back.
    HOLDER=unknown
    set -m
    lockf -s -k -t 60 "$BASE/.che-vpn-install.lock" /bin/bash -p -c \
        ': >"$0/held"
        while [ -e "$0/held" ] && kill -0 "$1"; do sleep 0.2; done 2>/dev/null
        # What the launcher started last may not have its name yet.
        sleep 1
        while pgrep -u "$3" -f -- "^(mv|ln) .*$2" >/dev/null; do sleep 0.2; done' \
        "$WORK" "$$" "$pattern" "$ME" 3>&- 5<&- &
    HOLDER=$!
    set +m
    for ((tries = 0; tries < 700; tries++)); do
        [ ! -e "$WORK/held" ] || return 0
        kill -0 "$HOLDER" 2>/dev/null || break
        sleep 0.1
    done
    # lockf ends with 75 when the time is up. Anything else: the lock could not be taken at all.
    wait "$HOLDER" 2>/dev/null
    status=$?
    HOLDER=""
    [ "$status" -eq 75 ] && return 1
    return 2
}

# The link of the command, when it is missing. It leads through the link of the version, so it changes nothing by
# itself, and is made before the version can be reached at all. Noted before it is made: a signal right after it would
# else leave it behind. cleanup looks at the link itself.
make_command() {
    [ ! -L "$CLI" ] || return 0
    MADE=yes
    link "$ACTIVE/che-vpn" "$CLI"
}
# Makes the directory the active version: replacing this one link is the moment at which everything changes.
# Links left over can lead to it already.
switch_to() { # directory
    { linked "$ACTIVE" && [ "$TARGET" = "$1" ]; } || link "$1" "$ACTIVE"
}

install_release() { # version
    local archive digest destination="" present status=0
    umask 022
    mkdir -p "$BASE" "$(dirname "$CLI")" || fail "無法建立安裝目錄。"
    trap 'no_signals; cleanup' EXIT
    trap 'no_signals; exit 1' HUP INT TERM PIPE
    WORK="$(mktemp -d "$BASE/.che-vpn-download.$$.XXXXXX")" || fail "無法建立暫存目錄。"
    present="$(program_version "$ACTIVE/che-vpn")"
    if [ -z "$present" ] || older "$present" "$1"; then
        archive="$WORK/release.zip"
        say "正在下載 Che VPN $1…"
        # In the background, so that a signal ends the wait at once and not when the download is over.
        # It does not keep the output for the server open, should this launcher be killed.
        DOWNLOAD=unknown
        download "$1" "$archive" 3>&- 5<&- &
        DOWNLOAD=$!
        wait "$DOWNLOAD"
        status=$?
        DOWNLOAD=""
        [ "$status" -eq 0 ] || fail "下載 Che VPN $1 失敗。請確認網路，以及這個版本已經發布。"
        mkdir "$WORK/package" && unpack "$archive" "$WORK/package" || fail "下載的檔案內容不符，已刪除。"
        accept "$WORK/package" "$1" || fail "下載的檔案不能使用，已刪除。"
        # From standard input: with a line break in the name, shasum would write the name differently, and the sum too.
        digest="$(shasum -a 256 <"$archive" | cut -c1-16)" && [[ "$digest" =~ ^[0-9a-f]{16}$ ]] ||
            fail "無法計算檔案的摘要。"
        destination="$BASE/che-vpn-build-$digest"
    fi

    lock || status=$?
    case "$status" in
        0) ;;
        1) fail "另一個啟動程式正在安裝，等不到它完成。" ;;
        *) fail "無法鎖定安裝目錄：無法建立 ${BASE}/.che-vpn-install.lock，或所在的磁碟不支援鎖定。" ;;
    esac
    links_are_ours
    installation_is_private
    # Not before the lock is held: an mv of the killed launcher could still need what is in there.
    remove_leftovers
    # Another launcher may have installed this version or a newer one meanwhile. That one stays.
    present="$(program_version "$ACTIVE/che-vpn")"
    if [ -n "$present" ] && ! older "$present" "$1"; then
        if linked "$ACTIVE"; then WANTED="$TARGET"; fi
        make_command || fail "無法更新連結。"
        MADE=""
        return
    fi
    [ -n "$destination" ] || fail "安裝的版本在這段時間改變了。請再試一次。"
    make_command || fail "無法建立 ${CLI}，沒有改變使用中的版本。"
    if [ ! -e "$destination" ] && [ ! -L "$destination" ]; then
        # It passed every check where it was. Moving it in the same directory changes nothing in it.
        MOVED="$destination" WANTED="$destination"
        mv "$WORK/package" "$destination" || fail "無法放到安裝目錄。"
    else
        accept "$destination" "$1" || fail "$destination 已存在，而且不能使用。請移除後再試。"
        WANTED="$destination"
    fi
    switch_to "$destination" || fail "無法更新連結，沒有改變使用中的版本。"
    MOVED="" MADE=""
    say "已安裝 Che VPN $1。使用中的連線不受影響，下次連線才使用新版。"
}

main() {
    local wanted installed system person mask
    # Standard output is kept for the server: anything a tool below should print goes to standard error.
    # And so is standard input: a tool that reads would take the messages of Claude Code away from the server.
    exec 3>&1 1>&2 5<&0 </dev/null
    [ "$PERSON" != / ] && [ -d "$PERSON" ] || fail "沒有設定家目錄。"
    person="$(user_id)" && [ -n "$person" ] || fail "無法確認使用者的帳號。"
    [ "$person" != 0 ] || fail "請不要以系統管理員身分執行。"
    system="$(system_version 2>/dev/null)" && [[ "$system" =~ ^([0-9]+)(\.|$) ]] && ((BASH_REMATCH[1] >= 15)) ||
        fail "需要 macOS 15 以上。"
    wanted="$(wanted_version)" && [[ "$wanted" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "讀不到 plugin 的版本。"
    links_are_ours
    installation_is_private
    installed="$(program_version "$CLI")"
    if [ -z "$installed" ] || older "$installed" "$wanted"; then
        mask="$(umask)"
        install_release "$wanted"
        umask "$mask"
        cleanup
        trap - EXIT HUP INT TERM PIPE
        installed="$(program_version "$CLI")"
        [ -n "$installed" ] && ! older "$installed" "$wanted" || fail "安裝後的程式無法執行。"
    fi
    exec "$CLI" serve 0<&5 1>&3 3>&- 5<&-
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main; fi
