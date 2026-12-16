## 1. What counts as checked

- [x] 1.1 The two new places of the Example "others can write what would be run" are refused; marker `spec-example: claude-code-plugin / others can write what would be run`. Verified by the test failing before the change, and when `..` or the list of checked directories is reverted. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.2 SMB and WebDAV disks are refused and NFS is accepted; marker `spec-example: claude-code-plugin / disks`. Verified by the test failing without the check of the kind of disk. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.3 A link that leads nowhere is named as such; marker `spec-example: claude-code-plugin / links that lead nowhere`. Verified by the test failing without the message. Requirement: The launcher replaces only what Che VPN installed.

## 2. The lock and the last step

- [x] 2.1 The lock is free within five seconds of a KILL, also while a program the launcher started runs; marker `spec-example: claude-code-plugin / a launcher is killed`. Verified by the test failing with the pipe and when the launcher is not watched. Requirement: The launcher replaces only what Che VPN installed.
- [x] 2.2 Links left over that lead to this release are kept and the release is started; marker `spec-example: claude-code-plugin / links left over`. Verified by the test failing when the link is replaced anyway. Requirement: The launcher replaces only what Che VPN installed.
- [x] 2.3 A failure of the link still leaves the old version; marker `spec-example: claude-code-plugin / the last step fails`. Verified by `make test`. Requirement: The launcher replaces only what Che VPN installed.

## 3. Names and the home directory

- [x] 3.1 Names with a part `.` or a letter outside ASCII are refused; marker `spec-example: claude-code-plugin / refused releases`. Verified by the test failing without the narrower rule for names. Requirement: A release is installed only after every check.
- [x] 3.2 Homes with a line break at the end and with `..` are recognised, and `make install` keeps links written with one slash at the start; marker `spec-example: claude-code-plugin / home directories`. Verified by the tests failing with cd and pwd, with shasum given the path, and with a plain comparison in scripts/package.py. Requirement: The launcher replaces only what Che VPN installed.

## 4. Documents

- [x] 4.1 README.md lists the lock file and the leftovers of an interrupted download for removal and says that SMB homes cannot be used; docs/security.md names the home directory itself. Verified by reading both against plugin/scripts/serve.sh. Requirement: The launcher replaces only what Che VPN installed.
