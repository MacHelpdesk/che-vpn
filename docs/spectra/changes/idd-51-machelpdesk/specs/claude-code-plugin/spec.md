## MODIFIED Requirements

### Requirement: A release is installed only after every check

Before it installs a release the launcher SHALL check that the archive contains only the program `che-vpn` and the application `Che VPN.app`, without links, with names made only of ASCII letters, digits, the space and the characters `.`, `_`, `+` and `-`, without a part `.` or `..`, and without a name that stands for two items, capital and small letters being the same; that the three programs are present; that each carries a Developer ID signature of the publisher's team `6W377FS7BS` under its own identifier; that the program and the application are notarized; and that both the program and the application are of the version that was asked for, because an older part can carry a good signature too. Nobody but the owner SHALL be able to change an installed file, and the three programs SHALL be executable: the permissions in the archive are covered by no signature and SHALL NOT be kept. The download SHALL use HTTPS only. A check that cannot be done to its end counts as failed, also when it printed something that looks like a good result. When a check fails, the launcher SHALL end with exit status 1, SHALL start no program, an older installed one included, SHALL leave the installation as it was, SHALL remove what it downloaded, also when it was moved to its place already and is not active, (the directories `~/.local/bin` and `~/.local/libexec` MAY stay, empty) and SHALL say what failed, where the manual installation is described, and that it needs a Swift toolchain. There SHALL be no setting of the launcher that skips a check, and neither personal settings of the tools the launcher uses nor functions and start files of the shell in the environment SHALL change what a check sees.

No executable check: that a release of the publisher passes these checks is not a test of this repository, because it needs the network: whether `che-vpn`, which is not in an application, is notarized is looked up at Apple (#36). It needs no certificate, and anybody can ask it of a published release: `che-vpn-package release-verify <archive> <version>` does so with the requirement of the launcher. It passed for the archive of version 0.4.0 as downloaded from GitHub on 2026-12-21. On 2026-12-18 the launcher, unchanged, downloaded that release into an empty home directory, installed it, and the server answered.

#### Scenario: A release does not pass

- **WHEN** version 0.3.2 is installed and the release has the flaw of the Example
- **THEN** the launcher ends with exit status 1 and version 0.3.2 stays installed and is not started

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
| a program is missing |
| the program is of another version |
| the application is of another version |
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
| `che-vpn` | `org.psychquant.che-vpn.cli` | `6W377FS7BS` | yes |
| `Che VPN.app` | `org.psychquant.che-vpn.login` | `6W377FS7BS` | yes |
| `che-vpn-tunnel` inside the application | `org.psychquant.che-vpn.tunnel` | `6W377FS7BS` | with the application |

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
| exported functions with the names of the tools of the process that holds the lock |
| `BASH_ENV` with a file that defines such a function |

#### Scenario: The release is downloaded

- **WHEN** plugin version 0.4.0 downloads its release
- **THEN** `curl` is started with the arguments of the Example

##### Example: the download

| Argument | Value |
| -------- | ----- |
| the first | `-q`, so that the settings file of the person is not read |
| `--proto` and `--proto-redir` | `=https` |
| `--fail` | present |
| the address | `https://github.com/MacHelpdesk/che-vpn/releases/download/v0.4.0/che-vpn-0.4.0-macos.zip` |

#### Scenario: The installation is interrupted

- **WHEN** the launcher gets a signal while it downloads
- **THEN** it ends at once, ends the download too when it can, starts nothing and leaves the installation as it was

##### Example: an installation is interrupted

| Signal | Left behind | After the next installation |
| ------ | ----------- | --------------------------- |
| TERM | nothing | nothing |
| INT | nothing | nothing |
| HUP | nothing | nothing |
| KILL | its download directory | nothing; the download directory of a launcher that still runs is kept |
| TERM, right after the download began | nothing, and the download has ended | nothing |

---
