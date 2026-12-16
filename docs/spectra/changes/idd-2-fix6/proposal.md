## Why

The third cross-model review of the launcher (issue #2) found two ways in which a directory that was never checked could count as checked: a part `..` in a link, after which the launcher went up without checking the directory it left, and the list of checked directories, which matched a path that contains `|` against other entries. It also found that a program started by the launcher and still running could keep the lock, that a version could become active through links left over before the launcher was done, that names in an archive that the disk treats as one were not recognised, that the home directory was read differently from `make install`, and that SMB disks report owners that the computer makes up.

## What Changes

- `..` checks the directory it goes up from; the checked directories are compared one by one, exactly.
- The lock is held by a process that watches the launcher, not by a pipe that programs it starts inherit.
- A version that passed every check is moved into place without a second check, and links that lead there already are kept.
- Names in the archive may only use the letters of the names of the release.
- The home directory is read as `make install` writes it; `make install` accepts the links of the launcher.
- SMB, WebDAV, AFP, FAT and exFAT disks are refused; a link that leads nowhere is named as such.

## Non-Goals (optional)

- Network homes on SMB: they cannot be used with the plugin; README says so.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: the requirements on checking a release and on replacing only what Che VPN installed

## Impact

- Affected specs: claude-code-plugin
- Affected code:
  - Modified: plugin/scripts/serve.sh, scripts/package.py, Tests/VPNCoreTests/PluginTests.swift, README.md, docs/security.md
  - New: none
  - Removed: none
