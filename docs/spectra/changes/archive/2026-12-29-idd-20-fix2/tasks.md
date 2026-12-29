## 1. Behaviour

- [x] 1.1 Rows of where the failure happens; test with the marker `spectra-scenario: session-termination / A failure is recorded with whether the session was established / where the failure happens`. Requirement: The failure dialog says an ended session has ended.
- [x] 1.2 Messages; test with the marker `spectra-scenario: session-termination / The failure dialog is shown / messages of failures that come before and after`. Requirement: The failure dialog says an ended session has ended.
- [x] 1.3 The two sentences about `unrecognized` agree; verification: content review. Requirement: An unknown failure code in the stored state is read as a generic failure.
- [x] 1.4 `make test` passes; verification: its exit status is 0.
