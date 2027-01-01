## 1. The engine

- [x] 1.1 The engine takes settings and interface over its channel, carries packets to a server and back, reports `up` and `down`, and refuses wrong starts. Tests in `wireguard/engine_test.go`, run with `go test ./...`: Scenario "The engine carries traffic to a server and back", Examples "when a server counts as silent" and "starts that are refused". Requirement: The engine carries the traffic with the rights of the person.

## 2. Settings and identity

- [x] 2.1 A WireGuard file is read and kept as settings. Tests in `Tests/VPNCoreTests/OutwardTests.swift`: Examples "files that are accepted" and "files that are refused". Requirement: An outward connection is made from a WireGuard file.
- [x] 2.2 [after: 2.1] The status says `outward`, and what needs a sign-in page is refused. Tests in `Tests/VPNCoreTests/OutwardTests.swift`: Examples "direction in the list" and "what does not apply to an outward connection". Requirement: A connection says that it leads outward.
- [x] 2.3 [after: 2.1] Damaged settings stay `outward` and do not start. Test in `Tests/LoginTests/OutwardTests.swift`: Example "damaged settings". Requirement: Settings of an outward connection that cannot be read are not taken for inward.
- [x] 2.4 The pair of keys is made once and kept in the keychain. Test in `Tests/LoginTests/OutwardTests.swift` with a stand-in for the keychain: Example "what becomes of the pair". Requirement: The private key stays in the keychain of this Mac.

## 3. The network

- [x] 3.1 The tunnel program leads IPv4 and IPv6 into the tunnel and fails when a route is missing; the form of the settings is 6. Tests in `Tests/NativePulseTests/OutwardTests.swift`: Examples "the set-up of an outward connection" and "routes that must not be missing"; the tests of the Examples "answers of a tunnel program" and "forms of the settings" follow the new number. Requirements: An outward connection leads all traffic into the tunnel; The sign-in program uses only a tunnel program that takes its settings.

## 4. The connection

- [x] 4.1 [after: 1.1, 2.4, 3.1] A start asks the person, waits for the handshake and gives the network back. Tests in `Tests/LoginTests/OutwardTests.swift` with a stand-in for the engine: Example "how a start ends", Scenario "The name of the server cannot be looked up". Requirement: An outward connection starts with the consent of the person and the answer of the server.
- [x] 4.2 [after: 4.1] Traffic is held while the server does not answer. Test in `Tests/LoginTests/OutwardTests.swift`: Example "states while traffic is held". The Examples "what the privileged program does with the network settings" and "the order of a recovery" keep their tests for inward connections. Requirements: Traffic is held while the server does not answer; The network settings do not point to a tunnel that is gone.

## 5. Which way traffic leaves

- [x] 5.1 Networks are marked in the terminal. Test in `Tests/VPNCoreTests/ExitTests.swift`: Example "marking step by step". Requirement: The person marks the networks of an institution.
- [x] 5.2 [after: 5.1, 2.2] `vpn_exit` names the way out. Tests in `Tests/VPNCoreTests/ExitTests.swift`: Example "ways out"; the tests of the Examples "tools and their arguments" and "refused arguments" get the new tool. Requirements: A tool says which way web traffic leaves this Mac; The MCP server lists twenty tools with a closed set of arguments.

## 6. Packaging and release

- [x] 6.1 [after: 1.1] The layout holds, signs and checks the fourth program, and building makes it. Tests in `Tests/PackagingTests/PackagingTests.swift` follow the four programs: Examples "what is staged", "a layout that does not pass its check", "programs older than their sources", "how the programs are signed", "what the launcher asks of a release". Requirements: The layout is built and installed by a program of this repository; Only the login program reads the keychain; A release is an archive the launcher accepts.
- [x] 6.2 The notices name the Go modules and Go. Test in `Tests/PackagingTests/PackagingTests.swift`: Example "what the notices say of Go modules". Requirement: The layout holds the licences of the packages it is built with.
- [x] 6.3 [after: 6.1] The launcher checks the fourth program. Tests in `Tests/VPNCoreTests/PluginTests.swift`: Examples "refused releases" and "identity of the programs". Requirement: A release is installed only after every check.

## 7. Words

- [x] 7.1 [after: 4.2, 5.2, 6.1] The skill `vpn-borrow`, `README.md`, `docs/security.md`, `docs/compatibility.md` and `CHANGELOG.md` say how to add an outward connection, what is held when it breaks, what is not covered, and that building needs Go. Verification: `make test` and `scripts/check-privacy.sh` end with exit status 0, and the test of the skill finds only tools the server lists.
