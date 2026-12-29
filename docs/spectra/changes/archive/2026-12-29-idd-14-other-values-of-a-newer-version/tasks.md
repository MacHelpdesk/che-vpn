## 1. Behaviour

- [x] 1.1 Four values, read and written back; test with the marker `spectra-scenario: stored-state / The state file holds another value this version does not know / values of a newer version`. Requirement: Another value of a newer version does not make the settings unreadable.
- [x] 1.2 A full file; test `valuesOfAnyLengthDoNotKeepTheFileFull`. Requirement: The state file is never written larger than it is read.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
