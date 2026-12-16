## Why

The second cross-model review of the launcher (issue #2) found two ways in which a program that another account can change could be run, and several smaller gaps: a home directory that is as open as `/tmp`, and a link whose target ends with a line break, which the shell drops when it reads the link. It also found that a tool of the launcher could read the first messages of Claude Code, and that a failure in the last step left the new version behind.

## What Changes

- The home directory itself must not be writable by others, not even as `/tmp` is. Links are read with every character. A disk that ignores owners is refused.
- Standard input is kept for the server. An archive with a repeated name is refused.
- A version that was put in place and then fails a check or cannot be linked is removed.
- The statement that there is no switch is now a test.
- `make test` runs the tests of the plugin after the others, because some of the others measure time.

## Non-Goals (optional)

- Removing the empty directories `~/.local/bin` and `~/.local/libexec` after a first installation that failed: they are private and harmless, and the spec now says that they may stay.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: the three requirements on starting, checking and replacing

## Impact

- Affected specs: claude-code-plugin
- Affected code:
  - Modified: plugin/scripts/serve.sh, Tests/VPNCoreTests/PluginTests.swift, Makefile, README.md, docs/security.md
  - New: none
  - Removed: none
