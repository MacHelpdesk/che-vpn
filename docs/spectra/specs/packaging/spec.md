# packaging Specification

## Purpose

How the programs of Che VPN are put together, checked and installed on this Mac, and how the archive of a release is made that the launcher of the Claude Code plugin accepts.

## Requirements

### Requirement: The layout is built and installed by a program of this repository

`che-vpn-package stage` SHALL put the program `che-vpn` beside the application `Che VPN.app`, which holds `che-vpn-login`, `che-vpn-tunnel`, the text of the licence, the notices of the packages and the description of the background service, sign each under its own name for this Mac, or with the identity of a developer when one is given, check the layout, and keep it as `.build/che-vpn-build-` followed by sixteen hexadecimal digits of a digest over the names and contents, to which `.build/package` leads. It SHALL refuse programs that are older than one of their sources, and SHALL refuse when a module of a program has no source file to compare with. `stage --install` SHALL copy the layout to `~/.local/libexec`, and make the link `~/.local/libexec/che-vpn` to it and the link `~/.local/bin/che-vpn` to the program in it. Both links SHALL be known to be free for that before anything is changed, and the copy SHALL be complete and checked before it comes to the place of a version. The link of the command SHALL be made before the link of the version is exchanged, so that the version in use stays when it cannot be made. A copy that an interrupted installation left SHALL be removed by one that begins at least an hour later, and by none before that: the time counts from the installation, whenever the layout was built. The home directory SHALL be written into the links as the launcher of the plugin reads it, taken apart at each byte that is a slash; without an absolute home directory other than `/` nothing SHALL be installed. A file SHALL never be replaced by a link, and a link only when it was made by an installation of Che VPN: the link of the version leads to `che-vpn-build-` and exactly sixteen hexadecimal digits in `~/.local/libexec`, the link of the command to the program behind the link of the version. `check` SHALL look at the directory it is given and work in every directory, and a link SHALL NOT count as one of the three programs; `stage` and the steps of a release that use the sources or `.build` SHALL refuse when the current directory is not that of the sources.

#### Scenario: The programs are staged and installed

- **WHEN** the programs of this repository are staged and the result is installed into an empty home directory
- **THEN** each place is as the Example says

##### Example: what is staged and installed

| Place | Holds |
| ----- | ----- |
| `.build/che-vpn-build-` and the digest | `che-vpn`, and in `Che VPN.app` the two other programs, the icon, the licence, the notices of the packages, the description, the description of the background service and the signature; nothing else |
| each of the three programs there | a signature for this Mac only, under its own name |
| the description of the application | macOS 15.0 as the oldest system |
| the description of the background service | the tunnel program of the application with `--service`, under the name that the sign-in program asks for, started only when it is asked for |
| `.build/package` | a link to that directory; no unfinished directory is left beside it |
| staged a second time | the same directory |
| the digest of a layout in which one name, or one byte of a file, is different | another one |
| `~/.local/libexec`, after `stage --install` | a copy with the same digest, and the link `che-vpn` to it |
| `~/.local/bin/che-vpn` | a link to `~/.local/libexec/che-vpn/che-vpn`; run through it, the program says its version |

#### Scenario: What was put together does not work

- **WHEN** programs are staged that can be put together and signed, but do not answer the check as Che VPN does
- **THEN** staging is refused and leaves nothing behind

##### Example: a layout that does not pass its check

| Programs | Outcome |
| -------- | ------- |
| all three print only a version | refused, no directory of a version and no `.build/package` |

#### Scenario: The home directory is written into the links

- **WHEN** a layout is installed and the home directory is given in one of the forms of the Example, where `H` stands for its absolute path
- **THEN** both links are written as the Example says, or nothing is installed and the message says that no home directory is set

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

#### Scenario: Something is in the place of a link

- **WHEN** a layout is installed and the place of the Example holds something already
- **THEN** the outcome is the one of the Example; what is refused stays as it was, and no unfinished link stays behind

##### Example: links that are replaced

`BASE` stands for `~/.local/libexec`.

| Place | There already | Outcome |
| ----- | ------------- | ------- |
| the link of the version | nothing | made |
| the link of the version | a link to `BASE/che-vpn-build-0123456789abcdef` | replaced |
| the link of the version | a link to `BASE/che-vpn-build-0123456789abcdef/`, with a slash at the end | refused |
| the link of the version | a link to `BASE/che-vpn-build-backup` | refused |
| the link of the version | a link to `BASE/che-vpn-build-0123456789abcde`, one digit less | refused |
| the link of the version | a link to `BASE/che-vpn-build-0123456789ABCDEF`, capital letters | refused |
| the link of the version | a link to `/usr/local/che-vpn-build-0123456789abcdef` | refused |
| the link of the version | a link to `/usr/bin/true` | refused |
| the link of the version | a file | refused |
| the link of the command | nothing | made |
| the link of the command | a link to `BASE/che-vpn/che-vpn` | made again |
| the link of the command | a link to `/usr/bin/true` | refused |
| the link of the command | a file | refused |

#### Scenario: An installation is refused on the way

- **WHEN** a version is installed and active, and another one is installed for which the reason of the Example holds
- **THEN** the installation is refused, the version in use is the same, and `~/.local` holds what it held before; a complete copy of the new version can be there as well

##### Example: what a refused installation leaves

| Reason |
| ------ |
| the place of the command holds a file |
| the copy does not pass the check |
| nothing can be written where the command goes |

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

`che-vpn-package release-sign` SHALL refuse programs that are not built for both arm64 and x86_64 before it signs anything, SHALL sign the three programs with the Developer ID of the publisher, each under the name the launcher asks for, with the hardened runtime and a time stamp, and SHALL send nothing away apart from the request for the time stamp. With the identity `-` it signs for this Mac only, so that the step can be tried without the certificate; the steps that follow SHALL refuse such a layout. `release-notarize` SHALL take a copy of the archive that no other step can reach, unpack it and check that the publisher signed each program in it, and only then send this same copy to the notary service; it SHALL stop unless the answer is that it was accepted. `release-finish` SHALL attach the ticket to the application, pack the layout again as `che-vpn-<version>-macos.zip` with `che-vpn` and `Che VPN.app` at its top, and SHALL check that archive as it will be downloaded: its names, that it holds only files and directories, its version, the requirement of the launcher for each program and the notarization of `che-vpn` and of the application, and only then the layout, for which the programs are run. The ticket of `che-vpn` cannot be attached and can be missing at Apple for some minutes after the answer: when the notarization cannot be found, `release-finish` SHALL say so once, with what codesign said, and look again after every 30 seconds, until 15 minutes have passed since the first lookup, before it refuses. The time of the lookups counts. `release-verify` SHALL NOT wait. Only an archive that passed SHALL come into `.build/dist`, together with a file `.sha256` that holds its SHA-256 and its name; when the check fails, or the archive cannot take its place there, that directory SHALL hold what it held before; when the sum cannot follow, the archive SHALL be taken away again, and the message SHALL say so when that is not possible either. Nothing that is there SHALL be exchanged: when something has the name of the archive or of its sum already, `release-finish` SHALL refuse before it does anything and name it. So at no moment does a sum lie beside an archive it does not belong to. `release-verify` SHALL do the same check on an archive and a version that it is given; it needs the network, but no certificate. Only one of the three commands SHALL work at a time in a project, because they share a directory; a second one SHALL refuse. `release-sign` and `release-finish` SHALL sign, attach the ticket and pack in a directory with a name of its own, so that a tool that a killed step left running does not reach what the next one works on. The value of an option SHALL be taken as a value also when it looks like an option. The values the maintainer gives to make SHALL reach these commands as they are: neither make nor the shell SHALL read a quote, a `$` or a backquote in them. Blanks at the start of a value given as `NAME=value` are taken away by make itself, before this Makefile sees them; in the environment they are kept.

No executable check: making an archive that passes needs the certificate and the account of the publisher; the maintainer does it once for each release, and `release-finish` checks the result. Checking one that is published needs neither, but the network, so it is not a test either: `release-verify` passed for the archive of version 0.4.0 on 2026-12-21. The tests stand in for the publisher and for Apple where the Examples below need an archive or an answer that is accepted.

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
| `che-vpn`, `Che VPN.app/` and files in it | yes |
| `che-vpn` alone | yes |
| none | no |
| `che-vpn` and an empty name | no |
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
| another name beside the two items | a name the launcher does not accept |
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
| `che-vpn` and `Che VPN.app` | all of them in the application, and accepted by the launcher; none for the attribute |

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
