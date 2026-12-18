# packaging Specification

## Purpose

How the programs of Che VPN are put together, checked and installed on this Mac, and how the archive of a release is made that the launcher of the Claude Code plugin accepts.

## Requirements

### Requirement: The layout is built and installed by a program of this repository

`che-vpn-package stage` SHALL put the program `che-vpn` beside the application `Che VPN.app`, which holds `che-vpn-login` and `che-vpn-tunnel`, sign each under its own name for this Mac, check the layout, and keep it as `.build/che-vpn-build-` followed by sixteen hexadecimal digits of a digest over the names and contents, to which `.build/package` leads. It SHALL refuse programs that are older than one of their sources. `stage --install` SHALL copy the layout to `~/.local/libexec`, and make the link `~/.local/libexec/che-vpn` to it and the link `~/.local/bin/che-vpn` to the program in it. The home directory SHALL be written into the links as the launcher of the plugin reads it. A file SHALL never be replaced by a link, and a link only when it was made by an installation of Che VPN.

No executable check: that the staged layout has the same contents as the Python script produced was compared once when the script was replaced (the same digest, 49aaf35cc7bec175), and is not a test.

#### Scenario: The home directory is written into the links

- **WHEN** the environment gives the home directory in one of the forms of the Example
- **THEN** it is written as the Example says

##### Example: the home directory in the links

| Given | Written |
| ----- | ------- |
| `/Users/a` | `/Users/a` |
| `//Users/a` | `//Users/a` |
| `///Users/a` | `/Users/a` |
| `/Users/a/` | `/Users/a` |
| `/Users//a/./b` | `/Users/a/b` |
| `/Users/a/../b` | `/Users/a/../b` |
| `/` | `/` |
| `//` | `//` |

#### Scenario: A link is in the way

- **WHEN** a link is made where the Example says something is already
- **THEN** the outcome is the one of the Example, and no unfinished link stays behind

##### Example: links that are replaced

| There already | Outcome |
| ------------- | ------- |
| nothing | the link is made |
| a link to a directory `che-vpn-build-…` | replaced |
| a link to another place | refused, and it stays |
| a file | refused, and it stays |

#### Scenario: A source is newer than its program

- **WHEN** the programs are built as the Example says
- **THEN** staging is refused or goes on as the Example says

##### Example: programs older than their sources

| Programs | Staging |
| -------- | ------- |
| not built | refused |
| built after every source | goes on |
| a source of the helper changed after the build | refused |

#### Scenario: The layout is checked

- **WHEN** a directory without the three programs is checked
- **THEN** the check refuses it and names the missing program

##### Example: a layout that is not complete

| Layout | Check |
| ------ | ----- |
| an empty directory | refused: the program `che-vpn` is missing |

---
### Requirement: A release is an archive the launcher accepts

`che-vpn-package release-sign` SHALL refuse programs that are not built for both arm64 and x86_64 before it signs anything, SHALL sign the three programs with the Developer ID of the publisher, each under the name the launcher asks for, with the hardened runtime and a time stamp, and SHALL send nothing away apart from the request for the time stamp. `release-notarize` SHALL send one archive of the whole layout to the notary service and SHALL stop unless the answer is that it was accepted. `release-finish` SHALL attach the ticket to the application, pack the layout again as `che-vpn-<version>-macos.zip` with `che-vpn` and `Che VPN.app` at its top, and SHALL check that archive as it will be downloaded: its names, that it holds only files and directories, its version, the requirement of the launcher for each program and the notarization of `che-vpn` and of the application, and only then the layout, for which the programs are run.

No executable check: signing with the Developer ID, the notary service and the ticket need the certificate and the account of the publisher. They are run once by the maintainer for each release, and `release-finish` checks the result.

#### Scenario: The programs are signed

- **WHEN** a program is signed for this Mac or for a release
- **THEN** codesign is given the arguments of the Example

##### Example: how the programs are signed

| For | Arguments |
| --- | --------- |
| this Mac | `--force --sign - --identifier <name>` |
| a release | `--force --sign <identity> --identifier <name> --options runtime --timestamp` |

#### Scenario: The names in the archive are checked

- **WHEN** an archive has the names of the Example
- **THEN** it is accepted or refused as the Example says

##### Example: names in the archive of a release

| Names | Accepted |
| ----- | -------- |
| `che-vpn`, `Che VPN.app/` and files in it | yes |
| `che-vpn` alone | yes |
| none | no |
| an extra file `README` | no |
| `./che-vpn` | no |
| `__MACOSX/._che-vpn` | no |
| a name with `..` | no |
| `/che-vpn` | no |
| `che-vpn` and `CHE-VPN` | no |
| two names in the application that differ only in capital letters | no |
| one name as a file and as a directory | no |
| a name with characters outside ASCII | no |

#### Scenario: The check uses the words of the launcher

- **WHEN** the requirement, the team, the three names and the name of the archive are compared with plugin/scripts/serve.sh
- **THEN** they are the same

##### Example: what the launcher asks of a release

| Value | In the launcher | In the packaging |
| ----- | --------------- | ---------------- |
| team | `TEAM` | the same |
| requirement for each of the three names | `requirement <name>` | the same text |
| archive of version 0.4.0 | `che-vpn-0.4.0-macos.zip`, as `download` asks for it | the same |

#### Scenario: A release cannot be made or published

- **WHEN** the Example holds
- **THEN** the step stops as the Example says

##### Example: what a release is refused for

| What | Outcome |
| ---- | ------- |
| the programs are built for one kind of Mac only | `release-sign` refuses, and nothing was signed |
| the unpacked archive holds a link | not only files and directories: refused |
| the notary service answers `status: Accepted` | accepted |
| the notary service answers `status: Invalid` | not accepted |
| the answer names `status: Accepted` in a message, and the status is `In Progress` | not accepted |
