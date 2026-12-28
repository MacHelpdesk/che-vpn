## 1. Behaviour

- [x] 1.1 A connection that closes during the wait ends it with the error of the sender; test with the marker `spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection / send failure followed by an end-of-session frame`. Requirement: An end-of-session frame that has arrived wins over a transport error of the sender.
- [x] 1.2 The measurement is in docs/compatibility.md; verification: content review.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
