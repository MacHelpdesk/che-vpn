## 1. Packaging in Swift

- [x] 1.1 The home directory is written into the links as the launcher reads it; marker `spec-example: packaging / the home directory in the links`. Requirement: The layout is built and installed by a program of this repository.
- [x] 1.2 A link replaces only a link of an installation; marker `spec-example: packaging / links that are replaced`. Same requirement.
- [x] 1.3 Programs older than their sources are refused; marker `spec-example: packaging / programs older than their sources`. Same requirement.
- [x] 1.4 A layout without its programs is refused; marker `spec-example: packaging / a layout that is not complete`. Same requirement.
- [x] 1.5 The installation test that ran Python is the same test in Swift; marker `spec-example: claude-code-plugin / home directories`. No requirement of claude-code-plugin changes.
- [x] 1.6 Makefile uses `che-vpn-package` for `build` and `install`.

## 2. A release

- [x] 2.1 The arguments for codesign; marker `spec-example: packaging / how the programs are signed`. Requirement: A release is an archive the launcher accepts.
- [x] 2.2 The names in the archive; marker `spec-example: packaging / names in the archive of a release`. Same requirement.
- [x] 2.3 The requirement, team and names are those of the launcher; marker `spec-example: packaging / what the launcher asks of a release`. Same requirement.
- [x] 2.5 What a release is refused for; marker `spec-example: packaging / what a release is refused for`. Same requirement.
- [x] 2.4 `make release-sign`, `release-notarize`, `release-finish` and `release-signed`.

## 3. License and texts

- [x] 3.1 LICENSE (MIT), the steps of a release in README.md, CHANGELOG.md.
