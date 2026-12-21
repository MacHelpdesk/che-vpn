## Why

A wait takes at most 45 seconds, but the usage text does not say so, and a longer wait is refused with a message about the name of the tool and the `profile_id`. A login usually takes longer than 45 seconds, so a person or an AI client gives 60 or more and cannot tell from the reply what was wrong (issue #39).

## What Changes

- A wait whose seconds are outside 1 to 45, or not a whole number, is refused with a message that names `timeout_seconds`, the range and the default. The code stays `invalidArguments`.
- The usage text of `che-vpn wait` states the range and the default.
- In the terminal, seconds that are not a whole number now give the reply on standard output, as seconds outside the range already did; before, the general message went to standard error. The exit status stays 1.

## Non-Goals (optional)

- The limit itself does not change: it is below the time after which a client gives up on a tool call.
- The general message of `invalidArguments` for other arguments does not change.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-tools`: what a wait answers when its seconds do not fit, and what the usage text says.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, CHANGELOG.md
  - New: Tests/VPNCoreTests/WaitTests.swift
  - Removed: (none)
