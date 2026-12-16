## 1. The lock

- [x] 1.1 The lock stays taken while a program of a killed launcher replaces the link; marker `spec-example: claude-code-plugin / a launcher is killed`. Verified by the test failing when the holder watches only the launcher. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.2 Functions in the environment do not reach the holder; marker `spec-example: claude-code-plugin / shell settings of the person`. Verified by the test failing with /bin/sh. Requirement: A release is installed only after every check.
- [x] 1.3 A lock that cannot be taken is named as such; marker `spec-example: claude-code-plugin / the lock cannot be taken`. Verified by the test failing when every failure counts as a timeout. Requirement: The launcher replaces only what Che VPN installed.

## 2. The change

- [x] 2.1 With only the link of the version left over, a command that cannot be linked leaves everything as it was; marker `spec-example: claude-code-plugin / links left over`. Verified by the test failing when the command is linked last. Requirement: The launcher replaces only what Che VPN installed.
- [x] 2.2 `make install` really runs over links of the launcher and keeps a relative one; marker `spec-example: claude-code-plugin / home directories`. Verified by the test failing with either comparison reverted. Requirement: The launcher replaces only what Che VPN installed.

## 3. Disks

- [x] 3.1 Only APFS, HFS, NFS and autofs are accepted; marker `spec-example: claude-code-plugin / disks`. Verified by the test failing with the former list of refused kinds. Requirement: The launcher replaces only what Che VPN installed.
- [x] 3.2 A disk mounted inside the build directory is refused; marker `spec-example: claude-code-plugin / others can write what would be run`. Verified by the test failing without the comparison of disks. Requirement: The launcher replaces only what Che VPN installed.

## 4. Documents and repository

- [x] 4.1 README.md and docs/security.md name the kinds of disk that cannot be used; the compiled Python file is removed and ignored. Verified by reading both, and by `git ls-files` naming no .pyc file. Requirement: The launcher replaces only what Che VPN installed.
