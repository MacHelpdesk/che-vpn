# claude-code-plugin Specification

## Purpose

The Claude Code plugin of Che VPN: what it contains, which program its launcher starts, and what a downloaded release has to pass before it is installed.

## Requirements

### Requirement: The plugin names the version of the program it belongs to

The directory `plugin/` SHALL be a Claude Code plugin named `che-vpn` whose version is the version of the program in the same commit. It SHALL define one MCP server over standard input and output that runs the launcher, SHALL pass no environment variables to it, and SHALL have no `bin/` directory. It SHALL hold the text of the licence, because only this directory is copied when the plugin is installed.

#### Scenario: The files of the plugin are read

- **WHEN** the manifest and the MCP configuration are read
- **THEN** they have the values of the Example

##### Example: contents of the plugin

| Item | Value |
| ---- | ----- |
| name | `che-vpn` |
| version | the version `che-vpn --version` prints |
| MCP servers | one, `vpn` |
| command | `/bin/bash` with the arguments `-p` and `${CLAUDE_PLUGIN_ROOT}/scripts/serve.sh` |
| environment | none |
| `bin/` directory | none |
| `LICENSE` | the same as at the top of the repository |

---
### Requirement: The launcher starts a program that is new enough

The launcher SHALL read the version of the program at `~/.local/bin/che-vpn`. When it is the version of the plugin or a newer one, the launcher SHALL start it as the MCP server and download nothing. When there is none, or an older one, the launcher SHALL install the release of the version of the plugin and start that. The release installs itself, and the exit status 75 of that installation says that Che VPN is in use: then the launcher SHALL start the installed version, say that the update waits, and try again at the next start; with nothing installed it SHALL end with exit status 1. This is the only case in which an older version is started. After an installation the launcher SHALL ask everything about the installed program again that it asks about one that was there before. Versions SHALL be compared number by number. Nothing but the server SHALL write to standard output, which belongs to the MCP protocol; what a tool of the launcher prints goes to standard error. Standard input belongs to the protocol too: no tool of the launcher SHALL read it.

#### Scenario: Claude Code starts the MCP server

- **WHEN** the launcher of plugin version 0.4.0 runs, and the installed version is in `/Applications`, in `~/Applications` or in the layout of the versions before 0.9.0
- **THEN** it downloads or not, and starts the version of the Example; what it installs is in `/Applications`, or in `~/Applications` when the older version was there

##### Example: which program is started

| Installed | Download | Started |
| --------- | -------- | ------- |
| none | 0.4.0 | 0.4.0 |
| 0.3.2 | 0.4.0 | 0.4.0 |
| 0.3.10 | 0.4.0 | 0.4.0 |
| 0.4.0 | none | 0.4.0 |
| 0.4.1 | none | 0.4.1 |
| 0.10.0 | none | 0.10.0 |
| 1.0.0 | none | 1.0.0 |

#### Scenario: The launcher runs where Che VPN cannot

- **WHEN** the launcher runs on a computer or as a user that is not supported, or cannot read the version of the plugin
- **THEN** it ends with exit status 1 before it looks at the installed program

##### Example: computers it does not run on

| Situation | The message names |
| --------- | ----------------- |
| macOS 14.7 | macOS 15 |
| the administrator `root` | the administrator |
| the version of the plugin is not three numbers | the version of the plugin |
| no home directory is set | the home directory |

#### Scenario: Claude Code sends its first message at once

- **WHEN** Claude Code has written a message before the launcher is done, and the tools of the launcher read what they are given
- **THEN** the server gets the whole message

##### Example: messages of Claude Code

| Installed | Message | The server reads |
| --------- | ------- | ---------------- |
| 0.4.0 | `initialize` | `initialize` |
| none, 0.4.0 is downloaded | `initialize` | `initialize` |

#### Scenario: Only the link of the command is missing

- **WHEN** an application is installed and `~/.local/bin/che-vpn` does not exist
- **THEN** the launcher installs as when there is none, and the installation makes the link

##### Example: only the command is missing

| Installed | Download | Started |
| --------- | -------- | ------- |
| 0.3.2, without `~/.local/bin/che-vpn` | 0.4.0 | 0.4.0 |

#### Scenario: Che VPN is in use

- **WHEN** the installation ends with the exit status 75
- **THEN** nothing is changed, the version of the Example is started, and the next start of the launcher tries again

##### Example: an update that waits

| Installed | Started |
| --------- | ------- |
| 0.3.2 | 0.3.2 |
| none | nothing, exit status 1 |

#### Scenario: The release does not install itself

- **WHEN** the installation ends with the exit status of the Example
- **THEN** the launcher ends with exit status 1, starts nothing, and the reason that the installation gave can be read

##### Example: the installation is refused

| Installed | Exit status of the installation |
| --------- | ------------------------------- |
| 0.3.2 | 1 |
| 0.3.2 | 2 |
| none | 1 |
| 0.3.2 | 0, and the installed version is still 0.3.2 |


<!-- @trace
source: idd-108-applications
updated: 2027-01-01
code:
  - Sources/Installing/Tool.swift
  - Sources/VPNCore/Command.swift
  - docs/security.md
  - Sources/CheVPNPackage/main.swift
  - Sources/Packaging/Release.swift
  - README.md
  - Tests/VPNCoreTests/PluginTests.swift
  - Sources/Installing/Links.swift
  - Sources/Packaging/Notices.swift
  - Sources/VPNCore/PulseCheck.swift
  - Sources/Packaging/BundleCheck.swift
  - CHANGELOG.md
  - Tests/PackagingTests/PackagingTests.swift
  - Sources/Packaging/Layout.swift
  - Package.swift
  - plugin/scripts/serve.sh
  - Makefile
-->

---
### Requirement: A release is installed only after every check

Before it installs a release the launcher SHALL check that the archive contains only the application `Che VPN.app`, without links, with names made only of ASCII letters, digits, the space and the characters `.`, `_`, `+` and `-`, without a part `.` or `..`, and without a name that stands for two items, capital and small letters being the same; that the three programs are present; that each carries a Developer ID signature of the publisher's team `6W377FS7BS` under its own identifier; that the application is notarized, and so are `che-vpn` and `che-vpn-tunnel` in it; and that the application and all three programs, each asked with `--version`, are of the version that was asked for. The signature of the application says of the programs in it only who made them, so an older one of the publisher in it passes every check of signatures; one of them later runs with administrator rights. A program that does not answer SHALL count as one of another version. It SHALL do all this in a directory for temporary files that only the account can use, before anything of the release is run. Nobody but the owner SHALL be able to change an installed file, and the three programs SHALL be executable: the permissions in the archive are covered by no signature and SHALL NOT be kept. The download SHALL use HTTPS only. A check that cannot be done to its end counts as failed, also when it printed something that looks like a good result. When a check fails, the launcher SHALL end with exit status 1, SHALL start no program, an older installed one included, SHALL leave the installation as it was, SHALL remove what it downloaded and SHALL say what failed, where the manual installation is described, and that it needs a Swift toolchain. There SHALL be no setting of the launcher that skips a check, and neither personal settings of the tools the launcher uses nor functions and start files of the shell in the environment SHALL change what a check sees.

A signal SHALL end the launcher without a server. While it downloads or checks, that is at once, and nothing stays. While the release installs itself, the launcher SHALL wait until that is done and then end. After KILL the directory with the download MAY stay; it is where the system removes old files.

No executable check: that a release of the publisher passes these checks is not a test of this repository, because it needs the network: `codesign` looks up at Apple whether the application is notarized. It needs no certificate, and anybody can ask it of a published release: `che-vpn-package release-verify <archive> <version>` does so with the requirement of the launcher. Releases before 0.9.0 have another layout and do not pass it any more.

#### Scenario: A release does not pass

- **WHEN** version 0.3.2 is installed and the release has the flaw of the Example
- **THEN** the launcher ends with exit status 1, no program of the release is asked to install, and version 0.3.2 stays installed and is not started

##### Example: refused releases

| Flaw |
| ---- |
| the download fails |
| the file is not an archive |
| the names in the archive cannot be checked for a way out of the directory |
| the names in the archive cannot be checked for other items |
| the check for a way out of the directory prints that it found nothing, and then fails |
| the check for other items prints that it found nothing, and then fails |
| the archive has a name twice |
| the archive has a name twice, once in other letters |
| a name has a part `.` |
| a name has a letter outside ASCII |
| the archive has an extra file |
| a program is a link |
| a name leads out of the directory |
| a program of the application is missing |
| the program `che-vpn` is missing |
| the program is of another version |
| the application is of another version |
| `che-vpn-tunnel` is of another version |
| `che-vpn-login` is of another version |
| `che-vpn-tunnel` does not say its version |
| the version of the application is read, and then the check fails |
| not signed |
| validly signed, but by someone else |
| validly signed, but not notarized |

#### Scenario: The signatures are checked

- **WHEN** the launcher checks a release
- **THEN** it asks for the identity of the Example for each program

##### Example: identity of the programs

| Program | Identifier | Team | Notarization checked |
| ------- | ---------- | ---- | -------------------- |
| `che-vpn` inside the application | `org.psychquant.che-vpn.cli` | `6W377FS7BS` | yes |
| `Che VPN.app` | `org.psychquant.che-vpn.login` | `6W377FS7BS` | yes |
| `che-vpn-tunnel` inside the application | `org.psychquant.che-vpn.tunnel` | `6W377FS7BS` | yes |

#### Scenario: The archive carries permissions of its own

- **WHEN** a file in the archive has the permissions of the Example
- **THEN** the installed file and every directory have permissions that let only the owner write

##### Example: permissions of the installed files

| Permissions in the archive | Installed program | Installed other file | Directories |
| -------------------------- | ----------------- | -------------------- | ----------- |
| 4755 | 755 | 644 | 755 |
| 777, its directory too | 755 | 644 | 755 |
| 666 | 755 | 644 | 755 |
| 700 | 755 | 644 | 755 |
| 600 | 755 | 644 | 755 |

#### Scenario: Somebody looks for a switch

- **WHEN** the text of the launcher is searched for what it reads and does not set itself
- **THEN** there is only what the Example lists, and no argument of the launcher is read

##### Example: what the launcher reads from outside

| Read | What it is |
| ---- | ---------- |
| `HOME` | the home directory |
| `BASH_SOURCE`, `BASH_REMATCH` | set by the shell |

#### Scenario: The person has settings that change the tools

- **WHEN** the environment has a setting of the Example
- **THEN** a good release is installed and a release with a name that leads out of the directory is refused, as without the setting

##### Example: settings of the person that change the tools

| Environment |
| ----------- |
| `GREP_OPTIONS=-x` |
| `GREP_OPTIONS=-v` |
| `UNZIP=-j` |
| `UNZIPOPT=-j` |
| `PERL5OPT=-Mnothing` |

#### Scenario: The shell of the person is set up to change commands

- **WHEN** the launcher is started as Claude Code starts it and the environment has what the Example lists
- **THEN** the launcher behaves as without it

##### Example: shell settings of the person

| Environment |
| ----------- |
| an exported function with the name of a tool the launcher uses |
| `BASH_ENV` with a file that defines such a function |

#### Scenario: The release is downloaded

- **WHEN** plugin version 0.5.0 downloads its release
- **THEN** `curl` is started with the arguments of the Example

##### Example: the download

| Argument | Value |
| -------- | ----- |
| the first | `-q`, so that the settings file of the person is not read |
| `--proto` and `--proto-redir` | `=https` |
| `--fail` | present |
| the address | `https://github.com/MacHelpdesk/che-vpn/releases/download/v0.5.0/che-vpn-0.5.0-macos.zip` |

#### Scenario: The installation is interrupted

- **WHEN** the launcher gets the signal of the Example
- **THEN** it ends without starting anything; the installation is as the Example says, and the next launcher starts the new version

##### Example: an installation is interrupted

| Signal | When | Left behind | Installed |
| ------ | ---- | ----------- | --------- |
| TERM | while it downloads | nothing, and the download has ended | as before |
| INT | while it downloads | nothing, and the download has ended | as before |
| HUP | while it downloads | nothing, and the download has ended | as before |
| KILL | while it downloads | its directory for the download | as before |
| TERM | right after the download began | nothing, and the download has ended | as before |
| TERM | while the release installs itself | nothing | the new version |


<!-- @trace
source: idd-108-applications
updated: 2027-01-01
code:
  - Sources/Installing/Tool.swift
  - Sources/VPNCore/Command.swift
  - docs/security.md
  - Sources/CheVPNPackage/main.swift
  - Sources/Packaging/Release.swift
  - README.md
  - Tests/VPNCoreTests/PluginTests.swift
  - Sources/Installing/Links.swift
  - Sources/Packaging/Notices.swift
  - Sources/VPNCore/PulseCheck.swift
  - Sources/Packaging/BundleCheck.swift
  - CHANGELOG.md
  - Tests/PackagingTests/PackagingTests.swift
  - Sources/Packaging/Layout.swift
  - Package.swift
  - plugin/scripts/serve.sh
  - Makefile
-->


<!-- @trace
source: idd-108-fix1
updated: 2027-01-01
code:
  - Sources/CheVPNTunnel/main.swift
  - Sources/Packaging/Release.swift
  - scripts/check-version.sh
  - Sources/VPNCore/Command.swift
  - Package.swift
  - CHANGELOG.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/Packaging/Layout.swift
  - Tests/PackagingTests/InstallerTests.swift
  - Sources/Version/Version.swift
  - docs/security.md
  - Tests/VPNCoreTests/ProgramsTests.swift
  - Tests/PackagingTests/PackagingTests.swift
  - plugin/scripts/serve.sh
  - Tests/NativePulseTests/ChannelTests.swift
  - Tests/VPNCoreTests/PluginTests.swift
  - README.md
  - Sources/Installing/Installer.swift
  - Sources/Packaging/BundleCheck.swift
-->

---
### Requirement: The launcher replaces only what Che VPN installed

The launcher SHALL use a program only when the link `~/.local/bin/che-vpn` leads to `Contents/Helpers/che-vpn` in `/Applications/Che VPN.app` or `~/Applications/Che VPN.app`, or to the layout of the versions before 0.9.0: through the link `~/.local/libexec/che-vpn` to a directory `che-vpn-build-` followed by sixteen hexadecimal digits in `~/.local/libexec`. It SHALL decide this before it runs, downloads or changes anything; something else in the place of one of these links SHALL NOT be run, even when it says that it is a version that is new enough. A link of the command that leads to one of these places where nothing is SHALL count as none. The links SHALL be recognised whatever characters the path of the home directory has: the launcher SHALL read that path as the installation writes it, without empty and `.` parts, with `..` and with a line break at the end of a name. The launcher SHALL change nothing of an installation itself: only the release that passed every check does, as the packaging specification says. Before the launcher runs the installed program for the first time, be it only to ask for its version, and before it installs, it SHALL check that no other account owns or can write the home directory, `~/.local`, `~/.local/bin`, the directory that holds the installed version or anything in that version, which SHALL hold no link and no other disk, by permissions or by access rules, and that no other account can exchange an item on the way to them: it SHALL follow each path from the root through every link and check each directory it passes, also the one it goes up from for a part `..`. The system counts as trusted, and so does a directory on the way that is like `/tmp`, in which accounts can change only their own items. `/Applications` is the only directory for which one more thing counts as trusted: the group of the administrators can write it, as macOS sets it up, and administrators can become the system anyway; that everyone or another group can write it, or that an access rule lets others write it, SHALL NOT be trusted there either. The home directory SHALL NOT be like that, because others could make what is missing in it. Only APFS and HFS disks, NFS disks of another computer and the places where homes from a server are mounted, with owners kept, SHALL count as keeping owners; every other kind of disk, on which this computer or a program makes up owners and permissions (SMB, WebDAV, AFP, FAT, exFAT, FUSE), SHALL count as changeable by others. The launcher SHALL check the same path that the system uses, also when a name ends with a line break. A rule that denies something, gives rights to the person, or lets others only read SHALL NOT stop the launcher. When a check itself fails, the place SHALL count as changeable. The message SHALL name the place and say how to take the permission away, whatever the language of the person; for a link that leads nowhere it SHALL say so. Otherwise it SHALL end with exit status 1, run nothing and install nothing. Before it downloads anything, the launcher SHALL ask the same of the folder that the release would go into: `~/Applications` when Che VPN is there, or `/Applications`. It SHALL NOT ask for a signature of an installed program, because one built with `make install` has none of the publisher.

#### Scenario: Something else is in the place of a link

- **WHEN** one of the two places holds what the Example lists; the second one counts when the command leads there
- **THEN** the launcher ends with exit status 1, runs and downloads nothing and leaves that item as it is

##### Example: files that belong to someone else

| Place | What is there |
| ----- | ------------- |
| `~/.local/bin/che-vpn` | a file |
| `~/.local/bin/che-vpn` | a program of its own that reports version 9.0.0 |
| `~/.local/bin/che-vpn` | a link to another directory |
| `~/.local/bin/che-vpn` | a link to the application, not to the program in it |
| `~/.local/bin/che-vpn` | a link to another program of the application |
| `~/.local/libexec/che-vpn` | a directory |
| `~/.local/libexec/che-vpn` | a link to another directory |
| `~/.local/libexec/che-vpn` | a link that starts like a build directory and leads out of it |
| `~/.local/libexec/che-vpn` | a link to a build directory with a line break after its name |

#### Scenario: A link leads nowhere

- **WHEN** a place of the Example is a link to something that does not exist
- **THEN** the launcher ends with exit status 1, names the link and says that it leads nowhere

##### Example: links that lead nowhere

| Place |
| ----- |
| `~/.local` |
| `~/.local/bin` |

#### Scenario: Links are left over

- **WHEN** the link of the command leads to a place of an installation where nothing is
- **THEN** the launcher installs its release, and that makes the link anew

##### Example: links left over

| The command leads to |
| -------------------- |
| `/Applications/Che VPN.app`, which was removed |
| `~/Applications/Che VPN.app`, which was removed |
| a directory of a version before 0.9.0, which was removed |

#### Scenario: The path of the home directory is unusual

- **WHEN** an older version, in the layout from before 0.9.0 where the Example says nothing else, is installed in the home directory of the Example
- **THEN** it recognises the links and installs

##### Example: home directories

| Home directory |
| -------------- |
| with a space and the characters `[`, `]` and `*` |
| given with doubled slashes and a slash at the end |
| `~/.local` is a link to a directory that only the person can change |
| given with two slashes at the start, which the installation keeps in its links |
| the same, with the older version in `~/Applications` |
| with a line break at the end of its name |
| given with `..` in it, which the installation keeps in its links |
| with access rules that deny something, let the person write, or let others read |

#### Scenario: Other accounts can write what would be run

- **WHEN** everyone can write one of the places of the Example, with version 0.3.2 or 0.4.0 installed in the layout from before 0.9.0, or, for the places outside `~/.local/libexec`, with nothing installed, and for the home directory itself also without `~/.local`
- **THEN** the launcher of version 0.4.0 ends with exit status 1 without running the installed program, downloading or changing anything

##### Example: others can write what would be run

| Place |
| ----- |
| the home directory |
| `~/.local` |
| `~/.local/bin` |
| `~/.local/libexec` |
| the installed program |
| another file in the directory of the version |
| the installed program, by an access rule |
| `~/.local/libexec`, by an access rule |
| the directory that `~/.local` links to |
| the directory above the one that `~/.local` links to |
| the directory that `~/.local/libexec` links to |
| the directory that `~/.local/libexec` links to, by an access rule |
| the home directory, while `~/.local` links to a private directory elsewhere |
| a directory with a link on the way from `~/.local` to a private directory |
| the home directory, by an access rule |
| 2500 files in the directory of the version, each by an access rule |
| a file elsewhere that the installed program is a link to |
| none: the installed program is a link to a private file elsewhere |
| the home directory, as open as `/tmp` |
| a directory with a line break at the end of its name, which `~/.local` links to |
| a directory that a link from `~/.local` goes up from with `..` |
| a directory whose name is that of the home directory with a vertical bar added, which `~/.local/bin` links into |
| a disk mounted inside the directory of the version |
| `~/.local`, on a disk that ignores owners |

##### Example: others can write an application

Version 0.3.2 or 0.4.0 is installed in `/Applications`, or, where the Example says so, in `~/Applications`.

| Can be written | By | Started |
| -------------- | -- | ------- |
| `/Applications` | administrators | 0.4.0 |
| `/Applications` | everyone | nothing |
| `/Applications` | another group | nothing |
| `/Applications` | everyone, by an access rule | nothing |
| the application | everyone | nothing |
| the program `che-vpn` | everyone | nothing |
| another file in the application | everyone | nothing |
| the application | its group | nothing |
| the application is a link | nobody else | nothing |
| `~/Applications` | its group | nothing |

#### Scenario: Other accounts can write where the release would go

- **WHEN** the launcher of version 0.4.0 has to install, and the folder of the Example can be written by others
- **THEN** it ends with exit status 1 and names the folder, and nothing is downloaded or changed

##### Example: where a release is not installed

| Installed | Folder | Can be written by |
| --------- | ------ | ----------------- |
| nothing | `/Applications` | everyone |
| nothing | `/Applications` | everyone, by an access rule |
| nothing | `/Applications` | a group that is not the administrators |
| nothing, and the link of the command leads nowhere | `/Applications` | everyone |
| 0.3.2, in the layout from before 0.9.0 | `/Applications` | everyone |
| 0.3.2 in `~/Applications`, without a link of the command | `~/Applications` | everyone |

#### Scenario: A check fails after it printed its result

- **WHEN** version 0.4.0 is installed soundly, and a tool with which the launcher looks at the installation prints what it should and then fails
- **THEN** the launcher ends with exit status 1 and starts nothing

##### Example: a check that fails after its result

| Tool |
| ---- |
| `sort` |
| `awk` |
| `find` |
| `id`, which tells the account of the person |

#### Scenario: The disk is of another kind

- **WHEN** a directory on the way lies on the disk of the Example
- **THEN** the launcher starts the installed program, or ends with exit status 1 and says how to make the disk keep owners

##### Example: disks

| Disk | Reported options | Started |
| ---- | ---------------- | ------- |
| the internal one | `apfs, local` | yes |
| the place for homes from a server, `map auto_home` | `autofs` | yes |
| a server with NFS | `nfs, nodev` | yes |
| `localhost`, `127.0.0.1` or `fuse-t` with NFS: a program on this computer | `nfs, nodev` | no |
| NFS without the name of a server | `nfs, nodev` | no |
| a server with SMB, with a space in its name | `smbfs, nodev` | no |
| a server with WebDAV | `webdav, nodev` | no |
| a server with AFP | `afpfs, nodev` | no |
| a disk with FAT | `msdos, local` | no |
| a disk with exFAT | `exfat, local` | no |
| a FUSE disk | `macfuse, nodev` | no |
| an external one | `hfs, local, noowners` | no |
| an external one | `hfs, noowners, local` | no |
| one that the system does not list | none | no |


<!-- @trace
source: idd-108-applications
updated: 2027-01-01
code:
  - Sources/Installing/Tool.swift
  - Sources/VPNCore/Command.swift
  - docs/security.md
  - Sources/CheVPNPackage/main.swift
  - Sources/Packaging/Release.swift
  - README.md
  - Tests/VPNCoreTests/PluginTests.swift
  - Sources/Installing/Links.swift
  - Sources/Packaging/Notices.swift
  - Sources/VPNCore/PulseCheck.swift
  - Sources/Packaging/BundleCheck.swift
  - CHANGELOG.md
  - Tests/PackagingTests/PackagingTests.swift
  - Sources/Packaging/Layout.swift
  - Package.swift
  - plugin/scripts/serve.sh
  - Makefile
-->


<!-- @trace
source: idd-108-fix1
updated: 2027-01-01
code:
  - Sources/CheVPNTunnel/main.swift
  - Sources/Packaging/Release.swift
  - scripts/check-version.sh
  - Sources/VPNCore/Command.swift
  - Package.swift
  - CHANGELOG.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/Packaging/Layout.swift
  - Tests/PackagingTests/InstallerTests.swift
  - Sources/Version/Version.swift
  - docs/security.md
  - Tests/VPNCoreTests/ProgramsTests.swift
  - Tests/PackagingTests/PackagingTests.swift
  - plugin/scripts/serve.sh
  - Tests/NativePulseTests/ChannelTests.swift
  - Tests/VPNCoreTests/PluginTests.swift
  - README.md
  - Sources/Installing/Installer.swift
  - Sources/Packaging/BundleCheck.swift
-->

---
### Requirement: The plugin holds the skill vpn-borrow

The plugin SHALL hold one skill, `vpn-borrow`, that says how an AI client borrows and returns a connection with the tools of the server. It SHALL list, as closed lists, what the client does by itself, what it asks first and what it does not do. It SHALL allow no tools beforehand, so that the permission settings of the person decide.

#### Scenario: The skill is read

- **WHEN** the file of the skill is read
- **THEN** it has the parts of the Example

##### Example: parts of the skill

| Part |
| ---- |
| the name `vpn-borrow` in the front matter, and no `allowed-tools` |
| the headings `直接做`, `先問` and `不做` |
| the sentence that the lists are closed |
| only names of tools the server lists |