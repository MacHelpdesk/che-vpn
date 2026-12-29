## MODIFIED Requirements

### Requirement: The layout is built and installed by a program of this repository

`che-vpn-package stage` SHALL put the program `che-vpn` beside the application `Che VPN.app`, which holds `che-vpn-login`, `che-vpn-tunnel`, the text of the licence and the notices of the packages, sign each under its own name for this Mac, check the layout, and keep it as `.build/che-vpn-build-` followed by sixteen hexadecimal digits of a digest over the names and contents, to which `.build/package` leads. It SHALL refuse programs that are older than one of their sources, and SHALL refuse when a module of a program has no source file to compare with. `stage --install` SHALL copy the layout to `~/.local/libexec`, and make the link `~/.local/libexec/che-vpn` to it and the link `~/.local/bin/che-vpn` to the program in it. The home directory SHALL be written into the links as the launcher of the plugin reads it; without an absolute home directory other than `/` nothing SHALL be installed. A file SHALL never be replaced by a link, and a link only when it was made by an installation of Che VPN: the link of the version leads to `che-vpn-build-` and exactly sixteen hexadecimal digits in `~/.local/libexec`, the link of the command to the program behind the link of the version. `check` SHALL look at the directory it is given and work in every directory; `stage` and the steps of a release that use the sources or `.build` SHALL refuse when the current directory is not that of the sources.

#### Scenario: The programs are staged and installed

- **WHEN** the programs of this repository are staged and the result is installed into an empty home directory
- **THEN** each place is as the Example says

##### Example: what is staged and installed

| Place | Holds |
| ----- | ----- |
| `.build/che-vpn-build-` and the digest | `che-vpn`, and in `Che VPN.app` the two other programs, the icon, the licence, the notices of the packages, the description and the signature; nothing else |
| each of the three programs there | a signature for this Mac only, under its own name |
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

### Requirement: The layout holds the licences of the packages it is built with

The application SHALL hold a file `THIRD-PARTY-NOTICES.txt` with the licences and notices of every package that `Package.resolved` pins: for each its name, its version, its address, and the unchanged text of each file in its sources that is named `LICENSE`, `LICENCE`, `NOTICE` or `COPYING`, in any case, alone or followed by `-`, `_` or `.` and more, or `LICENSES`, alone or with `.txt` or `.md`, and of each file in a directory `LICENSE` or `LICENSES`, the ones at the top first. Hidden files do not count. After them come the files in `Resources/notices/` and the name of the package, for code of others that a package holds without its licence. The file SHALL be written anew for every layout, from the sources in `.build/checkouts`; that the programs were built from them is not checked. Packaging SHALL stop when `Package.resolved` cannot be read, when the sources of a package are not of the pinned revision, when they hold no licence of the package itself, which is a licence at their top or in a directory for licences there, when one of these files is not a regular file, and when `Resources/notices` names a package that is not pinned. A package that no program links is named as well.

#### Scenario: The notices are written

- **WHEN** three packages are pinned, and their sources and `Resources/notices` hold the files of the Example
- **THEN** the notices name the packages, in the order of their names, with the files of the Example in this order

##### Example: what the notices hold

| Package | Files with the licence or a notice | Not in the notices |
| ------- | ---------------------------------- | ------------------ |
| alpha | `Licence-MIT` | `Sources/licenses.swift`, `.hidden/LICENSE` |
| beta | `LICENSE.txt`, `NOTICE.txt`, `Sources/C/LICENSE`, and `part.txt` of `Resources/notices/beta` | `README` |
| gamma | `LICENSES/MIT.txt` | |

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
| a link in place of the licence |
| a text of a package that is gone |
