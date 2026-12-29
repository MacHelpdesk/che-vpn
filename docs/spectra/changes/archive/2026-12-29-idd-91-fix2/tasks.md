## 1. Behaviour

- [x] 1.1 The two ways; test `aHandshakeTheOtherSideClosesIsALostTransport`. Requirement: A TLS handshake that does not succeed is reported as what it is.
- [x] 1.2 The time of an attempt; test `anAttemptThatMeetsACertificateTakesAsLongAsOneWithoutAnAnswer`, marker `spectra-scenario: connection-recovery / An attempt meets a certificate that is not accepted / how long an attempt takes`. Requirement: A TLS handshake that does not succeed is reported as what it is.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
