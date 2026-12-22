## Why

The repository moved from PsychQuant to MacHelpdesk (issue #51). The launcher of the plugin still asks for its release at the former owner. GitHub forwards that address for now; a new repository with the old name would end it.

## What Changes

- The launcher downloads the release from `MacHelpdesk/che-vpn`.
- The links and the installation steps of the documentation name the new owner and the `mac-helpdesk` marketplace.
- The repository gets the checks that every tool of MacHelpdesk runs.

## Non-Goals (optional)

- The signing identifiers and the keychain service names keep `org.psychquant.che-vpn`. The launcher recognises an installed version by them, and stored credentials are found by them.
- Borrowing a connection is another issue.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `claude-code-plugin`: the address of the release.

## Impact

- Affected specs: claude-code-plugin
- Affected code:
  - Modified: plugin/scripts/serve.sh, plugin/.claude-plugin/plugin.json, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, Sources/VPNCore/Command.swift, README.md, CHANGELOG.md
  - New: .github/workflows/ci.yml, scripts/check-privacy.sh, scripts/check-version.sh
  - Removed: (none)
