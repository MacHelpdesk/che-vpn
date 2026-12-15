## Context

`che-vpn serve` exposes nine MCP tools through `Operation` and `API` in Sources/VPNCore/API.swift. Six more actions live only in `Command.run` (Sources/VPNCore/Command.swift) and call `Store` directly: `add`, `remove`, `forget`, `remember`, `preference`, `protocol`. Published text in `docs/security.md` and `README.md` promises that the tools accept nothing but an identifier and the waiting options, and that an address cannot be given through MCP.

The maintainer decided (issue #2, 2026-12-14) that the six actions become tools, and that the address of a VPN entry still never passes through the AI: the person types it into a window on this computer.

Constraints: the helper programs are found next to the `che-vpn` executable (`Che VPN.app/Contents/MacOS/che-vpn-login`, or `che-vpn-login` beside it in a build directory); `Store` already refuses changes to a connection that is in use.

## Goals / Non-Goals

**Goals:**

- Six tools whose behaviour is the behaviour of the terminal commands today.
- One implementation of each action, used by the terminal and by MCP.
- The address stays out of every tool argument and every reply.

**Non-Goals:**

- Plugin files, wrapper, signed release, version number (later changes of issue #2).
- Changing when `Store` reports `busy`.
- Deleting keychain items.

## Decisions

### The six actions live in an extension of API

`API` gets the six actions in a new file Sources/VPNCore/Manage.swift. `API.checked` routes the six new `Operation` cases to them. `Command.run` calls `api.call` for `remove`, `forget`, `remember`, `preference` and `protocol` and prints a line chosen from the reply, so the terminal output stays what it is today. Alternative considered: keep the logic in `Command` and call it from `API`; rejected because `Command` owns process-level concerns (argument parsing, exit codes) and `API` is what the tests drive.

### vpn_add runs the login program in an add mode and waits at most 45 seconds

`API` holds a closure `addEntry: @Sendable () async -> AddOutcome` whose default reports unavailable, so a test never reaches an installed program. `Command.run` passes `AddLauncher`, which runs `che-vpn-login --add` (the executable inside `Che VPN.app` when the bundle exists, the one beside `che-vpn` otherwise), waits at most 45 seconds, and reads the outcome from the exit status only when the program ended by itself: 0 added, 3 already configured, 2 cancelled, 4 timed out, 5 limit reached, 6 another dialog open, anything else and every signal unavailable. On 0 and 3 the program prints the connection identifier on standard output. The identifier is not private; the address never leaves the login program.

A program still running after the wait is left running and reported as pending. 45 seconds is the upper limit `vpn_wait` already has, and it is below the 60 seconds after which Codex gives up on a tool call by default. A reply that arrives after the client stopped waiting would tell the AI nothing, while the dialog could still add an entry; with a pending reply the AI is told the truth and reads the result from `vpn_list`.

The dialog, not the API, holds `add.lock`: the lock then lasts as long as the dialog, whatever became of the call that opened it. A second program that cannot take the lock exits with 6.

The login program validates what the person pasted with the same `Store.add` rules, shows the reason and asks again when the address is not acceptable, and closes by itself 120 seconds after it opened.

Alternatives considered: launching with `open -n` as `connect` does (rejected: `open` does not report the exit status); waiting the whole 120 seconds in the tool call (rejected: longer than a client waits).

### The decision the dialog makes is a function without a window

`AddEntry.submit(_:store:)` in VPNCore takes the pasted text and returns added, existing, invalid, or limit reached. The dialog only calls it. The tests cover the function; the window itself has no automated test.

### Replies carry the answer in fields, not only in text

`Reply` gets two optional fields, `preference` (`ask`, `remember` or `private`) and `protocol` (`auto` or `pulse`), present only in the replies of `vpn_preference` and `vpn_protocol`. A client reads the field; the message is for the person.

### Annotations are a table per tool

The current rule (`destructiveHint` for every tool that is not read-only except `vpn_check`) does not fit the new tools. Each `Operation` case gets its four hints written out.

## Implementation Contract

- New tools and their arguments, annotations and reply codes: as the Examples of the `mcp-tools` spec state.
- `vpn_remove` and `vpn_forget` keep the order of the terminal command: when the connection remembers its sign-in, first the busy check (`Store.forgetIdentifier`), then the website data is cleared by the login program (`--forget`), then the preference is switched off; `vpn_remove` then removes the entry. A failure at any step stops the action and is reported.
- The terminal `add` still reads the address from standard input.
- Exit statuses of `che-vpn-login --add`: 0, 2, 3, 4, 5, 6 as above; a signal is never an outcome.
- The two new closures of `API` (clearing website data, adding) default to unavailable; only `Command.run` passes the real ones.
- scripts/test_mcp.py runs against the real settings of the machine: it gets list and schema assertions only, never a call that changes anything and never `vpn_add`.
- The pull request of this change is merged when verification is clean, and issue #2 stays open: the plugin files and the release are later changes of the same issue.
- In scope: Sources/VPNCore/API.swift, Sources/VPNCore/Manage.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Store.swift (a variant of `add` that says whether the entry is new), Sources/CheVPNLogin/Entry.swift, Sources/CheVPNLogin/AddEntry.swift, Sources/CheVPNLogin/MainMenu.swift (the edit menu both windows need for the paste shortcut), tests, scripts/test_mcp.py, scripts/test_flow.py, README.md, docs/security.md, CHANGELOG.md.
- Out of scope: anything under Sources/NativePulse, Sources/CheVPNTunnel, scripts/package.py.

## Risks / Trade-offs

- An AI client can now enable "remember sign-in". Mitigation: the tool description says it is called only on the person's explicit request; the security document states the change.
- Text an AI has read elsewhere can still lead it to ask the person to add an entry. Mitigation: the dialog says that a VPN entry is being added and that the address should come from the service provider; the address is validated as before.
- The window has no automated test. It was opened by hand once on a temporary settings directory: it appeared in front, a second program ended with 6, and with the lifetime shortened to 3 seconds it ended with 4. Nobody has looked at its text or pasted into it. Mitigation: the decision is in `AddEntry.submit`, the exit statuses are tested with small programs, the launch is tested end to end with a stand-in; the report of this change lists the window as something the maintainer checks by hand.
