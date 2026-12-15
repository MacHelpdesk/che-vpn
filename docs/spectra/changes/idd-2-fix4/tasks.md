## 1. Who can change what is run

- [x] 1.1 The Example "others can write what would be run" has the six new places and PluginTests.swift exercises each; marker `spec-example: claude-code-plugin / others can write what would be run`. Verified by the test failing with the launcher before task 1.3. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.2 The Example "home directories" has the harmless rules; marker `spec-example: claude-code-plugin / home directories`. Verified by the test failing when rules that deny, rules for the person or inherited rules are not told apart. Requirement: The launcher replaces only what Che VPN installed.
- [x] 1.3 [after: 1.1, 1.2] `walk` in plugin/scripts/serve.sh follows the path through every link and checks each directory, and `no_rule_lets_others_write` reads all rules before it decides. Verified by tasks 1.1 and 1.2 passing. Requirement: The launcher replaces only what Che VPN installed.
