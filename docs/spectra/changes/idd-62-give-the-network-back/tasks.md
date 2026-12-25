## 1. The network settings

- [x] 1.1 The privileged program withdraws and restores on request; test with the marker `spec-example: connection-recovery / what the privileged program does with the network settings`. Requirement: The network settings do not point to a tunnel that is gone.
- [x] 1.2 The transfer withdraws before the first attempt and restores after the session was resumed; test with the marker `spec-example: connection-recovery / the order of a recovery`. Requirement: The network settings do not point to a tunnel that is gone.

## 2. The transport

- [x] 2.1 The options of the transport; test `aSilentTransportIsGivenUpWithinSeconds`. Requirement: A silent transport is given up within a bounded time.

## 3. Documents and checks

- [x] 3.1 README.md, docs/security.md, docs/compatibility.md and CHANGELOG.md say what happens to the network during a recovery and what was not measured; verification: content review.
- [x] 3.2 `make test` passes; verification: its exit status is 0.
