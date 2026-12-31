## 1. Behaviour

- [x] 1.1 The generic code is not stored; test with the marker `spectra-scenario: stored-state / A failure that was read is given back / the generic code is not stored`. Requirement: An unknown failure code in the stored state is read as a generic failure.
- [x] 1.2 The message names another version and no newer or older one; test `unknownStoredFailureCodeIsReadAsAGenericFailure`. Requirement: An unknown failure code in the stored state is read as a generic failure.
- [x] 1.3 README; verification: content review.
- [x] 1.4 `make test` passes; verification: its exit status is 0.
