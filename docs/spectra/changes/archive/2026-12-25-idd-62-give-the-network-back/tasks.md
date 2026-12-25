## 1. The network settings

- [x] 1.1 The privileged program withdraws and restores on request; test with the marker `spec-example: connection-recovery / what the privileged program does with the network settings`. Requirement: The network settings do not point to a tunnel that is gone.
- [x] 1.2 The transfer withdraws before the first attempt and restores after the session was resumed; test with the marker `spec-example: connection-recovery / the order of a recovery`. Requirement: The network settings do not point to a tunnel that is gone.

- [x] 1.3 The attempts count for each loss; test with the marker `spec-example: connection-recovery / which attempt follows a later loss`. Requirement: Each loss of the transport gets three attempts.
- [x] 1.4 A route is looked up in the table of the system after it was added and before it is removed; test `aRouteOfAnotherInterfaceIsNotOurs`; the adding itself needs the rights of an administrator and has no test. Requirement: Only routes of this tunnel are counted as added.

## 2. The transport

- [x] 2.1 The options of the transport and the error it ends with; test `aSilentTransportIsGivenUpAndResumed`. Requirement: A silent transport is given up within a bounded time.

## 3. Documents and checks

- [x] 3.1 README.md, docs/security.md, docs/compatibility.md and CHANGELOG.md say what happens to the network during a recovery and what was not measured; verification: content review.
- [x] 3.2 `make test` passes; verification: its exit status is 0.
