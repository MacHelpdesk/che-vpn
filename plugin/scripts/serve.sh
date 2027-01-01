#!/bin/bash -p
# Starts Che VPN as an MCP server for Claude Code. When the installed version is missing or older, it downloads and
# checks the release that belongs to this plugin first, and lets that install itself: into /Applications, or where it is
# already in ~/Applications.
#
# Standard input and output belong to the MCP protocol: every message goes to standard error, and no tool reads.
# What is installed here is later run with administrator rights, so nothing that fails a check is kept or
# started, and an older installed version is not used instead. The one exception is an update that waits because
# Che VPN is in use: then the installed version serves until the next start.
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
CLI="$PERSON/.local/bin/che-vpn"
# Where the application can be, and the program in it. The folder of all accounts comes first.
SHARED="/Applications"
APPLICATION="Che VPN.app"
COMMAND="Contents/Helpers/che-vpn"
# Where versions before 0.9.0 are: a directory for each, and a link to the one in use.
BASE="$PERSON/.local/libexec"
ACTIVE="$BASE/che-vpn"
DIGITS='[0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
# The number of the person's account. Asked for once, so that one place can see whether the answer is one.
ME="$(id -u)" && [[ "$ME" =~ ^[0-9]+$ ]] || ME=""
WORK=""
DOWNLOAD=""
SEEN=()
REAL=""
TARGET=""
INSTALLED=""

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
cleanup() {
    # A signal can come before the number of the download is known. It is then the only job there is.
    [ "$DOWNLOAD" != unknown ] || DOWNLOAD="$(jobs -p)"
    [ -z "$DOWNLOAD" ] || kill "$DOWNLOAD" 2>/dev/null
    [ -z "$WORK" ] || rm -rf "$WORK"
    DOWNLOAD="" WORK=""
}

system_version() { sw_vers -productVersion; }
user_id() { printf '%s' "$ME"; }

wanted_version() { plutil -extract version raw -o - "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null; }

# The version of the program at the path, or nothing when it cannot be read.
program_version() { # path [name]
    local out name="${2:-che-vpn}"
    [ -x "$1" ] && [ ! -d "$1" ] || return 0
    out="$("$1" --version 2>/dev/null </dev/null 3>&- 5<&-)" || return 0
    if [[ "$out" =~ ^"$name"\ ([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then printf '%s' "${BASH_REMATCH[1]}"; fi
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

# Only the application, and nothing that points elsewhere. The permissions are set here: those in the archive
# are not covered by any signature, and one of these programs is later run with administrator rights.
unpack() { # file directory
    local names others programs twice
    programs="$2/$APPLICATION/Contents/MacOS"
    names="$(zipinfo -1 "$1" 2>/dev/null)" || return 1
    no_name -cE '^/|(^|/)\.\.?(/|$)' "$names" || return 1
    # Only the letters of the names of the release: two names that differ elsewhere could be one name on the disk.
    no_name -cvE '^Che VPN\.app(/[A-Za-z0-9._+-][A-Za-z0-9 ._+-]*)*/?$' "$names" || return 1
    # One name for two items: unzip would ask which to keep. The disk may not tell capital letters from small ones.
    twice="$(LC_ALL=C sed 's#/$##' <<<"$names" | LC_ALL=C sort -f | LC_ALL=C uniq -di)" && [ -z "$twice" ] || return 1
    # -N: no access rules either, which a new file can take over from the directory above it.
    unzip -q "$1" -d "$2" >&2 && chmod -R u+rwX "$2" && chmod -R -N "$2" || return 1
    others="$(find "$2" ! -type f ! -type d)" && [ -z "$others" ] || return 1
    [ -f "$2/$APPLICATION/$COMMAND" ] && [ -f "$programs/che-vpn-login" ] && [ -f "$programs/che-vpn-tunnel" ] &&
        [ -f "$programs/che-vpn-wireguard" ] || return 1
    find "$2" -type d -exec chmod 755 {} + && find "$2" -type f -exec chmod 644 {} + &&
        chmod 755 "$2/$APPLICATION/$COMMAND" "$programs/che-vpn-login" "$programs/che-vpn-tunnel" \
            "$programs/che-vpn-wireguard"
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

# The four programs carry the Developer ID signature of the publisher, each under its own name, and are notarized.
verify() { # application
    signed_as "$1/$COMMAND" org.psychquant.che-vpn.cli && signed_as "$1" org.psychquant.che-vpn.login &&
        signed_as "$1/Contents/MacOS/che-vpn-tunnel" org.psychquant.che-vpn.tunnel &&
        signed_as "$1/Contents/MacOS/che-vpn-wireguard" org.psychquant.che-vpn.wireguard && notarized "$1" &&
        notarized "$1/$COMMAND" && notarized "$1/Contents/MacOS/che-vpn-tunnel" &&
        notarized "$1/Contents/MacOS/che-vpn-wireguard"
}

application_version() { # application
    plutil -extract CFBundleShortVersionString raw -o - "$1/Contents/Info.plist" 2>/dev/null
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
    local others=(-perm +022)
    for seen in ${SEEN[@]+"${SEEN[@]}"}; do [ "$seen" != "$1" ] || return 0; done
    # Administrators can write the Applications folder of all accounts, as macOS sets it up. They can become the system
    # anyway. Everyone else must not, there as well: 80 is the number of their group.
    [ "$1" != "$SHARED" ] || others=(-perm +002 -o -perm +020 ! -group 80)
    found="$(find "$1" -maxdepth 0 \( \( ! -user "$ME" ! -user 0 \) -o \( \( "${others[@]}" \) ! -perm -1000 \) \))" &&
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

# Everything an application has to pass before it is used. Nothing in it is run before it is known that nobody else can
# change it and that the publisher signed it. Both parts have to be the version asked for: an older part can carry a
# good signature too.
accept() { # application version
    local application
    SEEN=()
    [ -d "$1" ] && [ ! -L "$1" ] || { say "應用程式是連結，或不是目錄。"; return 1; }
    walk "$1" && private_to_person "$REAL" || { say "裡面有連結，或其他帳號可以改寫。"; return 1; }
    verify "$1" || { say "沒有通過簽章或公證檢查。"; return 1; }
    # All four programs are asked: the signature of the application says who made them, not which version they are, and
    # one of them later runs with administrator rights. An older one does not know the question and ends.
    [ "$(program_version "$1/$COMMAND")" = "$2" ] && application="$(application_version "$1")" &&
        [ "$application" = "$2" ] &&
        [ "$(program_version "$1/Contents/MacOS/che-vpn-login" che-vpn-login)" = "$2" ] &&
        [ "$(program_version "$1/Contents/MacOS/che-vpn-tunnel" che-vpn-tunnel)" = "$2" ] &&
        [ "$(program_version "$1/Contents/MacOS/che-vpn-wireguard" che-vpn-wireguard)" = "$2" ] || {
        say "內容不是 $2 版。"
        return 1
    }
}

# The application that the link of the command leads to, in INSTALLED: in one of the two folders, or a version before
# 0.9.0. Empty when there is no link. Anything else in its place belongs to someone else.
link_is_ours() {
    local folder
    INSTALLED=""
    if [ ! -L "$CLI" ]; then
        [ ! -e "$CLI" ] || fail "$CLI 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
        return 0
    fi
    linked "$CLI" || fail "無法讀取 ${CLI}。"
    for folder in "$SHARED" "$PERSON/Applications"; do
        if [ "$TARGET" = "$folder/$APPLICATION/$COMMAND" ]; then
            INSTALLED="$folder/$APPLICATION"
            return 0
        fi
    done
    [ "$TARGET" = "$ACTIVE/che-vpn" ] || fail "$CLI 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
    # shellcheck disable=SC2053
    if [ -L "$ACTIVE" ] && linked "$ACTIVE" && [[ "$TARGET" == "$BASE"/che-vpn-build-$DIGITS$DIGITS$DIGITS$DIGITS ]]; then
        INSTALLED="$TARGET"
    elif [ -L "$ACTIVE" ] || [ -e "$ACTIVE" ]; then
        fail "$ACTIVE 不是 Che VPN 建立的連結，沒有執行，也沒有覆寫。"
    fi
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
    for item in "$PERSON/.local" "$(dirname "$CLI")"; do
        { [ ! -e "$item" ] && [ ! -L "$item" ]; } || { walk "$item" && private_to_person "$REAL" -maxdepth 0; } ||
            others_can_write "$item"
    done
    # A link that leads nowhere is as good as none: the release makes it anew.
    [ -n "$INSTALLED" ] && [ -e "$INSTALLED" ] || return 0
    item="$(dirname "$INSTALLED")"
    # The folder of all accounts belongs to the system; what is on the way to it is asked below.
    [ "$item" = "$SHARED" ] || { walk "$item" && private_to_person "$REAL" -maxdepth 0; } || others_can_write "$item"
    [ ! -L "$INSTALLED" ] && walk "$INSTALLED" && private_to_person "$REAL" || others_can_write "$INSTALLED"
}
# The same for the folder that the release will go into, before anything is downloaded: ~/Applications when Che VPN is
# there, or that of all accounts.
destination_is_private() {
    SEEN=()
    if [ -e "$PERSON/Applications/$APPLICATION" ]; then
        walk "$PERSON/Applications" && private_to_person "$REAL" -maxdepth 0 || others_can_write "$PERSON/Applications"
    else
        walk "$SHARED" && holds_its_items "$REAL" || others_can_write "$SHARED"
    fi
}
others_can_write() { # path
    if [ -L "$1" ] && [ ! -e "$1" ]; then fail "$1 是指向不存在位置的連結。請移除或修正它。"; fi
    say "其他帳號可以改寫 ${1} 或通往它的目錄，或裡面有連結或另一個磁碟，或所在的磁碟不記錄擁有者，所以沒有使用。"
    say "磁碟忽略擁有者時，請用 sudo diskutil enableOwnership 加上磁碟的位置；SMB、WebDAV、AFP、FAT、exFAT 與 FUSE 的磁碟（包括 FUSE-T 這類由本機程式以 NFS 提供的）不能使用。"
    fail "請用 chmod go-w（安裝的版本用 chmod -R go-w）拿掉群組與其他人的寫入權限，並移除 ls -le 列出的、允許別人寫入的規則。裡面有連結時請重新安裝。"
}
# A directory that only this account can use, on this Mac, and that the system empties by itself.
own_directory() {
    local place
    place="$(getconf DARWIN_USER_TEMP_DIR)" && [ -n "$place" ] && mktemp -d "${place%/}/che-vpn-download.XXXXXX"
}

# The release that passed puts itself in its place (Sources/Installing). It exchanges the application in one step, and
# only one that is Che VPN. Returns 75 when Che VPN is in use, and nothing was changed.
install_release() { # version
    local archive status=0
    umask 022
    trap 'no_signals; cleanup' EXIT
    trap 'no_signals; exit 1' HUP INT TERM PIPE
    WORK="$(own_directory)" || fail "無法建立暫存目錄。"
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
    accept "$WORK/package/$APPLICATION" "$1" || fail "下載的檔案不能使用，已刪除。"
    "$WORK/package/$APPLICATION/$COMMAND" install 3>&- 5<&-
    status=$?
    [ "$status" -eq 0 ] || [ "$status" -eq 75 ] || fail "沒有安裝 Che VPN $1，原因在上一行。"
    return "$status"
}

main() {
    local wanted installed system person mask status=0
    # Standard output is kept for the server: anything a tool below should print goes to standard error.
    # And so is standard input: a tool that reads would take the messages of Claude Code away from the server.
    exec 3>&1 1>&2 5<&0 </dev/null
    [ "$PERSON" != / ] && [ -d "$PERSON" ] || fail "沒有設定家目錄。"
    person="$(user_id)" && [ -n "$person" ] || fail "無法確認使用者的帳號。"
    [ "$person" != 0 ] || fail "請不要以系統管理員身分執行。"
    system="$(system_version 2>/dev/null)" && [[ "$system" =~ ^([0-9]+)(\.|$) ]] && ((BASH_REMATCH[1] >= 15)) ||
        fail "需要 macOS 15 以上。"
    wanted="$(wanted_version)" && [[ "$wanted" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "讀不到 plugin 的版本。"
    link_is_ours
    installation_is_private
    installed="$(program_version "$CLI")"
    if [ -z "$installed" ] || older "$installed" "$wanted"; then
        destination_is_private
        mask="$(umask)"
        install_release "$wanted" || status=$?
        umask "$mask"
        cleanup
        trap - EXIT HUP INT TERM PIPE
        if [ "$status" -eq 75 ]; then
            [ -n "$installed" ] || fail "Che VPN 正在使用中，沒有安裝。"
            say "這次先用 $installed 版。中斷連線後，下次啟動時再更新到 $wanted 版。"
        else
            # What was installed is asked the same questions as anything that was there before.
            link_is_ours
            installation_is_private
            installed="$(program_version "$CLI")"
            [ -n "$installed" ] && ! older "$installed" "$wanted" || fail "安裝後的程式無法執行。"
        fi
    fi
    exec "$CLI" serve 0<&5 1>&3 3>&- 5<&-
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main; fi
