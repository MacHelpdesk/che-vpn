## Why

The fourth review of the fixes for issue #2 found a scenario that points at the wrong row, tests whose Example has no row for what they check, and a publishing step that could remove a directory in the place of the sum. To put an earlier pair back when the last step fails takes steps that can fail as well; so nothing that is there is exchanged any more.

## What Changes

- The scenario of a killed launcher names the row by its signal and not by its place.
- Rows for what is tested: the account of the person, an archive that is signed and not notarized, an identity that looks like an option, and what happens to what is in the place of a release.
- `release-finish` refuses when an archive of the same version, or its sum, is in the directory of the releases already, and names it. Before, it replaced them.
- What is checked before it is sent for notarization is the file that is sent, and not another copy of it.

## Non-Goals (optional)

- What can only happen after a step of a release was killed, or when a program is held up for more than a second, is a follow-up issue.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: one scenario and one row.
- `packaging`: what the directory of the releases holds, and rows for the tests.

## Impact

- Affected specs: claude-code-plugin, packaging
- Affected code:
  - Modified: Sources/Packaging/Release.swift, plugin/scripts/serve.sh, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
