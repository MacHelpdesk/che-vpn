## MODIFIED Requirements

### Requirement: A release is installed only after every check

Before it installs a release the launcher SHALL check that the archive contains only the application `Che VPN.app`, without links, with names made only of ASCII letters, digits, the space and the characters `.`, `_`, `+` and `-`, without a part `.` or `..`, and without a name that stands for two items, capital and small letters being the same; that the four programs are present; that each carries a Developer ID signature of the publisher's team `6W377FS7BS` under its own identifier; that the application is notarized, and so are `che-vpn`, `che-vpn-tunnel` and `che-vpn-wireguard` in it; and that the application and all four programs, each asked with `--version`, are of the version that was asked for. The signature of the application says of the programs in it only who made them, so an older one of the publisher in it passes every check of signatures; one of them later runs with administrator rights. A program that does not answer SHALL count as one of another version. It SHALL do all this in a directory for temporary files that only the account can use, before anything of the release is run. Nobody but the owner SHALL be able to change an installed file, and the four programs SHALL be executable: the permissions in the archive are covered by no signature and SHALL NOT be kept. The download SHALL use HTTPS only. A check that cannot be done to its end counts as failed, also when it printed something that looks like a good result. When a check fails, the launcher SHALL end with exit status 1, SHALL start no program, an older installed one included, SHALL leave the installation as it was, SHALL remove what it downloaded and SHALL say what failed, where the manual installation is described, and that it needs a Swift toolchain. There SHALL be no setting of the launcher that skips a check, and neither personal settings of the tools the launcher uses nor functions and start files of the shell in the environment SHALL change what a check sees.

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
| `che-vpn-wireguard` is of another version |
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
| `che-vpn-wireguard` inside the application | `org.psychquant.che-vpn.wireguard` | `6W377FS7BS` | yes |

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
