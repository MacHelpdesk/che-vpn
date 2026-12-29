## 1. Behaviour

- [ ] 1.1 What may differ; test `onlyTheAddressMayDifferAtARecovery`, marker `spectra-scenario: connection-recovery / The gateway gives its settings again / what may differ`. Requirement: A resumed session can come with another address.
- [ ] 1.2 What the privileged program takes; test `onlyAnotherAddressIsTakenWhenTheNetworkIsPutBack`, marker `spectra-scenario: connection-recovery / The privileged program is asked to put the network back / what it takes`. Requirement: The privileged program takes another address and nothing else.
- [ ] 1.3 `make test` passes; verification: its exit status is 0.
