## MODIFIED Requirements

### Requirement: The launcher replaces only what Che VPN installed

The launcher SHALL use the layout of `make install`: a directory `che-vpn-build-` followed by sixteen hexadecimal digits in `~/.local/libexec`, the link `~/.local/libexec/che-vpn` to it, and the link `~/.local/bin/che-vpn` to the program. It SHALL replace these two links only when they are missing or point to such an installation, and SHALL decide this before it runs, downloads or changes anything; something else in their place SHALL NOT be run either, even when it says that it is a version that is new enough. The links SHALL be recognised whatever characters the path of the home directory has: the launcher SHALL read that path as `make install` writes it, without empty and `.` parts, with `..` and with a line break at the end of a name, and `make install` SHALL recognise the links of the launcher in turn. A directory of the same name that exists already SHALL pass the same checks of signatures and versions before it is used, and SHALL be refused when it is a link or when another account owns or can write anything in it; this SHALL be known before any program in it is run. Before the launcher runs the installed program for the first time, be it only to ask for its version, and before it installs, it SHALL check that no other account owns or can write `~/.local`, `~/.local/bin`, `~/.local/libexec` or anything in the active build directory, which SHALL hold no link and no other disk, by permissions or by access rules, and that no other account can exchange an item on the way to them: it SHALL follow each path from the root through every link and check each directory it passes, also the one it goes up from for a part `..`. The system counts as trusted, and so does a directory on the way that is like `/tmp`, in which accounts can change only their own items; the home directory SHALL NOT be like that, because others could make what is missing in it. Only APFS and HFS disks, NFS disks of another computer and the places where homes from a server are mounted, with owners kept, SHALL count as keeping owners; every other kind of disk, on which this computer or a program makes up owners and permissions (SMB, WebDAV, AFP, FAT, exFAT, FUSE), SHALL count as changeable by others. The launcher SHALL check the same path that the system uses, also when a name ends with a line break. A rule that denies something, gives rights to the person, or lets others only read SHALL NOT stop the launcher. When a check itself fails, the place SHALL count as changeable. The message SHALL name the place and say how to take the permission away, whatever the language of the person; for a link that leads nowhere it SHALL say so. Otherwise it SHALL end with exit status 1, run nothing and install nothing. It SHALL NOT ask for a signature of an installed program, because one built with `make install` has none of the publisher.

The change SHALL take effect in one step: when it fails, the version that was active before stays active, and no link is left that was not there before. This SHALL hold for the signals HUP, INT, TERM and PIPE at any moment too: before the step nothing of the new version and no new link stays, after it the new version stays with both links, and in both cases no server is started. A second signal, before or while the launcher cleans up, SHALL change nothing in this. After KILL nothing can be put back: the link of the command and the directory of the new version MAY stay, and the next launcher SHALL complete them. The link of the command SHALL therefore be made before the new version can be reached by any link. Only one launcher at a time SHALL change the installation, and a version that another one installed meanwhile SHALL stay when it is the same or a newer one. The lock SHALL be free again soon after its launcher ends, however it ends, also when a program that the launcher started is still running; but it SHALL stay taken while a program with which the launcher moves something into place still runs, and what that program moves SHALL stay until then. Such a program is known by the name with which it was started, `mv` or `ln`, by its account, and by the directory in which the launcher works in its arguments; one that differs in any of these SHALL NOT keep the lock. A signal for all programs of a group SHALL NOT free it before the launcher has ended or put things back. When the lock cannot be taken at all, the message SHALL say so and not name another launcher; its empty file `~/.local/libexec/.che-vpn-install.lock` stays.

No executable check: that a program of another account does not keep the lock needs a second account on the computer. The launcher asks for programs of its own account only.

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
| `~/.local/libexec/che-vpn` | a link to a build directory with a line break after its name |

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

- **WHEN** the link that makes a version active cannot be replaced after the download passed every check
- **THEN** the launcher ends with exit status 1, the links are as the Example states and the directory of the new version is removed

##### Example: the last step fails

| Before | Links afterwards |
| ------ | ---------------- |
| 0.3.2 installed | both as before, 0.3.2 active |
| nothing installed | none |

#### Scenario: A signal comes between the two links

- **WHEN** the launcher gets the signal TERM right after the change of the Example, before it does anything else
- **THEN** it ends without starting anything, the installation is as the Example says, and the next launcher starts 0.4.0

##### Example: a signal while the links are changed

| Installed before, without the link of the command | Right after | Links afterwards | Build directories |
| ------------------------------------------------- | ----------- | ---------------- | ----------------- |
| nothing | the link of the command was made | none | none |
| 0.3.2 | the link of the command was made | that of the version, to 0.3.2 | that of 0.3.2 |
| nothing | the link of the version was made | both, to 0.4.0 | that of 0.4.0 |
| 0.3.2 | the link of the version was replaced | both, to 0.4.0 | both |
| 0.3.2 | the link of the command was made; and the signal TERM follows again before the launcher cleans up | that of the version, to 0.3.2 | that of 0.3.2 |
| 0.3.2 | the link of the command was made; and the signal INT follows while the launcher cleans up | that of the version, to 0.3.2 | that of 0.3.2 |
| 0.3.2 | the directory of the new version was put in its place; and the signal INT follows while the launcher cleans up | that of the version, to 0.3.2 | that of 0.3.2 |

#### Scenario: Links are left over

- **WHEN** links lead to the directory of this release, which is not there
- **THEN** the result is the one of the Example, and links that lead there are not replaced

##### Example: links left over

| Before | Started | Links afterwards |
| ------ | ------- | ---------------- |
| only the links of the release that is downloaded | 0.4.0 | as before |
| only the link of the version, and the link of the command cannot be made | nothing, exit status 1 | as before, leading nowhere |

#### Scenario: A link leads nowhere

- **WHEN** a place of the Example is a link to something that does not exist
- **THEN** the launcher ends with exit status 1, names the link and says that it leads nowhere

##### Example: links that lead nowhere

| Place |
| ----- |
| `~/.local` |
| `~/.local/bin` |
| `~/.local/libexec` |

#### Scenario: The path of the home directory is unusual

- **WHEN** the launcher replaces an older installation in the home directory of the Example
- **THEN** it recognises the links and installs

##### Example: home directories

| Home directory |
| -------------- |
| with a space and the characters `[`, `]` and `*` |
| given with doubled slashes and a slash at the end |
| `~/.local` is a link to a directory that only the person can change |
| given with two slashes at the start, which `make install` keeps in its links; `make install` keeps the links of the launcher too |
| with a line break at the end of its name |
| given with `..` in it, which `make install` keeps in its links |
| with access rules that deny something, let the person write, or let others read |

#### Scenario: Other accounts can write what would be run

- **WHEN** everyone can write one of the places of the Example, with version 0.3.2 or 0.4.0 installed, or, for the places outside the active build directory, with nothing installed, and for the home directory itself also without `~/.local`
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
| a file elsewhere that the installed program is a link to |
| none: the installed program is a link to a private file elsewhere |
| the home directory, as open as `/tmp` |
| a directory with a line break at the end of its name, which `~/.local` links to |
| a directory that a link from `~/.local` goes up from with `..` |
| a directory whose name is that of the home directory with a vertical bar added, which `~/.local/bin` links into |
| a disk mounted inside the active build directory |
| `~/.local`, on a disk that ignores owners |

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

#### Scenario: A launcher is killed

- **WHEN** a launcher is ended with KILL in the situation of the Example; where the row says TERM, with TERM instead, which every program of its group gets
- **THEN** the lock is free again within fifteen seconds without another launcher, and the next launcher starts 0.4.0, without waiting when nothing of the first one runs any more

##### Example: a launcher is killed

| Situation | Afterwards |
| --------- | ---------- |
| it waits for the lock, which another program holds until it ends | the next launcher installs and starts 0.4.0 |
| it holds the lock, and a program that it started keeps running | the next launcher installs and starts 0.4.0 |
| the program that replaces the link of the version is still running | the lock stays taken until that program ends, and the link is then the new one |
| it holds the lock, and a program that it started and that only names its directory keeps running | the next launcher installs and starts 0.4.0 |
| the program that replaces the link is still running, and the next launcher starts meanwhile | what is moved stays until it is in its place; then the next launcher starts 0.4.0, and there is one new build directory |
| ended with TERM: it has made the link of the command, and puts things back | the lock stays taken until it has done that; then the next launcher starts 0.4.0 |
| it has made the link of the command, and nothing else | the link stays, and the next launcher installs and starts 0.4.0 |
| it has also put the new version in its place, which is not active yet | both stay, and the next launcher starts 0.4.0 from there |

#### Scenario: The lock cannot be taken

- **WHEN** the launcher has to install and the lock cannot be taken for a reason other than another launcher
- **THEN** it ends with exit status 1, installs nothing and says that the installation directory cannot be locked

##### Example: the lock cannot be taken

| Lock file |
| --------- |
| exists, and cannot be read |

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
