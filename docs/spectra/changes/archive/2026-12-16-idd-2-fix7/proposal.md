## Why

The fourth cross-model review of the launcher (issue #2) found no high finding, and three medium ones: the lock could be free while a program of a killed launcher still moved something into place; with only the link of the version left over, a failure to link the command was reported although the new version had become active; and the test for `make install` did not run `make install`. The low ones: functions in the environment reached the process that holds the lock, a compiled Python file was committed, some kinds of disk were neither tested nor refused, a disk mounted inside the build directory was not looked at, and `make install` took a relative link for an absolute one.

## What Changes

- The process that holds the lock also waits for programs that work on the files of the launcher, and is started so that it takes no functions from the environment.
- The link of the command is made first; moving the version and replacing its link are the last steps.
- Only listed kinds of disk are accepted; another disk inside the build directory is refused.
- A lock that cannot be taken is named as such.
- `make install` treats a relative link as another place; the test runs it.
- The compiled file is removed and ignored.

## Non-Goals (optional)

- FUSE-T disks present themselves as NFS and cannot be told apart.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: the requirements on checking a release and on replacing only what Che VPN installed

## Impact

- Affected specs: claude-code-plugin
- Affected code:
  - Modified: plugin/scripts/serve.sh, scripts/package.py, Tests/VPNCoreTests/PluginTests.swift, README.md, docs/security.md, .gitignore
  - New: none
  - Removed: none
