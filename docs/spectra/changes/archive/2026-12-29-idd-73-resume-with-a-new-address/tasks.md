## 1. The settings a recovery takes

- [x] 1.1 `resume` takes settings that differ in the address only, gives them back, and fails with `settingsChanged` for anything else; test with the marker `spectra-scenario: connection-recovery / The gateway gives its settings again / what may differ`. Requirement: A resumed session can come with another address.
- [x] 1.2 The privileged program compares the settings with those it was authorized with and puts the address on first; test with the marker `spectra-scenario: connection-recovery / The privileged program is asked to put the network back / what it takes`. Requirement: The privileged program takes another address and nothing else.
- [x] 1.3 The sign-in program goes on with the new settings: it asks for them, transfers with them, and compares the next recovery with them, also with a scope; test with the marker `spectra-scenario: connection-recovery / The session goes on with another address / two recoveries`. Requirement: A resumed session can come with another address.

## 2. What the person is told

- [x] 2.1 The failure `settingsChanged` has its own text and title; test `aChangeOfTheSettingsIsSaidAsSuch`. Requirement: A resumed session can come with another address.

## 3. Documents and checks

- [x] 3.1 README.md, docs/security.md, docs/compatibility.md and CHANGELOG.md say that the address may change, what else may not, that open connections end, and what was not measured; verification: content review.
- [x] 3.2 `make test` passes; verification: its exit status is 0.
