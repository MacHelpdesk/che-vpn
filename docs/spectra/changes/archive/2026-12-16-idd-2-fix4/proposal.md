## Why

The check of who can change the installed program (issue #2) had three gaps: the access rules of a directory that is reached through a link were not seen, because `ls` shows those of the link; with very many rules the decision could come out as "nobody"; and only the directories above the real place were checked, not those that hold the links on the way to it.

## What Changes

- The launcher follows each path from the root through every link and checks each directory it passes; everything is then checked at the real place.
- The home directory is checked before anything is created in it, links inside the build directory are refused, and the message names the place in every language (bash 3.2 garbled it in a UTF-8 locale).
- The rules are read completely before anything is decided, and a check that fails counts as a refusal.

## Non-Goals (optional)

- Protection against the system administrator or against programs of the same account: docs/security.md states this limit.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: the requirement on what the launcher replaces and runs

## Impact

- Affected specs: claude-code-plugin
- Affected code:
  - Modified: plugin/scripts/serve.sh, Tests/VPNCoreTests/PluginTests.swift
  - New: none
  - Removed: none
