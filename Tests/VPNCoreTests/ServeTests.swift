import Foundation
import Testing

private let program = products.appendingPathComponent("che-vpn")

// spec-example: mcp-tools / tools and their arguments
@Test func theServerListsItsToolsAndTheirArguments() throws {
    let home = try TemporaryHome()
    let profile = try home.add(program, "https://vpn.example.org/portal")
    let server = try Serving(program, in: home)
    #expect(try server.handshake() == "che-vpn")

    let tools = try #require(try server.request("tools/list", id: 2)["tools"] as? [[String: Any]])
    let one: Set = ["profile_id"]
    let arguments: [String: Set<String>] = [
        "vpn_list": [], "vpn_others": [], "vpn_exit": [], "vpn_add": [], "vpn_protocol": ["profile_id", "mode"],
        "vpn_rename": ["profile_id", "name"], "vpn_return": ["borrow_id"],
        "vpn_wait": ["profile_id", "target", "timeout_seconds", "borrow_id"], "vpn_keychain_status": one,
        "vpn_keychain_setup": one, "vpn_check": one, "vpn_connect": one, "vpn_reconnect": one, "vpn_status": one,
        "vpn_disconnect": one, "vpn_remove": one, "vpn_forget": one, "vpn_remember": one, "vpn_preference": one,
        "vpn_borrow": one,
    ]
    let reading: Set = [
        "vpn_status", "vpn_list", "vpn_wait", "vpn_keychain_status", "vpn_preference", "vpn_others",
        "vpn_exit",
    ]
    #expect(tools.count == 20 && Set(tools.compactMap { $0["name"] as? String }) == Set(arguments.keys))
    for tool in tools {
        let name = try #require(tool["name"] as? String)
        let schema = try #require(tool["inputSchema"] as? [String: Any])
        let hints = try #require(tool["annotations"] as? [String: Any])
        let expected = try #require(arguments[name], "\(name)")
        #expect(schema["additionalProperties"] as? Bool == false, "\(name)")
        #expect(Set((schema["properties"] as? [String: Any] ?? [:]).keys) == expected, "\(name)")
        let required = ["vpn_rename", "vpn_return"].contains(name) ? expected : expected.intersection(one)
        #expect(Set(schema["required"] as? [String] ?? []) == required, "\(name)")
        #expect(hints["readOnlyHint"] as? Bool == reading.contains(name), "\(name)")
        if name == "vpn_check" {
            #expect(hints["openWorldHint"] as? Bool == true && hints["destructiveHint"] as? Bool == false)
        }
    }

    let list = try server.call("vpn_list", id: 3)
    #expect(list.code == "profiles" && !list.isError && list.fields["error"] as? Bool == false)
    #expect(list.profiles.compactMap { $0["id"] as? String } == [profile])
    for entry in list.profiles {
        #expect(
            Set(entry.keys).isSubset(of: [
                "id", "slot", "state", "failure", "phase", "transport", "next_action", "gateway_error_type", "ended_by",
                "name", "borrows", "closes_on_return", "scope", "auto_login",
            ]))
        #expect(["pulse", "auto"].contains(entry["transport"] as? String))
        #expect((entry["phase"] as? String)?.isEmpty == false && (entry["next_action"] as? String)?.isEmpty == false)
    }
    let refused = try server.call("vpn_connect", ["password": "MUST_NOT_ECHO", "profile_id": "invalid"], id: 4)
    #expect(refused.isError && refused.code == "invalidArguments")
    #expect(try server.call("vpn_status", ["profile_id": profile], id: 5).profiles.first?["id"] as? String == profile)
    let end = try server.finish()
    #expect(end.status == 0 && !(server.transcript + end.err).contains("MUST_NOT_ECHO"))

    let listed = try home.run(program, ["list"])
    let reply = try JSONSerialization.jsonObject(with: Data(listed.out.utf8)) as? [String: Any]
    #expect(listed.status == 0 && reply?["code"] as? String == "profiles" && !listed.out.contains("https://"))
    let invalid = try home.run(program, ["connect", "MUST_NOT_ECHO"])
    #expect(invalid.status != 0 && !(invalid.out + invalid.err).contains("MUST_NOT_ECHO"))
}

// spectra-scenario: mcp-tools / A client speaks one of the versions / how a client of each version asks
@Test func aClientOfTheVersionWithoutAHandshakeIsAnswered() throws {
    let home = try TemporaryHome()
    let profile = try home.add(program, "https://vpn.example.org/portal")
    let server = try Serving(program, in: home)
    let version = "2026-07-28"
    let about: [String: Any] = [
        "io.modelcontextprotocol/protocolVersion": version,
        "io.modelcontextprotocol/clientInfo": ["name": "che-vpn-test", "version": "1"],
        "io.modelcontextprotocol/clientCapabilities": [String: Any](),
    ]
    let found = try server.request("server/discover", ["_meta": about], id: 1)
    let versions = try #require(found["supportedVersions"] as? [String])
    #expect(versions.contains(version), "\(versions)")
    let tools = try #require(try server.request("tools/list", ["_meta": about], id: 2)["tools"] as? [[String: Any]])
    #expect(tools.count == 20)
    let list = try server.request("tools/call", ["name": "vpn_list", "arguments": [String: Any](), "_meta": about], id: 3)
    let fields = try #require(list["structuredContent"] as? [String: Any])
    #expect((fields["profiles"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == [profile])

    // Nothing is asked now: the server sleeps. Looking for input every 10 milliseconds would be 100 times in a second.
    func wakeUps() throws -> UInt64 {
        var usage = rusage_info_v4()
        let read = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(server.process.processIdentifier, RUSAGE_INFO_V4, $0)
            }
        }
        try #require(read == 0)
        return usage.ri_pkg_idle_wkups + usage.ri_interrupt_wkups
    }
    usleep(300_000)
    let before = try wakeUps()
    sleep(1)
    let after = try wakeUps()
    #expect(after - before < 30, "\(after - before)")
    #expect(try server.finish().status == 0)
}

/// A copy of the program with stand-ins beside it that cannot start a tunnel. The version check answers with the text of
/// the file `signal`.
private func standIns(in home: TemporaryHome) throws -> URL {
    let copy = home.url.appendingPathComponent("che-vpn")
    try FileManager.default.copyItem(at: program.resolvingSymlinksInPath(), to: copy)
    try home.script(
        "che-vpn-tunnel",
        """
        set -eu
        test "$#" = 1 && test "$1" = "--prepare-pulse"
        IFS= read -r origin && IFS= read -r path
        test "$origin" = "https://vpn.example.org:8443/"
        test "$path" = "/staff-login"
        if IFS= read -r extra; then exit 1; fi
        cd "$(dirname "$0")"
        echo check >>events
        printf 'che-vpn/check/1 %s\\n' "$(cat signal)"
        """)
    // The --add branch stores a fixed address, but only after it has proved that it is inside the temporary home. HOME is
    // not set here: the launcher has to hand on the directory the server reads. Without it the list differs.
    try home.script(
        "che-vpn-login",
        """
        cd "$(dirname "$0")"
        if test "$#" = 1 && test "$1" = "--add"; then
          test "$HOME" = "$PWD" && test -f isolated || exit 1
          test "$(./che-vpn list | grep -o 'vpn_[a-f0-9]\\{16\\}' | sort -u)" = "$(sort -u isolated)" || exit 1
          printf 'https://added.example.org/portal\\n' | ./che-vpn add
          exit "$(cat add-status)"
        fi
        if test "$#" = 2 && test "$1" = "--forget"; then echo "forget $2" >>forgotten; exit 0; fi
        test "$#" = 2 && test "$1" = "--session" || exit 1
        echo login >>events
        """)
    return copy
}

// spec-example: mcp-tools / terminal output of the management commands
@Test func theManagementCommandsPrintWhatTheySay() throws {
    let home = try TemporaryHome()
    let cli = try standIns(in: home)
    func command(_ arguments: String...) throws -> String {
        let ran = try home.run(cli, arguments)
        #expect(ran.status == 0, "\(arguments): \(ran.err)")
        return ran.out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let id = try home.add(cli, "https://managed.example.org/")
    #expect(id.hasPrefix("vpn_") && id.utf8.count == 20)
    #expect(try command("preference", id) == "ask")
    #expect(try command("remember", id) == "這組連線已啟用記住登入，實際期限依登入網站規定。")
    #expect(try command("preference", id) == "remember")
    #expect(try command("forget", id) == "這組連線已停用記住登入。")
    #expect(try command("protocol", id) == "auto")
    #expect(try command("protocol", id, "pulse") == "pulse")
    #expect(try command("remove", id) == "已移除連線設定。")
    #expect(try home.lines("forgotten") == ["forget \(id)"])
    let gone = try home.run(cli, ["preference", id])
    #expect(gone.status == 1 && gone.out.isEmpty && !gone.err.isEmpty)
}

@Test func aFailedCheckStopsAConnectionAndAPassedOneOpensTheSignInOnce() async throws {
    let home = try TemporaryHome()
    let cli = try standIns(in: home)
    let profile = try home.add(cli, "https://vpn.example.org:8443/staff-login")
    #expect(try home.run(cli, ["protocol", profile, "pulse"]).out == "pulse\n")
    let one = ["profile_id": profile]
    try home.write("signal", "P")
    let server = try Serving(cli, in: home)
    #expect(try server.handshake() == "che-vpn")

    let denied = try server.call("vpn_check", one, id: 2)
    #expect(denied.code == "pulse_check_failed")
    #expect((denied.fields["check"] as? [String: Any])?["failure"] as? String == "pulseNegotiation")
    #expect(try server.call("vpn_status", one, id: 3).code == "disconnected")
    let blocked = try server.call("vpn_connect", one, id: 4)
    #expect(blocked.isError && blocked.code == "failed")
    #expect(blocked.profiles.first?["phase"] as? String == "checking_pulse")
    #expect(blocked.profiles.first?["next_action"] as? String == "check_compatibility")
    #expect(try server.call("vpn_connect", one, id: 5).code == "retry_required")
    #expect(try home.lines("events") == ["check", "check"])
    #expect(try home.run(cli, ["preference", profile]).out == "ask\n")

    try home.write("signal", "K")
    #expect(try server.call("vpn_check", one, id: 6).code == "pulse_check_passed")
    // The failure of before stays.
    #expect(try server.call("vpn_status", one, id: 7).code == "failed")
    let requested = try server.call("vpn_reconnect", one, id: 8)
    #expect(requested.code == "requested" && requested.profiles.first?["phase"] as? String == "opening_login")
    // The reply comes when the program has been started, before it writes.
    let end = ContinuousClock.now + .seconds(30)
    while try home.lines("events").last != "login" && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
    #expect(try home.lines("events") == ["check", "check", "check", "check", "login"])
    #expect(try server.call("vpn_reconnect", one, id: 9).code == "in_progress")
    #expect(try server.call("vpn_check", one, id: 10).code == "busy")
    #expect(try server.call("vpn_disconnect", one, id: 11).profiles.first?["state"] as? String == "disconnected")
    #expect(try server.call("vpn_status", one, id: 12).code == "disconnected")
    #expect(try server.finish().status == 0)
    // The calls that were refused started nothing.
    #expect(try home.lines("events") == ["check", "check", "check", "check", "login"])
    #expect(!server.transcript.contains("example.org") && !server.transcript.contains("staff-login"))
}

// spec-example: mcp-tools / vpn_add over stdio
@Test func vpnAddReportsTheConnectionThePersonAdded() throws {
    let home = try TemporaryHome()
    let cli = try standIns(in: home)
    let profile = try home.add(cli, "https://vpn.example.org/")
    let server = try Serving(cli, in: home)
    _ = try server.handshake()
    func listing(_ id: Int) throws -> [String] {
        try server.call("vpn_list", id: id).profiles.compactMap { $0["id"] as? String }
    }
    #expect(try listing(2) == [profile])
    try home.write("isolated", profile + "\n")
    try home.write("add-status", "0")
    let added = try server.call("vpn_add", id: 3)
    #expect(added.code == "added" && !added.isError)
    let new = try #require(added.profiles.first?["id"] as? String)
    #expect(try listing(4) == [profile, new])
    try home.write("isolated", "\(profile)\n\(new)\n")
    try home.write("add-status", "3")
    let again = try server.call("vpn_add", id: 5)
    #expect(again.code == "already_configured" && again.profiles.first?["id"] as? String == new)
    #expect(try listing(6) == [profile, new])
    #expect(try server.finish().status == 0 && !server.transcript.contains("example.org"))
}

// spectra-scenario: mcp-tools / Requests are sent without waiting for initialize
// spectra-scenario: mcp-tools / Requests are sent without waiting for initialize / requests that come early
@Test func aRequestThatComesBeforeTheAnswerToInitializeIsAnswered() throws {
    let client: [String: Any] = [
        "protocolVersion": "2025-11-25", "capabilities": [:], "clientInfo": ["name": "early", "version": "1"],
    ]
    let start: [String: Any] = ["id": 1, "method": "initialize", "params": client]
    let started: [String: Any] = ["method": "notifications/initialized"]
    let list: [String: Any] = ["id": 2, "method": "tools/list", "params": [:]]
    let rows: [(String, [[String: Any]], Set<Int>)] = [
        ("initialize, initialized, tools/list", [start, started, list], [1, 2]),
        ("initialize, tools/list", [start, list], [1, 2]),
        ("tools/list, initialize", [list, start], [1, 2]),
        ("tools/list", [list], [2]),
    ]
    // Each more than once: which of two messages is looked at first can differ. They all get their messages before
    // anybody waits, so that answers that never come cost the time to wait for them once.
    let servers = try (rows + rows + rows).map { row in
        let server = try Serving(program, in: TemporaryHome())
        try server.write(row.1)
        return (row.0, server, row.2)
    }
    let end = ContinuousClock.now + .seconds(30)
    for (name, server, wanted) in servers {
        #expect(server.answered(wanted, within: end - .now), "\(name): \(server.transcript)")
        let given = server.answers
        #expect(given[1] == nil || given[1]?["result"] != nil, "\(name)")
        // The list, or the error of a request that may not come yet.
        let code = (given[2]?["error"] as? [String: Any])?["code"] as? Int
        #expect(given[2]?["result"] != nil || code == -32600, "\(name): \(server.transcript)")
        _ = try server.finish()
        #expect(Set(server.answers.keys) == wanted, "\(name)")
    }
}
