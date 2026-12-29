## 1. Behaviour

- [ ] 1.1 A return changes nothing; test `aConnectionInAStateOfAnotherVersionIsNotTouched`, marker `spectra-scenario: stored-state / The state file holds another value this version does not know`. Requirement: Another value of a newer version does not make the settings unreadable.
- [ ] 1.2 Without the program; test with the marker `spectra-scenario: stored-state / The program of an unknown state is gone`. Requirement: Another value of a newer version does not make the settings unreadable.
- [ ] 1.3 `make test` passes; verification: its exit status is 0.
