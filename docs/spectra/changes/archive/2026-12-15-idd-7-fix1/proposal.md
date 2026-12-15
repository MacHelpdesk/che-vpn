## Problem

Verify round 1 of issue #7 found: the two-part text also reaches the reply that refuses a new connection and the reply of `vpn_wait`, which no requirement stated; the modified requirement still said the error type follows the failure code, which is false for `networkCleanup`; the sentence added for the ended-by code told the person to reconnect although the clean-up is what they act on; the lines of `Entry.finish` that hand the event to the stored state and the dialog had no test; README described the condition for `ended_by` more narrowly than the code.

## Root Cause

The first change reused the full message of the ended-session code, stated the reply text for `vpn_status` only, left one sentence of the modified requirement as it was, and kept the mapping from the event to the dialog inside the window code.

## Proposed Solution

- The added sentence gives the reason only, with a fixed text per ended-by code.
- The requirement names every reply that explains the failed status.
- The requirement about the error type says the number follows the code of the ended session.
- `FailureAlert.report` turns a tunnel event into what is stored and what the dialog shows; `Entry.finish` uses its result for both.
- README and CHANGELOG say that the ended-by code is recorded whenever the session ended with the session-ended error, which includes a refused resumption.

## Non-Goals (optional)

- The dialog title for `networkCleanup` with an ended-by code stays 「Che VPN 無法完成連線」; whether it should change is the maintainer's decision.
- The trace comments the archive step writes into the spec are generated and are not edited by hand (tracked in issue #19).
- `Entry.finish` itself is not driven by a test: it needs a window. After this change it contains no decision of its own.

## Success Criteria

- `FailureAlert.report` returns the values of the Example for each event (Tests/LoginTests/LoginTests.swift).
- The replies of `vpn_status`, `vpn_wait` and a refused `vpn_connect` begin with the two-part text (Tests/VPNCoreTests/APITests.swift).
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/API.swift, Tests/LoginTests/LoginTests.swift, Tests/VPNCoreTests/APITests.swift, README.md, CHANGELOG.md
  - New: none
  - Removed: none
