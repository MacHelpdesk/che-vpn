## 1. Behaviour

- [x] 1.1 Settings that are not accepted at a recovery end with `settingsChanged`, and a recovery decides every row; test with the marker `spectra-scenario: connection-recovery / The gateway gives its settings again / what may differ`. Requirement: A resumed session can come with another address.
- [x] 1.2 `settingsChanged` ends the recovery without another attempt; test `otherSettingsAtARecoveryEndTheTransfer`. Requirement: A resumed session can come with another address.
- [x] 1.3 A request without settings ends the privileged program with the network withdrawn; test `aRequestWithoutSettingsEndsWithTheNetworkWithdrawn`. Requirement: The privileged program takes another address and nothing else.

## 2. Statements

- [x] 2.1 The title of `settingsChanged` is part of the Example `dialog title by failure code`; test with the marker `spectra-scenario: session-termination / The failure dialog is shown / dialog title by failure code`. Requirement: The failure dialog says an ended session has ended.
- [x] 2.2 docs/security.md gives the reason next to what it explains; verification: content review.
- [x] 2.3 `make test` passes; verification: its exit status is 0.
