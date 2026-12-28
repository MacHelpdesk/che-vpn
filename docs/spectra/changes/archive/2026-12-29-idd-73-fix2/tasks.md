## 1. Behaviour

- [x] 1.1 Each error of reading the settings ends a recovery with `settingsChanged`, and an answer without settings does not; test with the marker `spectra-scenario: connection-recovery / The gateway gives its settings again / what may differ`. Requirement: A resumed session can come with another address.
- [x] 1.2 The documents say that the address of the gateway is compared when it is an IPv4 address; verification: content review.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
