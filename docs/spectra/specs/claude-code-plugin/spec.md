# claude-code-plugin Specification

## Purpose

The Claude Code plugin of Che VPN: what it contains, which program its launcher starts, and what a downloaded release has to pass before it is installed.

## Requirements

### Requirement: The plugin names the version of the program it belongs to

The directory `plugin/` SHALL be a Claude Code plugin named `che-vpn` whose version is the version of the program in the same commit. It SHALL define one MCP server over standard input and output that runs the launcher, SHALL pass no environment variables to it, and SHALL have no `bin/` directory.

#### Scenario: The files of the plugin are read

- **WHEN** the manifest and the MCP configuration are read
- **THEN** they have the values of the Example

##### Example: contents of the plugin

| Item | Value |
| ---- | ----- |
| name | `che-vpn` |
| version | the version `che-vpn --version` prints |
| MCP servers | one, `vpn` |
| command | `/bin/bash` with the single argument `${CLAUDE_PLUGIN_ROOT}/scripts/serve.sh` |
| environment | none |
| `bin/` directory | none |

---
### Requirement: The launcher starts a program that is new enough

The launcher SHALL read the version of the program at `~/.local/bin/che-vpn`. When it is the version of the plugin or a newer one, the launcher SHALL start it as the MCP server and download nothing. When there is none, or an older one, the launcher SHALL install the release of the version of the plugin and start that. Versions SHALL be compared number by number. Nothing but the server SHALL write to standard output, which belongs to the MCP protocol; what a tool of the launcher prints goes to standard error.

#### Scenario: Claude Code starts the MCP server

- **WHEN** the launcher of plugin version 0.4.0 runs
- **THEN** it downloads or not, and starts the version of the Example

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
| macOS 13.7 | macOS 14 |
| the administrator `root` | the administrator |
| the version of the plugin is not three numbers | the version of the plugin |

---
### Requirement: A release is installed only after every check

Before it installs a release the launcher SHALL check that the archive contains only the program `che-vpn` and the application `Che VPN.app`, without links and without names that lead out of the directory; that the three programs are present; that each carries a Developer ID signature of the publisher's team `6W377FS7BS` under its own identifier; that the program and the application are notarized; and that both the program and the application are of the version that was asked for, because an older part can carry a good signature too. Nobody but the owner SHALL be able to change an installed file: the permissions in the archive are covered by no signature and SHALL NOT be kept. The download SHALL use HTTPS only. When a check fails, the launcher SHALL end with exit status 1, SHALL start no program, an older installed one included, SHALL leave the installation as it was, SHALL remove what it downloaded, and SHALL say what failed and where the manual installation is described. There SHALL be no setting that skips a check, and personal settings of the tools the launcher uses SHALL NOT change what a check sees.

No executable check: that the release of the publisher passes these checks needs a signed and notarized release, which the third part of issue #2 creates; that the address of the download is the HTTPS address of this repository, that the settings file of `curl` is not read and that no setting of its own skips a check is reviewed by reading plugin/scripts/serve.sh.

#### Scenario: A release does not pass

- **WHEN** version 0.3.2 is installed and the release has the flaw of the Example
- **THEN** the launcher ends with exit status 1 and version 0.3.2 stays installed and is not started

##### Example: refused releases

| Flaw |
| ---- |
| the download fails |
| the file is not an archive |
| the archive has an extra file |
| a program is a link |
| a name leads out of the directory |
| a program is missing |
| the program is of another version |
| the application is of another version |
| not signed by the publisher |
| signed, but not notarized |

#### Scenario: The signatures are checked

- **WHEN** the launcher checks a release
- **THEN** it asks for the identity of the Example for each program

##### Example: identity of the programs

| Program | Identifier | Team | Notarization checked |
| ------- | ---------- | ---- | -------------------- |
| `che-vpn` | `org.psychquant.che-vpn.cli` | `6W377FS7BS` | yes |
| `Che VPN.app` | `org.psychquant.che-vpn.login` | `6W377FS7BS` | yes |
| `che-vpn-tunnel` inside the application | `org.psychquant.che-vpn.tunnel` | `6W377FS7BS` | with the application |

#### Scenario: The archive carries permissions of its own

- **WHEN** a file in the archive has the permissions of the Example
- **THEN** the installed file and every directory have permissions that let only the owner write

##### Example: permissions of the installed files

| File in the archive | Installed file | Directories |
| ------------------- | -------------- | ----------- |
| 4755 | 755 | 755 |
| 777, its directory too | 755 | 755 |
| 666 | 644 | 755 |
| 700 | 755 | 755 |

#### Scenario: The person has settings that change the tools

- **WHEN** the environment has a setting of the Example
- **THEN** a good release is installed and a release with a name that leads out of the directory is refused, as without the setting

##### Example: settings of the person that change the tools

| Environment |
| ----------- |
| `GREP_OPTIONS=-x` |
| `GREP_OPTIONS=-v` |
| `UNZIP=-:` |
| `UNZIPOPT=-:` |
| `ZIPINFO=-h` |
| `GREP_OPTIONS=-x` and `UNZIP=-:` |

#### Scenario: The installation is interrupted

- **WHEN** the launcher gets a signal while it downloads
- **THEN** it ends at once, starts nothing and leaves the installation as it was

##### Example: an installation is interrupted

| Signal | Left behind | After the next installation |
| ------ | ----------- | --------------------------- |
| TERM | nothing | nothing |
| INT | nothing | nothing |
| HUP | nothing | nothing |
| KILL | its download directory | nothing; the download directory of a launcher that still runs is kept |

---
### Requirement: The launcher replaces only what Che VPN installed

The launcher SHALL use the layout of `make install`: a directory `che-vpn-build-` followed by sixteen hexadecimal digits in `~/.local/libexec`, the link `~/.local/libexec/che-vpn` to it, and the link `~/.local/bin/che-vpn` to the program. It SHALL replace these two links only when they are missing or point to such an installation, and SHALL decide this before it downloads anything. A directory of the same name that exists already SHALL pass the same checks of signatures and versions before it is used, and SHALL be refused when it is a link or when another account owns or can write anything in it. When two launchers install at the same time, both SHALL start a sound installation, and a newer version that the other one installed SHALL stay.

#### Scenario: Something else is in the place of a link

- **WHEN** the launcher has to install and one of the two places holds what the Example lists
- **THEN** it ends with exit status 1, downloads nothing and leaves that item as it is

##### Example: files that belong to someone else

| Place | What is there |
| ----- | ------------- |
| `~/.local/bin/che-vpn` | a file |
| `~/.local/bin/che-vpn` | a link to another directory |
| `~/.local/libexec/che-vpn` | a directory |
| `~/.local/libexec/che-vpn` | a link to another directory |
| `~/.local/libexec/che-vpn` | a link that starts like a build directory and leads out of it |

#### Scenario: The directory of the release is there already

- **WHEN** the release was unpacked before and the links are missing
- **THEN** the directory is used only when it passes the checks

##### Example: the directory of the release exists already

| Directory | Result |
| --------- | ------ |
| passes the checks | the links are made and the program is started |
| not signed by the publisher | exit status 1, no links, the directory is left for the person to look at |
| the program is of another version | the same |
| the application is of another version | the same |
| other accounts can write a file in it | the same |
| is a link to another directory | the same |

#### Scenario: Two launchers install at the same time

- **WHEN** another launcher completes an installation after this one has checked its download and before it puts it in place
- **THEN** the version of the Example is started and the installation holds no second copy

##### Example: two launchers install at the same time

| The other launcher installed | Started |
| ---------------------------- | ------- |
| the same version | that version |
| a newer version | the newer version |
