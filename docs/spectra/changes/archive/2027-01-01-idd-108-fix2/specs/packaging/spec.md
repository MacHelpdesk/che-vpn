## MODIFIED Requirements

### Requirement: The application installs itself into one standard place

`che-vpn install` SHALL install the application that it is part of: into `/Applications`, or into `~/Applications` when Che VPN is there and not in `/Applications`. When `/Applications` holds a Che VPN of another account and `~/Applications` has one, the latter SHALL be the one that is updated. Two of the same account SHALL be refused, and both named with their versions; when `~/Applications` leads to `/Applications`, there is only one. An account that cannot write `/Applications` SHALL get no other place chosen for it; the message SHALL say how it can use its own copy. `make install` and the launcher of the plugin SHALL both install in this way and in no other.

It SHALL make the link `~/.local/bin/che-vpn` to the program in the application. A file there SHALL never be replaced, and a link only when it leads to `Contents/Helpers/che-vpn` in one of the two places, or to `~/.local/libexec/che-vpn/che-vpn`, where versions before 0.9.0 were. This SHALL be known before anything is changed. The home directory SHALL be written into the link as the launcher of the plugin reads it, taken apart at each byte that is a slash; without an absolute home directory other than `/` nothing SHALL be installed.

What is in the place of the application SHALL be exchanged only when it is a directory of this account, is signed as Che VPN and unchanged since, and has a version of three numbers. What the Finder adds to it, such as a colour, SHALL NOT count as a change. A newer version, or the same build, with each program in it the same, SHALL stay, and the link SHALL be made to it. The new one SHALL be copied into a directory of its own in the same folder, and be complete and checked there, before it takes the place of the old one in a single step. Nobody but the owner SHALL be able to change what is installed: rights to write of the group and of everyone, and all access rules, SHALL be taken away from the copy. A folder in which others can exchange what is there SHALL be refused: one that belongs to an account other than this one and the system, that an access rule lets someone else change, or that everyone or a group can write, unless each account can change only its own items there; a rule that cannot be read SHALL count as one that lets others; the group of the administrators SHALL be allowed in `/Applications` and nowhere else. From the beginning of the copy until the link is made, the signals HUP, INT, TERM and PIPE SHALL NOT end the installation. When the link cannot be made, the old application SHALL be put back; when that fails too, it SHALL be kept where it is, and the message SHALL name both places.

While a program from `Contents/MacOS` of the installed application runs, of this account or of the system, Che VPN is in use: a sign-in window is open or a connection is there. Then nothing SHALL be changed and the exit status SHALL be 75. The same SHALL hold for `Che VPN.app/Contents/MacOS` in the directory of any version before 0.9.0. This SHALL be looked at before anything is done, and once more after the exchange, because a program can be started meanwhile; the old application SHALL then be put back. A server for an AI client, which runs from `Contents/Helpers`, SHALL NOT count. A program that another account started SHALL NOT count either: the background service works only for the account that owns the application, so it is no connection, and otherwise any account could hold back every update.

One installation of an account at a time SHALL work; another one waits up to a minute for it and then refuses. The lock SHALL be free when the program that holds it has ended, however it ended. Its empty file `~/.local/bin/.che-vpn-install.lock` stays. After KILL a directory `.che-vpn-` and an identifier MAY stay in the folder; an installation that begins more than an hour later SHALL remove it, when it belongs to the account and nothing runs from it.

When the link no longer leads to the layout of the versions before 0.9.0, that layout SHALL be removed: the link `~/.local/libexec/che-vpn`, the lock file there, and each directory `che-vpn-build-` with sixteen hexadecimal digits from which nothing runs. One from which something runs SHALL stay until an installation or the start of a server finds that nothing does. Nothing else in `~/.local/libexec` SHALL be touched.

No executable check: whether macOS asks the person for the permission "App Management" when an application of the same publisher is exchanged, and that a connection goes on when the update waits, need a real installation in `/Applications`; they are looked at by hand before a release.

#### Scenario: The application is installed

- **WHEN** version 0.9.0 is installed, and the places hold what the Example says
- **THEN** it is in the place of the Example, a copy of the same build that only its owner can write; the link leads to it, nothing that was begun stays, and the source is still there

##### Example: where the application goes

| There before | Installed into |
| ------------ | -------------- |
| nothing | `/Applications` |
| an older version in `/Applications` | `/Applications` |
| an older version in `~/Applications` | `~/Applications` |
| another build of the same version in `/Applications` | `/Applications` |
| an older version in `~/Applications`, and one of another account in `/Applications` | `~/Applications`; the other one stays |
| an older version in `/Applications`, to which `~/Applications` leads | `/Applications` |
| the same application, with a program of an older build in it | `/Applications` |

##### Example: who can change what was installed

| Before | Installed |
| ------ | --------- |
| the build lets its group write | only the owner can write |
| the build has an access rule that lets everyone write, or the folder hands on one of its owner | no access rule |

#### Scenario: A version is there already

- **WHEN** version 0.9.0 is installed, and `/Applications` holds the version of the Example
- **THEN** that version stays, and the link leads to it

##### Example: versions that stay

| There |
| ----- |
| 1.0.0 |
| 0.10.0 |
| the same build |
| the application that is asked to install itself |

##### Example: an application with a colour

| There | Outcome |
| ----- | ------- |
| 0.8.9, to which the person gave a colour in the Finder | updated |

#### Scenario: The application cannot be installed

- **WHEN** the reason of the Example holds
- **THEN** the installation is refused with that reason, and everything is as before

##### Example: what an installation is refused for

| Reason |
| ------ |
| both places have one of this account |
| `/Applications` cannot be written, with an older version there or without |
| the one that is there belongs to another account |
| everyone, or a group that is not the administrators, can write `/Applications` |
| a group can write `~/Applications`, where Che VPN is |
| an access rule lets everyone add to `/Applications`, or remove from it |
| `/Applications` belongs to another account that is not the system |
| a file or a link is in the place of the application |
| the one that is there was changed after it was signed, is not signed, or is another application |
| the one that is there has no version of three numbers |
| the new application is damaged |
| macOS does not allow the exchange: the message names the setting "App 管理" |
| the place of the command holds a file, or a link that leads elsewhere |
| the link cannot be made after the exchange |
| no home directory is set |

##### Example: the old one cannot be put back

| Failure | Outcome |
| ------- | ------- |
| the link cannot be made, and the second exchange fails | refused; the new application is in the place, the old one in the directory that the message names |

#### Scenario: Che VPN is in use

- **WHEN** an older version is installed, and the program of the Example runs from it
- **THEN** the older one is exchanged or not, as the Example says, and the program runs on; when it has ended, the next installation goes on

##### Example: what counts as in use

| Program | Exchanged |
| ------- | --------- |
| `Contents/MacOS/che-vpn-login` | no, exit status 75, and no exchange was begun |
| `Contents/MacOS/che-vpn-tunnel` | no, exit status 75, and no exchange was begun |
| `Contents/Helpers/che-vpn` | yes |

##### Example: a version from before 0.9.0 in use

| Program in the directory of such a version | Exchanged |
| ------------------------------------------ | --------- |
| `Che VPN.app/Contents/MacOS/che-vpn-login` | no, exit status 75, and the link still leads there |
| `Che VPN.app/Contents/MacOS/che-vpn-tunnel` | no, exit status 75, and the link still leads there |

##### Example: whose programs count

| Started by | Counts |
| ---------- | ------ |
| this account | yes |
| the system | yes |
| another account | no |

#### Scenario: Che VPN is started during the installation

- **WHEN** the program of the Example starts at the moment of the Example
- **THEN** the exit status is 75, the older version is in its place again and the program runs on

##### Example: started between the look and the exchange

| Program | Started |
| ------- | ------- |
| `Contents/MacOS/che-vpn-login` of the older version | after the first look, before the exchange |

#### Scenario: A version from before 0.9.0 is there

- **WHEN** three versions are in `~/.local/libexec`, the server of an AI client runs from the second one, and version 0.9.0 is installed
- **THEN** the link of the command leads to the new application, and in `~/.local/libexec` there is what the Example says

##### Example: what is left of the old layout

| When | Left |
| ---- | ---- |
| after the installation | the directory of the second one, and what is not Che VPN's: `che-vpn-build-mine` and `other` |
| after the start of a server, when that one has ended | only what is not Che VPN's |

##### Example: the old layout stays as long as it is needed

| Situation |
| --------- |
| the link of the command still leads there |
| there is no link of the command |
| the installation is refused |

#### Scenario: Two installations at the same time

- **WHEN** another program holds the lock
- **THEN** the installation is as the Example says

##### Example: the second one waits

| The other program | The installation |
| ----------------- | ---------------- |
| ends while this one waits | goes on |
| does not end in time | refused, and nothing is changed |

#### Scenario: An installation was ended by force

- **WHEN** one was ended after the exchange and before the link was made
- **THEN** the next one does what the Example says

##### Example: what the next installation does

| Left | Next installation |
| ---- | ----------------- |
| the new application in its place, and the link leading to the old layout | makes the link to the application |
| a directory `.che-vpn-` and an identifier, more than an hour old | removes it |
| the same, younger | leaves it |
| another name that begins with `.che-vpn-` | leaves it |

##### Example: signals

| Signal | While |
| ------ | ----- |
| HUP, INT, TERM or PIPE | the new application is checked: not heard |
| HUP, INT, TERM or PIPE | it is exchanged: not heard |

#### Scenario: The home directory is written into the links

- **WHEN** the application is installed, an older version is in `~/Applications`, and the home directory is given in one of the forms of the Example, where `H` stands for its absolute path
- **THEN** the link of the command and the way to the application in it are written as the Example says, or nothing is installed and the message says that no home directory is set

##### Example: the home directory in the links

| Given | Written |
| ----- | ------- |
| `H` | `H` |
| `/H`, two slashes at the start | `/H` |
| `//H`, three slashes at the start | `H` |
| `H/` | `H` |
| `H//./a` | `H/a` |
| `H/a/../b` | `H/a/../b` |
| `H/./` and a name that begins with a combining accent | `H/` and that name |
| empty | refused |
| `H` without its first slash | refused |
| `.` | refused |
| `/` | refused |
| `//` | refused |

#### Scenario: Something is in the place of the command

- **WHEN** version 0.9.0 is installed and the link of the command holds the path of the Example
- **THEN** it is replaced or the installation is refused; what is refused stays as it was, and nothing is installed

##### Example: links that are replaced

| The link holds | Outcome |
| -------------- | ------- |
| `~/.local/libexec/che-vpn/che-vpn` | replaced |
| the same with two slashes at the start | replaced |
| `/Applications/Che VPN.app/Contents/Helpers/che-vpn` | replaced |
| `~/Applications/Che VPN.app/Contents/Helpers/che-vpn` | replaced |
| `/Applications/Che VPN.app/Contents/MacOS/che-vpn-login` | refused |
| `/Applications/Che VPN.app/Contents/Helpers/che-vpn/`, with a slash at the end | refused |
| `/Applications/Other.app/Contents/Helpers/che-vpn` | refused |
| `~/.local/libexec/che-vpn` | refused |
| `/usr/bin/true` | refused |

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
