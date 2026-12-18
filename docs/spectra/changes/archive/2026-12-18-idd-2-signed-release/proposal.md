## Summary

The third part of issue #2: the layout is built, checked and installed by a Swift program, the same program makes the archive of a release that the launcher of the plugin accepts, and the repository gets the MIT license.

## Motivation

The plugin downloads a release that does not exist yet. The launcher that is already merged accepts only an archive with `che-vpn` and `Che VPN.app` at the top, each program signed under its own name with the Developer ID of the publisher, and notarized. Building and installing was done by two Python scripts, and the maintainer wants the programs of this repository in Swift.

## Proposed Solution

- A library `Packaging` with a small executable `che-vpn-package`. `stage` builds the layout and signs it for this Mac, `stage --install` installs it, `check` checks a layout: what `scripts/package.py` and `scripts/test_bundle.py` did, with the same contents and the same links.
- Three steps for a release: sign universal programs with the Developer ID and the hardened runtime, send one archive to the notary service, attach the ticket to the application, pack again and check the archive with the requirement the launcher states.
- `make release-sign`, `make release-notarize`, `make release-finish`, and `make release-signed` for all three.
- LICENSE (MIT), and the steps of a release in README.md.

## Non-Goals

- The three other Python checks (`test_mcp.py`, `test_flow.py`, `test_native.py`) are issue #34.
- Making the signing template of the plugin tools take several programs is PsychQuant/che-plugin-devtools#97, after this release has shown which steps work.
- Publishing the release and listing the plugin are done by the maintainer's decision, one at a time, and are not part of this change.

## Alternatives Considered

- Putting `che-vpn` inside the application so that everything is stapled: not needed. A notarized program without a stapled ticket passes the check of the launcher (tried with another notarized program of the same publisher), and the launcher and its tests would have to change.
- A Swift script run with `swift file.swift`: the installation rules could not be called from a test.

## Impact

- Affected specs: packaging (new), claude-code-plugin
- Affected code:
  - New: Sources/Packaging/Tool.swift, Sources/Packaging/Layout.swift, Sources/Packaging/Links.swift, Sources/Packaging/BundleCheck.swift, Sources/Packaging/Release.swift, Sources/CheVPNPackage/main.swift, Tests/PackagingTests/PackagingTests.swift, LICENSE
  - Modified: Package.swift, Makefile, README.md, CHANGELOG.md, Tests/VPNCoreTests/PluginTests.swift, Tests/VPNCoreTests/ClearingTests.swift (a stand-in gets more time on a busy computer), plugin/scripts/serve.sh (a comment)
  - Removed: scripts/package.py, scripts/test_bundle.py
