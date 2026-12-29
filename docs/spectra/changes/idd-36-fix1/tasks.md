## 1. Behaviour

- [ ] 1.1 The wait in the whole step; test `theLastStepWaitsForTheTicket`, marker `spectra-scenario: packaging / The notarization cannot be looked up yet / how long the last step waits`. Requirement: A release is an archive the launcher accepts.
- [ ] 1.2 No wait for a published one; test `aPublishedArchiveIsNotWaitedFor`. Requirement: A release is an archive the launcher accepts.
- [ ] 1.3 `make test` passes; verification: its exit status is 0.
