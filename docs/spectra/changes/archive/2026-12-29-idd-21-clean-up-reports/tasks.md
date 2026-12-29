## 1. Behaviour

- [x] 1.1 The report leaves out what does not go together; test with the marker `spectra-scenario: session-termination / A tunnel event becomes the stored failure and the dialog / report of a tunnel event`. Requirement: A failed network clean-up keeps the reason the gateway ended the session.
- [x] 1.2 The exception is written where the codes are mapped; verification: content review. Requirement: Ended sessions map to their own failure codes and next actions.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
