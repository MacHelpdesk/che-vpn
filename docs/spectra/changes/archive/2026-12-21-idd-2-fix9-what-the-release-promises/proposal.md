## Why

The verification of issue #2 on main (https://github.com/PsychQuant/che-vpn/issues/2#issuecomment-7879894754) left twenty findings that belong to it. Three of them are HIGH: a signal at the wrong moment leaves the plugin's installation half done, a check of the names in the archive passes when the tool fails after printing its count, and the packaging commands do things that the specification does not say, one of which sends programs signed for this Mac only to Apple. The specification also promises a layout, a home directory and an order of checks that no test looks at.

## What Changes

- The launcher looks at the disk, and not at its own notes, when it cleans up; asks for the exit status of its checks of the names; and lets only `mv` and `ln` of its own account keep the lock. Its message says that the manual installation needs a Swift toolchain.
- The packaging checks what it is about to send before it sends it, puts only an archive that passed into `.build/dist`, recognises a directory of ours by its sixteen digits, refuses a home directory that is none and a module without sources, and asks for the sources only where it needs them.
- The licence is in the application and in the plugin.
- Tests that really stage, sign, install, pack and check; the values given to make reach the commands as they are.
- The reasons for what is not tested say what holds today; README and CHANGELOG say what the launcher does not check, and that the last step of a release can need a second try (#36).

## Non-Goals (optional)

- The follow-ups of the same report (issue #40), among them that `make install` changes the active version before it knows that the command can be linked.
- The licences of the packages that are linked into the programs (issue #46).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `packaging`: what is staged, installed, sent and published, and where the commands work.
- `claude-code-plugin`: signals between the two links, checks that fail late, who can keep the lock, the licence.

## Impact

- Affected specs: packaging, claude-code-plugin
- Affected code:
  - Modified: Sources/Packaging/Layout.swift, Sources/Packaging/Links.swift, Sources/Packaging/Release.swift, Sources/CheVPNPackage/main.swift, plugin/scripts/serve.sh, Makefile, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, README.md, CHANGELOG.md
  - New: plugin/LICENSE
  - Removed: (none)
