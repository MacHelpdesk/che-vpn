## 1. The new owner

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 The launcher asks for the release at `MacHelpdesk/che-vpn`; the test with the marker `spec-example: claude-code-plugin / the download` names the new address and fails before the change. Requirement: A release is installed only after every check.
- [x] 1.2 [after: 1.1] README.md, plugin.json and CHANGELOG.md name the new owner and the marketplace, and say how to change from the former one; verification: content review against the proposal.
- [x] 1.3 The checks of the series run on every pull request; verification: the workflow passes on the pull request.
- [x] 1.4 [after: 1.2] `make test` passes on the branch; verification: its exit status is 0.
