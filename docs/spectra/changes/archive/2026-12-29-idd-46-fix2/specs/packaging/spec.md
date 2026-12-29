## MODIFIED Requirements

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
