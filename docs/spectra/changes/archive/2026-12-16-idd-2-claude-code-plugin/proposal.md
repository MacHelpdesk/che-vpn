## Why

Che VPN has an MCP server, but nothing that Claude Code can install: the README only registers it with Codex. This is the second of three parts of issue #2. The first (the six management tools) is merged; the third (the signed and notarized release) follows.

## What Changes

- A Claude Code plugin in `plugin/`: manifest, MCP configuration and a launcher.
- The launcher starts the installed program when it is new enough. Otherwise it downloads the release of the plugin's own version, checks the publisher's signature, the identity of each program and the notarization, installs it in the layout `make install` uses, and starts it.
- When anything fails, nothing is started and nothing is replaced.
- The version becomes 0.4.0, so that the plugin can tell a program with the management tools from one without.

## Non-Goals (optional)

- The signed and notarized release itself, and listing the plugin in a marketplace: third part of issue #2. Until then the launcher can only use a program installed with `make install`.
- Claude Desktop.
- Checking the signature of a program that is already installed: a program built by its user has no publisher's signature and has to keep working.
- A `bin/` directory in the plugin: claude.ai and Cowork do not install a plugin that has one, and Claude Code puts its content on the command path of the AI (https://code.claude.com/docs/en/plugins-reference, read 2026-12-15).

## Capabilities

### New Capabilities

- `claude-code-plugin`: what the plugin contains, which program it starts, and what a release has to pass before it is installed

### Modified Capabilities

(none)

## Impact

- Affected specs: claude-code-plugin (new)
- Affected code:
  - New: plugin/.claude-plugin/plugin.json, plugin/.mcp.json, plugin/scripts/serve.sh, Tests/VPNCoreTests/PluginTests.swift
  - Modified: Sources/VPNCore/Command.swift, README.md, docs/security.md, CHANGELOG.md
  - Removed: none
