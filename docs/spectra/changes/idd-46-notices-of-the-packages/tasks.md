## 1. Behaviour

- [ ] 1.1 What the notices hold; tests `theNoticesHoldTheTextsOfEveryPackage` and `theNoticesOfThisBuildAreComplete`, marker `spectra-scenario: packaging / The notices are written / what the notices hold`. Requirement: The layout holds the licences of the packages it is built with.
- [ ] 1.2 What stops the packaging; test `withoutTheNoticesNothingIsPackaged`, marker `spectra-scenario: packaging / The notices cannot be written / what stops the packaging`. Requirement: The layout holds the licences of the packages it is built with.
- [ ] 1.3 `make test` passes; verification: its exit status is 0.
