# packaging Specification

## Purpose

How the programs of Che VPN are put together, checked and installed on this Mac, and how the archive of a release is made that the launcher of the Claude Code plugin accepts.

## Requirements

### Requirement: The layout is built and installed by a program of this repository

`che-vpn-package stage` SHALL put together the application `Che VPN.app`, which holds `che-vpn-login` and `che-vpn-tunnel` in `Contents/MacOS`, `che-vpn` in `Contents/Helpers`, the text of the licence, the notices of the packages and the description of the background service, sign each program under its own name for this Mac, or with the identity of a developer when one is given, check the layout, and keep it as `.build/che-vpn-build-` followed by sixteen hexadecimal digits of a digest over the names and contents, to which `.build/package` leads. It SHALL refuse programs that are older than one of their sources, and SHALL refuse when a module of a program has no source file to compare with. Each of the three programs SHALL answer `--version` with its name and the version of the application, and the check SHALL refuse one that does not. It SHALL print the path of `che-vpn` in the layout, and `make install` SHALL run that program with `install`. `check` SHALL look at the directory it is given and work in every directory, and a link SHALL NOT count as one of the three programs; `stage` and the steps of a release that use the sources or `.build` SHALL refuse when the current directory is not that of the sources.

`che-vpn` SHALL find the two other programs from where it is itself, through the link with which it was started: in the application, or, in a build that is not in an application, beside it. It SHALL look for them when it needs them, so that a server that was started before an update starts the programs of the version that is there now. A server of a version before 0.9.0 looks for the others beside the command, does not find them in the application, and cannot connect until its AI client is started again; the installation SHALL say so when one runs.

#### Scenario: The programs are staged

- **WHEN** the programs of this repository are staged
- **THEN** each place is as the Example says

##### Example: what is staged

| Place | Holds |
| ----- | ----- |
| `.build/che-vpn-build-` and the digest | `Che VPN.app`, and in it the three programs, the icon, the licence, the notices of the packages, the description, the description of the background service and the signature; nothing else |
| each of the three programs there | a signature for this Mac only, under its own name |
| the description of the application | macOS 15.0 as the oldest system |
| the description of the background service | the tunnel program of the application with `--service`, under the name that the sign-in program asks for, started only when it is asked for |
| `.build/package` | a link to that directory; no unfinished directory is left beside it |
| staged a second time | the same directory |
| the digest of a layout in which one name, or one byte of a file, is different | another one |
| the path that is printed | `che-vpn` in it; run there, it says its version |

#### Scenario: What was put together does not work

- **WHEN** programs are staged that can be put together and signed, but do not answer the check as Che VPN does
- **THEN** staging is refused and leaves nothing behind

##### Example: a layout that does not pass its check

| Programs | Outcome |
| -------- | ------- |
| all three print only a version | refused, no directory of a version and no `.build/package` |

#### Scenario: A source is newer than its program

- **WHEN** the programs are built as the Example says
- **THEN** staging is refused or goes on as the Example says

##### Example: programs older than their sources

| Programs | Staging |
| -------- | ------- |
| not built | refused |
| built after every source | goes on |
| a source of the helper changed after the build | refused |
| built, and a module has no source file, only a directory with the name of one, or no directory | refused |

#### Scenario: The layout is checked

- **WHEN** a directory without the three programs is checked
- **THEN** the check refuses it and names the missing program

##### Example: a layout that is not complete

| Layout | Check |
| ------ | ----- |
| an empty directory | refused: the program `che-vpn` is missing |

#### Scenario: A command is run outside the directory of the sources

- **WHEN** a command of the Example is run in an empty directory
- **THEN** it ends with exit status 1 and the reason of the Example

##### Example: where the commands work

| Command | Reason |
| ------- | ------ |
| `stage` | not the directory of the sources |
| `release-sign --identity -` | not the directory of the sources |
| `release-notarize --profile x` | not the directory of the sources |
| `release-finish` | not the directory of the sources |
| `check .` | what the check finds: the program `che-vpn` is missing |
| `release-verify missing.zip 0.4.0` | the archive cannot be read |
| `check . --products x` | the usage: `check` takes one directory |

#### Scenario: The command starts the other programs

- **WHEN** `che-vpn` is started through a link, and the link leads to the place of the Example
- **THEN** it finds the others as the Example says; when the link is led elsewhere meanwhile, it finds those there

##### Example: where the other programs are

| `che-vpn` is | The other two are |
| ------------ | ----------------- |
| in a build | beside it |
| in `Contents/Helpers` of `Che VPN.app` | in `Contents/MacOS` of the same application |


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
### Requirement: Only the login program reads the keychain

Of the sources of Che VPN, only those of `che-vpn-login` SHALL use the keychain. The check of a layout SHALL refuse a `che-vpn-tunnel` that can read the keychain and a `che-vpn-login` that cannot. It SHALL NOT judge `che-vpn` by what is linked into it: since version 1.0 the MCP library holds code that stores OAuth tokens in the keychain, which `che-vpn` never calls.

#### Scenario: The sources are searched for the keychain

- **WHEN** the sources of every program and library here are searched for the names of the keychain interface and of the token storage of the MCP library
- **THEN** only the sources of `che-vpn-login` have them

##### Example: names that are searched for

| Name | Where it may be |
| ---- | --------------- |
| `SecItem`, `SecKeychain`, `KeychainOAuthTokenStorage` | `Sources/CheVPNLogin` |
| `_SecItemCopyMatching`, the word that the check of a layout looks for | also `Sources/Packaging/BundleCheck.swift` |

---
### Requirement: A release is an archive the launcher accepts

`che-vpn-package release-sign` SHALL refuse programs that are not built for both arm64 and x86_64 before it signs anything, SHALL sign the three programs with the Developer ID of the publisher, each under the name the launcher asks for, with the hardened runtime and a time stamp, and SHALL send nothing away apart from the request for the time stamp. With the identity `-` it signs for this Mac only, so that the step can be tried without the certificate; the steps that follow SHALL refuse such a layout. `release-notarize` SHALL take a copy of the archive that no other step can reach, unpack it and check that the publisher signed each program in it, and only then send this same copy to the notary service; it SHALL stop unless the answer is that it was accepted. `release-finish` SHALL attach the ticket to the application, pack the layout again as `che-vpn-<version>-macos.zip` with `Che VPN.app` at its top, and SHALL check that archive as it will be downloaded: its names, that it holds only files and directories, its version, the requirement of the launcher for each program and the notarization of the application and of `che-vpn` and `che-vpn-tunnel` in it, and only then the layout, for which the programs are run. The check asks Apple, although the ticket is attached, and the answer can be missing there for some minutes: when the notarization cannot be found, `release-finish` SHALL say so once, with what codesign said, and look again after every 30 seconds, until 15 minutes have passed since the first lookup, before it refuses. The time of the lookups counts. `release-verify` SHALL NOT wait. Only an archive that passed SHALL come into `.build/dist`, together with a file `.sha256` that holds its SHA-256 and its name; when the check fails, or the archive cannot take its place there, that directory SHALL hold what it held before; when the sum cannot follow, the archive SHALL be taken away again, and the message SHALL say so when that is not possible either. Nothing that is there SHALL be exchanged: when something has the name of the archive or of its sum already, `release-finish` SHALL refuse before it does anything and name it. So at no moment does a sum lie beside an archive it does not belong to. `release-verify` SHALL do the same check on an archive and a version that it is given; it needs the network, but no certificate. Only one of the three commands SHALL work at a time in a project, because they share a directory; a second one SHALL refuse. `release-sign` and `release-finish` SHALL sign, attach the ticket and pack in a directory with a name of its own, so that a tool that a killed step left running does not reach what the next one works on. The value of an option SHALL be taken as a value also when it looks like an option. The values the maintainer gives to make SHALL reach these commands as they are: neither make nor the shell SHALL read a quote, a `$` or a backquote in them. Blanks at the start of a value given as `NAME=value` are taken away by make itself, before this Makefile sees them; in the environment they are kept.

No executable check: making an archive that passes needs the certificate and the account of the publisher; the maintainer does it once for each release, and `release-finish` checks the result. Checking one that is published needs neither, but the network, so it is not a test either: `release-verify` passed for the archive of version 0.4.0 on 2026-12-21, in the layout of that time; archives from before 0.9.0 are refused now. The tests stand in for the publisher and for Apple where the Examples below need an archive or an answer that is accepted.

#### Scenario: The programs are signed

- **WHEN** a program is signed for this Mac or for a release
- **THEN** codesign is given the arguments of the Example, and the signatures in the layout have the runtime of the Example

##### Example: how the programs are signed

| For | Arguments | Hardened runtime |
| --- | --------- | ---------------- |
| this Mac | `--force --sign - --identifier <name>` | no |
| a release | `--force --sign <identity> --identifier <name> --options runtime --timestamp` | yes |

#### Scenario: The names in the archive are checked

- **WHEN** an archive has the names of the Example
- **THEN** it is accepted or refused as the Example says

##### Example: names in the archive of a release

| Names | Accepted |
| ----- | -------- |
| `Che VPN.app/` and files in it | yes |
| `Che VPN.app/` alone | yes |
| `Che VPN.app/` and `che-vpn` beside it | no |
| none | no |
| `Che VPN.app/` and an empty name | no |
| an extra file `README` | no |
| `./Che VPN.app/` | no |
| `Che VPN.app/` and `__MACOSX/._Che VPN.app` | no |
| a name with `..` | no |
| `/Che VPN.app/` | no |
| `Che VPN.app/` and `CHE VPN.app/` | no |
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
| another step runs in the same project | refused, and nothing is done |
| the identity is the text `--products` | taken as the identity; the programs are looked for where the option `--products` says |
| the notary service answers `status: Accepted` | `release-notarize` goes on |
| the notary service answers `status: Accepted`, and its program fails | `release-notarize` refuses |
| the notary service answers `status: Invalid` | `release-notarize` refuses |
| the answer names `status: Accepted` in a message, and the status is `In Progress` | `release-notarize` refuses |

#### Scenario: An archive is checked

- **WHEN** an archive has the flaw of the Example, and its programs would leave a mark when they are run
- **THEN** the check refuses it for the reason of the Example, and there is no mark

##### Example: what an archive is refused for

| Flaw | Reason |
| ---- | ------ |
| another name beside the application | a name the launcher does not accept |
| a link in the application | not only files and directories |
| another version | the version |
| signed for this Mac only | the requirement of the launcher |
| signed as asked, and not notarized | the notarization |

#### Scenario: The layout is packed

- **WHEN** a layout is packed and a file in it has an extended attribute
- **THEN** the archive holds the names of the Example

##### Example: what is at the top of an archive

| At the top | Other names |
| ---------- | ----------- |
| `Che VPN.app` | all of them in the application, and accepted by the launcher; none for the attribute |

#### Scenario: Programs of someone else are to be notarized

- **WHEN** the archive to send holds programs of the Example
- **THEN** the outcome is the one of the Example

##### Example: what is sent to the notary service

| Programs | Sent |
| -------- | ---- |
| signed for this Mac only | no; refused before the notary service is asked, and none of them is run |
| signed by the publisher, and the archive in the shared directory is exchanged after the check | what was checked |

#### Scenario: The notarization cannot be looked up yet

- **WHEN** the last step looks for the notarization, and it is missing as often as the Example says
- **THEN** the step waits and ends as the Example says

##### Example: how long the last step waits

| Lookups without it | Each lookup takes | Waits of 30 seconds | Outcome |
| ------------------ | ----------------- | ------------------- | ------- |
| 0 | no time | 0 | goes on |
| 6 | no time | 6 | goes on |
| 30 | no time | 30 | goes on |
| all | no time | 30 | refused, with what codesign said |
| all | 90 seconds | 7 | refused, with what codesign said |

#### Scenario: A published archive is checked while the notarization cannot be looked up

- **WHEN** `release-verify` checks an archive, and the notarization cannot be found
- **THEN** it refuses after one lookup

#### Scenario: A step of a release is killed

- **WHEN** the first or the last step is run after one that did not end by itself
- **THEN** it works in another directory; the first step puts the signed layout in its place only when it has passed the check, and the last one leaves that layout as it was

#### Scenario: The last step ends

- **WHEN** `.build/dist` holds the archive of another version and its sum, and the last step ends as the Example says
- **THEN** the directory holds what the Example says

##### Example: what is in the directory of the releases

| The new archive | The directory |
| --------------- | ------------- |
| is not signed by the publisher | what was there, unchanged; no program was run |
| passed | what was there, and the archive that was checked with its own sum |
| passed, but a file, a directory or a link with the name of the archive or of its sum is there already | what was there, unchanged; the ticket was not asked for |

#### Scenario: The maintainer gives values to make

- **WHEN** `make release-sign DEVELOPER_ID=…` or `make release-notarize NOTARY_PROFILE=…` is run with the value of the Example
- **THEN** the command gets exactly this value as one argument, and nothing in it is run

##### Example: the values of the maintainer

| Value | Outcome |
| ----- | ------- |
| `Developer ID Application: A B (ABC)` | handed on |
| `a"; touch leaked; "` | handed on |
| `` `touch leaked` `` | handed on |
| `a'b` | handed on |
| `a$b$(HOME)` | handed on |
| empty | refused, and the message names the variable |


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
### Requirement: The layout holds the licences of the packages it is built with

The application SHALL hold a file `THIRD-PARTY-NOTICES.txt` with the licences and notices of every package that `Package.resolved` pins: for each its name, its version, its address, and the unchanged text of each file in its sources that is named `LICENSE`, `LICENCE`, `NOTICE` or `COPYING`, in any case, alone or followed by `-`, `_` or `.` and more, or `LICENSES` or `LICENCES`, alone or with `.txt` or `.md`, and of each file below a directory with one of these four names for licences, the ones at the top first. Hidden files do not count. After them come the files in `Resources/notices/` and the name of the package, for code of others that a package holds without its licence. The file SHALL be written anew for every layout, from the sources in `.build/checkouts`; that the programs were built from them is not checked. Packaging SHALL stop when `Package.resolved` cannot be read, when the sources of a package are not of the pinned revision, when they hold no licence of the package itself, which is one of these files at their top or below a directory for licences there and is neither a notice nor a readme, when one of these files is not a regular file, and when `Resources/notices` names a package that is not pinned. A package that no program links is named as well.

#### Scenario: The notices are written

- **WHEN** three packages are pinned, and their sources and `Resources/notices` hold the files of the Example
- **THEN** the notices name the packages, in the order of their names, with the files of the Example in this order

##### Example: what the notices hold

| Package | Files with the licence or a notice | Not in the notices |
| ------- | ---------------------------------- | ------------------ |
| alpha | `Licence-MIT` | `Sources/licenses.swift`, `.hidden/LICENSE` |
| beta | `LICENSE.txt`, `NOTICE.txt`, `Sources/C/LICENSE`, and `part.txt` of `Resources/notices/beta` | `README` |
| gamma | `LICENSES/MIT.txt`, `LICENSES/deps/z.txt` | |

#### Scenario: The notices cannot be written

- **WHEN** a layout is made with the flaw of the Example
- **THEN** the packaging refuses

##### Example: what stops the packaging

| Flaw |
| ---- |
| no pins |
| no sources |
| another version |
| no licence |
| only a notice |
| only the licence of code in it |
| only a notice among the licences |
| a link in place of the licence |
| a text of a package that is gone |

---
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

<!-- @trace
source: idd-108-fix2
updated: 2027-01-01
code:
  - Sources/Installing/Installer.swift
  - Tests/PackagingTests/InstallerTests.swift
-->