## 1. The launcher

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 A signal between the two links leaves one sound installation; test with the marker `spec-example: claude-code-plugin / a signal while the links are changed`. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.2 A program that only names the working directory does not keep the lock, and a slow `mv` does; test with the marker `spec-example: claude-code-plugin / a launcher is killed`. Same requirement.
- [x] 1.3 A check of the names that fails after its count refuses the release, and the message names the Swift toolchain; test with the marker `spec-example: claude-code-plugin / refused releases`. Requirement: A release is installed only after every check.
- [x] 1.4 Shell settings do not reach a launcher that takes the lock when it is started as Claude Code starts it; test with the marker `spec-example: claude-code-plugin / shell settings of the person`. Same requirement.
- [x] 1.5 The plugin holds the licence; test with the marker `spec-example: claude-code-plugin / contents of the plugin`. Requirement: The plugin names the version of the program it belongs to.

## 2. The layout

- [x] 2.1 The real programs are staged, signed, checked and installed; test with the marker `spec-example: packaging / what is staged and installed`. Requirement: The layout is built and installed by a program of this repository.
- [x] 2.2 Home directories are written or refused by `Installation.install`; test with the marker `spec-example: packaging / the home directory in the links`. Same requirement.
- [x] 2.3 Only links of an installation are replaced; test with the marker `spec-example: packaging / links that are replaced`. Same requirement.
- [x] 2.4 A module without sources is refused; test with the marker `spec-example: packaging / programs older than their sources`. Same requirement.
- [x] 2.5 Commands ask for the sources only where they need them; test with the marker `spec-example: packaging / where the commands work`. Same requirement.

## 3. The release

- [x] 3.1 Signatures in a layout have the runtime of their kind; test with the marker `spec-example: packaging / how the programs are signed`. Requirement: A release is an archive the launcher accepts.
- [x] 3.2 An archive with a flaw is refused before anything in it is run; test with the marker `spec-example: packaging / what an archive is refused for`. Same requirement.
- [x] 3.3 The archive has the two items at its top; test with the marker `spec-example: packaging / what is at the top of an archive`. Same requirement.
- [x] 3.4 Programs that the publisher did not sign are not sent; test with the marker `spec-example: packaging / what is sent to the notary service`. Same requirement.
- [x] 3.5 `.build/dist` holds only what passed, with its own sum; test with the marker `spec-example: packaging / what is in the directory of the releases`. Same requirement.
- [x] 3.6 The values given to make reach the commands; test with the marker `spec-example: packaging / the values of the maintainer`. Same requirement.

## 4. Texts and the whole

- [x] 4.1 README says what the launcher does not check, that all three steps contact Apple, that the last one can need a second try, and how a published release is checked; CHANGELOG lists the changes. Verification: read both against the specification.
- [ ] 4.2 [after: 1.1] `make test` passes on the branch; verification: its exit status is 0.
