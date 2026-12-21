## 1. Publishing

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 The directory of the releases holds what it held before when the pair cannot take its place, and a directory there stays; tests with the marker `spec-example: packaging / what is in the directory of the releases`. Requirement: A release is an archive the launcher accepts.
- [x] 1.2 Nothing is run in an archive that is not notarized; test with the marker `spec-example: packaging / what an archive is refused for`. Same requirement.
- [x] 1.3 A value that looks like an option is a value; test with the marker `spec-example: packaging / what a release is refused for`. Same requirement.

## 2. The launcher

- [x] 2.1 An account that is not certain stops the launcher; test with the marker `spec-example: claude-code-plugin / a check that fails after its result`. Requirement: The launcher replaces only what Che VPN installed.
- [x] 2.2 A killed launcher; tests with the marker `spec-example: claude-code-plugin / a launcher is killed`. Same requirement.
- [ ] 2.3 [after: 1.1] `make test` passes on the branch; verification: its exit status is 0.
