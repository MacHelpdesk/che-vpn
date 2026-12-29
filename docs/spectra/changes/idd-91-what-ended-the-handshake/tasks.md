## 1. Behaviour

- [ ] 1.1 The handshake; tests `aCertificateThatIsNotAcceptedIsReportedAsThat` and `aHandshakeTheOtherSideClosesIsALostTransport`, marker `spectra-scenario: connection-recovery / A TLS handshake does not succeed / what it is reported as`. Requirement: A TLS handshake that does not succeed is reported as what it is.
- [ ] 1.2 The recovery; test `aCertificateThatIsNotAcceptedUsesUpOneAttempt`, marker `spectra-scenario: connection-recovery / An attempt meets a certificate that is not accepted / attempts with a certificate`. Requirement: A TLS handshake that does not succeed is reported as what it is.
- [ ] 1.3 `make test` passes; verification: its exit status is 0.
