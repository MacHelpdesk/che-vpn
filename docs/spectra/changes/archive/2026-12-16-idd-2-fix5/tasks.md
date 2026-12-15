## 1. What others can change

- [x] 1.1 The three new places of the Example "others can write what would be run" are refused; marker `spec-example: claude-code-plugin / others can write what would be run`. Verified by the test failing with the launcher before this change. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.2 The link with a line break is refused and the other program is not run; marker `spec-example: claude-code-plugin / files that belong to someone else`. Verified by the test failing when the link is read with `$(readlink)`. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.3 The links that `make install` writes for a home directory with two slashes at the start are recognised; marker `spec-example: claude-code-plugin / home directories`. Verified by `make test`. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.4 A version that fails in its place is removed and the older one stays; marker `spec-example: claude-code-plugin / the last step fails`. Verified by the test failing without the removal. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.5 Links that lead to the directory of this release before it is there do not keep a version that failed; marker `spec-example: claude-code-plugin / the last step fails`. Verified by the test failing when the link alone decides. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.6 Disks are told apart as macOS reports them, names with spaces included; marker `spec-example: claude-code-plugin / disks`. Verified by the test failing when only the first word of the name is read. Requirement: The launcher replaces only what Che VPN installed.

## 2. What the launcher reads

- [x] 2.1 The messages of Claude Code reach the server although tools read; marker `spec-example: claude-code-plugin / messages of Claude Code`. Verified by the test failing when standard input is not set aside. Requirement: The launcher starts a program that is new enough.
- [x] 2.2 The launcher stops without a home directory and runs no installed program on a computer it does not support; marker `spec-example: claude-code-plugin / computers it does not run on`. Verified by `make test`. Requirement: The launcher starts a program that is new enough.
- [x] 2.3 A static test finds nothing that the launcher reads from outside beyond the Example; marker `spec-example: claude-code-plugin / what the launcher reads from outside`. Verified by the test failing with a switch added. Requirement: A release is installed only after every check.
- [x] 2.4 Archives with a repeated name are refused, and the signature of someone else is refused by the identity check alone; marker `spec-example: claude-code-plugin / refused releases`. Verified by the test failing without either check. Requirement: A release is installed only after every check.
- [x] 2.5 Settings of Perl do not reach `shasum`; marker `spec-example: claude-code-plugin / settings of the person that change the tools`. Verified by the test failing without the unset. Requirement: A release is installed only after every check.

## 3. Documents

- [x] 3.1 README.md gives the retry command with `--plugin-dir` and the whole correction for umask 002; docs/security.md names disks that ignore owners. Verified by reading both against plugin/scripts/serve.sh. Requirement: The launcher replaces only what Che VPN installed.
