## Why

The first verification round of the Claude Code plugin (issue #2) found three blocking defects in the launcher: two launchers could still switch a newer version back to an older one; a failure at the second link left the new version active although the launcher reported a failure; and a build directory that exists already was run before it was known that nobody else can change it. Smaller findings concern the shell environment, permissions, an orphaned download and tests that did not exercise their Example.

## What Changes

- The change of the installation happens under a lock that the system frees when its launcher ends, and takes effect by replacing one link.
- Ownership and permissions are checked before a signature is read or a program is run, for the build directory, for the installation that is there already and for the directories that lead to it.
- The launcher runs with `bash -p`, so that functions and start files from the environment cannot stand in for the tools it uses.
- The three programs are always executable after the installation, other files never; an interrupted download ends with its launcher; an installation that lacks only its command is completed without a download.
- The Examples and tests are corrected so that each row fails when its protection is removed.

## Non-Goals (optional)

- A lock shared with `make install`: a person runs that by hand.
- Resuming an interrupted download.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: all four requirements

## Impact

- Affected specs: claude-code-plugin
- Affected code:
  - Modified: plugin/.mcp.json, plugin/scripts/serve.sh, Tests/VPNCoreTests/PluginTests.swift, README.md, docs/security.md
  - New: none
  - Removed: none
