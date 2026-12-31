## MODIFIED Requirements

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
