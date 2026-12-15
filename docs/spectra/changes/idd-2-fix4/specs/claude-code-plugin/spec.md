## MODIFIED Requirements

### Requirement: The launcher replaces only what Che VPN installed

The launcher SHALL use the layout of `make install`: a directory `che-vpn-build-` followed by sixteen hexadecimal digits in `~/.local/libexec`, the link `~/.local/libexec/che-vpn` to it, and the link `~/.local/bin/che-vpn` to the program. It SHALL replace these two links only when they are missing or point to such an installation, and SHALL decide this before it runs, downloads or changes anything; something else in their place SHALL NOT be run either, even when it says that it is a version that is new enough. The links SHALL be recognised whatever characters the path of the home directory has. A directory of the same name that exists already SHALL pass the same checks of signatures and versions before it is used, and SHALL be refused when it is a link or when another account owns or can write anything in it; this SHALL be known before any program in it is run. Before the launcher runs the installed program for the first time, be it only to ask for its version, and before it installs, it SHALL check that no other account owns or can write `~/.local`, `~/.local/bin`, `~/.local/libexec` or anything in the active build directory, by permissions or by access rules, and that no other account can exchange an item on the way to them: it SHALL follow each path from the root through every link and check each directory it passes. The system counts as trusted, and so does a directory like `/tmp` in which accounts can change only their own items. A rule that denies something, gives rights to the person, or lets others only read SHALL NOT stop the launcher. When a check itself fails, the place SHALL count as changeable. Otherwise it SHALL end with exit status 1, run nothing and install nothing. It SHALL NOT ask for a signature of an installed program, because one built with `make install` has none of the publisher.

The change SHALL take effect in one step: when it fails, the version that was active before stays active, and no link is left that was not there before. Only one launcher at a time SHALL change the installation, and a version that another one installed meanwhile SHALL stay when it is the same or a newer one. The lock SHALL be free again when its launcher ends, however it ends; its empty file `~/.local/libexec/.che-vpn-install.lock` stays.

#### Scenario: Something else is in the place of a link

- **WHEN** one of the two places holds what the Example lists
- **THEN** the launcher ends with exit status 1, runs and downloads nothing and leaves that item as it is

##### Example: files that belong to someone else

| Place | What is there |
| ----- | ------------- |
| `~/.local/bin/che-vpn` | a file |
| `~/.local/bin/che-vpn` | a program of its own that reports version 9.0.0 |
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

- **WHEN** a second launcher starts while the first one is changing the installation
- **THEN** both start a sound installation, and afterwards the version of the Example is active, without a second copy

##### Example: two launchers install at the same time

| First launcher | Second launcher | Active afterwards |
| -------------- | --------------- | ----------------- |
| 0.4.0 | 0.4.0 | 0.4.0 |
| 0.4.0 | 0.5.0 | 0.5.0 |

#### Scenario: A newer version appears during the download

- **WHEN** a newer version is active when the launcher wants to change the installation
- **THEN** that version is started and the download is removed

##### Example: a newer version is there when the change is made

| Downloaded | Active by then | Started | Build directories |
| ---------- | -------------- | ------- | ----------------- |
| 0.4.0 | 0.5.0 | 0.5.0 | that of 0.5.0 only |

#### Scenario: The change fails at the last step

- **WHEN** the link that makes a version active cannot be replaced
- **THEN** the launcher ends with exit status 1 and the links are as the Example states

##### Example: the last step fails

| Before | Links afterwards |
| ------ | ---------------- |
| 0.3.2 installed | both as before, 0.3.2 active |
| nothing installed | none |

#### Scenario: The path of the home directory is unusual

- **WHEN** the launcher replaces an older installation in the home directory of the Example
- **THEN** it recognises the links and installs

##### Example: home directories

| Home directory |
| -------------- |
| with a space and the characters `[`, `]` and `*` |
| given with doubled slashes and a slash at the end |
| `~/.local` is a link to a directory that only the person can change |
| with access rules that deny something, let the person write, or let others read |

#### Scenario: Other accounts can write what would be run

- **WHEN** everyone can write one of the places of the Example, with version 0.3.2, version 0.4.0 or nothing installed
- **THEN** the launcher of version 0.4.0 ends with exit status 1 without running the installed program, downloading or changing anything

##### Example: others can write what would be run

| Place |
| ----- |
| the home directory |
| `~/.local` |
| `~/.local/bin` |
| `~/.local/libexec` |
| the installed program |
| another file in the active build directory |
| the installed program, by an access rule |
| `~/.local/libexec`, by an access rule |
| the directory that `~/.local` links to |
| the directory above the one that `~/.local` links to |
| the directory that `~/.local/libexec` links to |
| the directory that `~/.local/libexec` links to, by an access rule |
| the home directory, while `~/.local` links to a private directory elsewhere |
| a directory with a link on the way from `~/.local` to a private directory |
| the home directory, by an access rule |
| 2500 files in the active build directory, each by an access rule |

#### Scenario: A launcher is killed while it waits

- **WHEN** a launcher that waits for another one is ended with KILL, and the other one ends later
- **THEN** the next launcher installs without waiting for either

##### Example: a launcher is killed while it waits for the lock

| Holds the lock | Waits | Afterwards |
| -------------- | ----- | ---------- |
| another program, until it ends | a launcher, ended with KILL | the next launcher installs and starts 0.4.0 |
