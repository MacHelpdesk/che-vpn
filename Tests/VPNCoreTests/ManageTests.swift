import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

private final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String] = []
    func note(_ id: String) { lock.withLock { ids.append(id) } }
    var all: [String] { lock.withLock { ids } }
}

private func temporaryStore() -> (Store, URL) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    return (Store(directory: dir), dir)
}

private func fields(_ result: CallTool.Result) -> [String: Value] { result.structuredContent?.objectValue ?? [:] }
private func text(_ value: Value?) -> String? {
    if case .string(let s)? = value { return s }
    return nil
}
private func code(_ result: CallTool.Result) -> String? { text(fields(result)["code"]) }
private func listed(_ result: CallTool.Result) -> [String] {
    guard case .array(let items)? = fields(result)["profiles"] else { return [] }
    return items.compactMap { text($0.objectValue?["id"]) }
}
private func schema(_ tool: Tool) -> (properties: Set<String>, required: Set<String>, closed: Bool) {
    let object = tool.inputSchema.objectValue ?? [:]
    var required: Set<String> = []
    if case .array(let names)? = object["required"] { required = Set(names.compactMap { text($0) }) }
    var closed = false
    if case .bool(let extra)? = object["additionalProperties"] { closed = !extra }
    return (Set((object["properties"]?.objectValue ?? [:]).keys), required, closed)
}

// spec-example: mcp-tools / tools and their arguments
// spectra-scenario: mcp-tools / A client lists the tools
// spectra-scenario: mcp-tools / A client lists the tools / tools and their arguments
@Test func theServerListsTwentyToolsWithAClosedSetOfArguments() {
    let expected: [String: (Set<String>, Set<String>)] = [
        "vpn_list": ([], []), "vpn_add": ([], []),
        "vpn_status": (["profile_id"], ["profile_id"]), "vpn_check": (["profile_id"], ["profile_id"]),
        "vpn_connect": (["profile_id"], ["profile_id"]), "vpn_reconnect": (["profile_id"], ["profile_id"]),
        "vpn_disconnect": (["profile_id"], ["profile_id"]),
        "vpn_wait": (["profile_id", "target", "timeout_seconds", "borrow_id"], ["profile_id"]),
        "vpn_keychain_status": (["profile_id"], ["profile_id"]),
        "vpn_keychain_setup": (["profile_id"], ["profile_id"]),
        "vpn_remove": (["profile_id"], ["profile_id"]), "vpn_forget": (["profile_id"], ["profile_id"]),
        "vpn_remember": (["profile_id"], ["profile_id"]), "vpn_preference": (["profile_id"], ["profile_id"]),
        "vpn_protocol": (["profile_id", "mode"], ["profile_id"]),
        "vpn_rename": (["profile_id", "name"], ["profile_id", "name"]),
        "vpn_borrow": (["profile_id"], ["profile_id"]), "vpn_return": (["borrow_id"], ["borrow_id"]),
        "vpn_others": ([], []), "vpn_exit": ([], []),
    ]
    let tools = Operation.allCases.map(\.tool)
    #expect(Set(tools.map(\.name)) == Set(expected.keys))
    #expect(tools.count == 20)
    for tool in tools {
        let found = schema(tool)
        #expect(found.properties == expected[tool.name]?.0, "\(tool.name)")
        #expect(found.required == expected[tool.name]?.1, "\(tool.name)")
        #expect(found.closed, "\(tool.name)")
    }
}

// spectra-scenario: mcp-tools / A call carries an argument the tool does not have
// spectra-scenario: mcp-tools / A call carries an argument the tool does not have / refused arguments
// spec-example: mcp-tools / refused arguments
@Test func aCallWithAnArgumentTheToolDoesNotHaveIsRefused() async throws {
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let item = try store.add("https://vpn.example.org/portal")
    let calls = Calls()
    let api = API(
        store: store, launch: { _ in }, clear: { id, _ in calls.note(id) },
        addEntry: {
            calls.note("add")
            return .cancelled
        })
    let id = Value.string(item.id)
    for (tool, args): (String, [String: Value]) in [
        ("vpn_add", ["url": "https://vpn.example.org"]),
        ("vpn_remove", ["profile_id": id, "force": .bool(true)]),
        ("vpn_protocol", ["profile_id": id, "mode": "esp"]),
        ("vpn_preference", ["profile_id": "1"]),
        ("vpn_rename", ["profile_id": id]),
        ("vpn_rename", ["profile_id": id, "name": 7]),
        ("vpn_rename", ["profile_id": id, "name": "臺大", "url": "https://vpn.example.org"]),
        ("vpn_borrow", ["profile_id": id, "purpose": "papers"]),
        ("vpn_return", ["profile_id": id]),
        ("vpn_return", ["borrow_id": "1"]),
        ("vpn_wait", ["profile_id": id, "borrow_id": "1"]),
        ("vpn_others", ["profile_id": id]),
        ("vpn_exit", ["profile_id": id]),
    ] {
        let result = await api.call(tool, args)
        #expect(code(result) == "invalidArguments", "\(tool)")
        #expect(result.isError == true)
    }
    #expect(calls.all.isEmpty)
    let after = try store.read().endpoints
    #expect(after.count == 1 && after[0].transport == .auto && after[0].askOnFirstLogin && after[0].name == nil)
}

// spec-example: mcp-tools / hints of the management tools
@Test func theManagementToolsStateWhatTheyChange() {
    let expected: [String: [Bool]] = [
        "vpn_add": [false, false, false, false], "vpn_remove": [false, true, false, false],
        "vpn_forget": [false, true, true, false], "vpn_remember": [false, true, true, false],
        "vpn_preference": [true, false, true, false], "vpn_protocol": [false, true, true, false],
    ]
    let tools = Dictionary(uniqueKeysWithValues: Operation.allCases.map { ($0.rawValue, $0.tool) })
    for (name, hints) in expected {
        let found = tools[name]?.annotations
        #expect(
            [found?.readOnlyHint, found?.destructiveHint, found?.idempotentHint, found?.openWorldHint]
                == hints.map(Optional.some), "\(name)")
    }
}

// spec-example: mcp-tools / sign-in preference step by step
@Test func theSignInPreferenceIsReadAndChanged() async throws {
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let item = try store.add("https://vpn.example.org/portal")
    let calls = Calls()
    let api = API(store: store, launch: { _ in }, clear: { id, _ in calls.note(id) })
    let args: [String: Value] = ["profile_id": .string(item.id)]
    let steps: [(String, String, String?, Int)] = [
        ("vpn_preference", "preference", "ask", 0), ("vpn_remember", "remember_enabled", "remember", 0),
        ("vpn_preference", "preference", "remember", 0), ("vpn_forget", "forgotten", "private", 1),
        ("vpn_forget", "forgotten", "private", 1), ("vpn_remove", "removed", nil, 1),
    ]
    for (index, step) in steps.enumerated() {
        let result = await api.call(step.0, args)
        #expect(code(result) == step.1, "step \(index + 1)")
        #expect(result.isError != true, "step \(index + 1)")
        #expect(text(fields(result)["preference"]) == step.2, "step \(index + 1)")
        #expect(calls.all.count == step.3, "step \(index + 1)")
    }
    #expect(calls.all == [item.id])
    #expect(try store.read().endpoints.isEmpty)
}

// spec-example: mcp-tools / refused management calls
@Test func aManagementToolThatCannotDoItsWorkChangesNothing() async throws {
    struct Row {
        let remembers: Bool, connecting: Bool, known: Bool, clearFails: Bool
        let tool: String, mode: String?, code: String, listed: Bool, preference: String?, cleared: Bool
    }
    let rows = [
        Row(remembers: false, connecting: true, known: true, clearFails: false, tool: "vpn_remember",
            mode: nil, code: "busy", listed: true, preference: "ask", cleared: false),
        Row(remembers: true, connecting: true, known: true, clearFails: false, tool: "vpn_forget",
            mode: nil, code: "busy", listed: true, preference: "remember", cleared: false),
        Row(remembers: false, connecting: true, known: true, clearFails: false, tool: "vpn_remove",
            mode: nil, code: "busy", listed: true, preference: "ask", cleared: false),
        Row(remembers: false, connecting: true, known: true, clearFails: false, tool: "vpn_protocol",
            mode: "pulse", code: "busy", listed: true, preference: "ask", cleared: false),
        Row(remembers: false, connecting: false, known: false, clearFails: false, tool: "vpn_remove",
            mode: nil, code: "notFound", listed: true, preference: "ask", cleared: false),
        Row(remembers: false, connecting: false, known: false, clearFails: false, tool: "vpn_preference",
            mode: nil, code: "notFound", listed: true, preference: "ask", cleared: false),
        Row(remembers: true, connecting: false, known: true, clearFails: true, tool: "vpn_remove",
            mode: nil, code: "unavailable", listed: true, preference: "remember", cleared: false),
        Row(remembers: true, connecting: false, known: true, clearFails: false, tool: "vpn_remove",
            mode: nil, code: "removed", listed: false, preference: nil, cleared: true),
    ]
    for (index, row) in rows.enumerated() {
        let (store, dir) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try store.add("https://vpn.example.org/portal")
        if row.remembers { try store.remember(item.id, enabled: true) }
        if row.connecting {
            _ = try store.request(.connect, id: item.id)
            let state = try store.status(item.id).state
            #expect(state != .disconnected && state != .failed, "row \(index + 1) setup")
        }
        let calls = Calls()
        let api = API(
            store: store, launch: { _ in },
            clear: { id, _ in
                if row.clearFails { throw VPNError.unavailable }
                calls.note(id)
            })
        var args: [String: Value] = ["profile_id": .string(row.known ? item.id : "vpn_0000000000000000")]
        if let mode = row.mode { args["mode"] = .string(mode) }
        let result = await api.call(row.tool, args)
        #expect(code(result) == row.code, "row \(index + 1)")
        #expect((result.isError == true) == (row.code != "removed"), "row \(index + 1)")
        let entries = try store.read().endpoints
        #expect(entries.contains { $0.id == item.id } == row.listed, "row \(index + 1)")
        if let entry = entries.first {
            let preference = entry.askOnFirstLogin ? "ask" : (entry.rememberLogin ? "remember" : "private")
            #expect(preference == row.preference, "row \(index + 1)")
            #expect(entry.transport == .auto, "row \(index + 1)")
        }
        #expect(calls.all.isEmpty != row.cleared, "row \(index + 1)")
    }
}

// spec-example: mcp-tools / protocol step by step
@Test func theProtocolIsReadAndChosen() async throws {
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let item = try store.add("https://vpn.example.org/portal")
    let api = API(store: store, launch: { _ in })
    let steps: [(String?, String, String)] = [
        (nil, "protocol", "auto"), ("pulse", "protocol_set", "pulse"), (nil, "protocol", "pulse"),
        ("auto", "protocol_set", "auto"),
    ]
    for (index, step) in steps.enumerated() {
        var args: [String: Value] = ["profile_id": .string(item.id)]
        if let mode = step.0 { args["mode"] = .string(mode) }
        let result = await api.call("vpn_protocol", args)
        #expect(code(result) == step.1, "step \(index + 1)")
        #expect(text(fields(result)["protocol"]) == step.2, "step \(index + 1)")
        #expect(try store.read().endpoints[0].transport.rawValue == step.2, "step \(index + 1)")
    }
}

// spec-example: mcp-tools / replies of vpn_add
@Test func vpnAddRepliesWithTheOutcomeOfTheLoginProgram() async throws {
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let item = try store.add("https://vpn.example.org/SENSITIVE")
    let rows: [(AddOutcome, String, Bool, [String])] = [
        (.added(item.id), "added", false, [item.id]),
        (.existing(item.id), "already_configured", false, [item.id]),
        (.cancelled, "add_cancelled", false, []), (.timedOut, "add_timeout", true, []),
        (.pending, "add_pending", false, []), (.limit, "add_limit", true, []), (.busy, "busy", true, []),
        (.unavailable, "unavailable", true, []),
        (.added("vpn_0000000000000000"), "unavailable", true, []),
    ]
    for (index, row) in rows.enumerated() {
        let api = API(store: store, launch: { _ in }, addEntry: { row.0 })
        let result = await api.call("vpn_add", [:])
        #expect(code(result) == row.1, "row \(index + 1)")
        #expect((result.isError == true) == row.2, "row \(index + 1)")
        #expect(listed(result) == row.3, "row \(index + 1)")
        let encoded = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        #expect(!encoded.contains("https://") && !encoded.contains("SENSITIVE"), "row \(index + 1)")
        let message = text(fields(result)["message"]) ?? ""
        if row.1 == "unavailable" { #expect(!message.contains("沒有變動"), "row \(index + 1)") }
        if row.1 == "unavailable" || row.1 == "add_pending" {
            #expect(message.contains("vpn_list"), "row \(index + 1)")
        }
    }
    // Without an add action given, nothing on this computer is started.
    #expect(code(await API(store: store, launch: { _ in }).call("vpn_add", [:])) == "unavailable")
}

// spec-example: mcp-tools / address submitted in the dialog
@Test func theDialogStoresOnlyAnAcceptedAddress() throws {
    enum Before { case empty, missing, configured, full }
    enum Expect { case added, existing, limit, invalid }
    let address = "https://vpn.example.org/portal"
    let rows: [(String, Before, Expect)] = [
        (address, .empty, .added), (address, .missing, .added), (address, .configured, .existing),
        ("  " + address + "\n", .configured, .existing), (address, .full, .limit),
        ("http://vpn.example.org/portal", .empty, .invalid),
        ("https://user:secret@vpn.example.org/", .empty, .invalid),
        (address + "?next=1", .empty, .invalid), ("", .empty, .invalid),
    ]
    for (index, row) in rows.enumerated() {
        let (store, dir) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var known: String?
        switch row.1 {
        case .empty: _ = try store.read()
        case .missing: #expect(!FileManager.default.fileExists(atPath: dir.path))
        case .configured: known = try store.add(address).id
        case .full: for n in 0..<64 { _ = try store.add("https://host\(n).example.org/") }
        }
        let before = try row.1 == .missing ? [] : store.read().endpoints.map(\.id)
        let result = try AddEntry.submit(row.0, store: store)
        let after = try store.read().endpoints.map(\.id)
        switch row.2 {
        case .added:
            guard case .added(let id) = result else {
                Issue.record("row \(index + 1): \(result)")
                continue
            }
            #expect(after == before + [id], "row \(index + 1)")
        case .existing:
            #expect(result == .existing(known ?? ""), "row \(index + 1)")
            #expect(after == before, "row \(index + 1)")
        case .limit:
            #expect(result == .limit, "row \(index + 1)")
            #expect(after == before && after.count == 64, "row \(index + 1)")
        case .invalid:
            #expect(result == .invalid, "row \(index + 1)")
            #expect(after.isEmpty, "row \(index + 1)")
        }
    }
}

// spec-example: mcp-tools / exit status of the add program
@Test func theOutcomeIsReadFromAProgramThatEndedByItself() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let id = "vpn_0123456789abcdef"
    let rows: [(String, AddOutcome)] = [
        ("echo \(id); exit 0", .added(id)), ("echo \(id); exit 3", .existing(id)), ("exit 2", .cancelled),
        ("exit 4", .timedOut), ("exit 5", .limit), ("exit 6", .busy), ("exit 1", .unavailable),
        ("echo https://vpn.example.org/; exit 0", .unavailable), ("kill -INT $$; exit 2", .unavailable),
        ("kill -ILL $$; exit 4", .unavailable),
    ]
    for (index, row) in rows.enumerated() {
        let program = dir.appendingPathComponent("add-\(index)")
        try Data("#!/bin/sh\ntest \"$#\" = 1 && test \"$1\" = --add || exit 1\n\(row.0)\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        #expect(await AddLauncher(executable: program, wait: .seconds(10)).run() == row.1, "row \(index + 1)")
    }
    // The program ended, but a child of it still holds the output open: the outcome does not wait for the child.
    let holder = dir.appendingPathComponent("holder")
    try Data("#!/bin/sh\nsleep 8 &\necho \(id)\nexit 0\n".utf8).write(to: holder)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: holder.path)
    let start = ContinuousClock.now
    #expect(await AddLauncher(executable: holder, wait: .seconds(10)).run() == .added(id))
    #expect(ContinuousClock.now - start < .seconds(5))
    // Still running when the wait is over: pending, and the program is left running.
    let slow = dir.appendingPathComponent("slow")
    let mark = dir.appendingPathComponent("pid")
    try Data("#!/bin/sh\necho $$ > '\(mark.path)'\nexec sleep 30\n".utf8).write(to: slow)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: slow.path)
    #expect(await AddLauncher(executable: slow, wait: .milliseconds(600)).run() == .pending)
    let pid = Int32(try String(contentsOf: mark, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))
    let child = try #require(pid)
    #expect(kill(child, 0) == 0)
    kill(child, SIGKILL)
    // The file is not there.
    #expect(await AddLauncher(executable: dir.appendingPathComponent("absent"), wait: .seconds(1)).run() == .unavailable)
}

// spec-example: mcp-tools / a connection starts while website data is being cleared
@Test func aConnectionCannotStartBetweenTheBusyCheckAndTheChange() async throws {
    for tool in ["vpn_forget", "vpn_remove"] {
        let (store, dir) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try store.add("https://vpn.example.org/portal")
        let other = try store.add("https://other.example.org/")
        try store.remember(item.id, enabled: true)
        let calls = Calls()
        let api = API(
            store: store, launch: { _ in },
            clear: { id, _ in
                // One lock serves all connections: another one cannot start either.
                do {
                    _ = try Store(directory: dir).request(.connect, id: other.id)
                    calls.note("started")
                } catch let error as VPNError { calls.note(error.rawValue) }
                // Nor can one be checked: vpn_check begins with this.
                do {
                    _ = try Store(directory: dir).reserveCheck(other.id)
                    calls.note("checked")
                } catch let error as VPNError { calls.note(error.rawValue) }
                // Another process asks to connect at the worst moment. It has its own Store on the same files.
                do {
                    _ = try Store(directory: dir).request(.connect, id: id)
                    calls.note("started")
                } catch let error as VPNError { calls.note(error.rawValue) }
            })
        let result = await api.call(tool, ["profile_id": .string(item.id)])
        #expect(calls.all == ["busy", "busy", "busy"], "\(tool)")
        #expect(code(result) == (tool == "vpn_forget" ? "forgotten" : "removed"), "\(tool)")
        let entry = try store.read().endpoints.first { $0.id == item.id }
        #expect(
            tool == "vpn_forget" ? entry?.rememberLogin == false && entry?.askOnFirstLogin == false : entry == nil,
            "\(tool)")
        // The connection can start again once the change is complete.
        let next = tool == "vpn_forget" ? item.id : other.id
        #expect(try store.request(.connect, id: next).launch != nil, "\(tool)")
    }
}

// spec-example: mcp-tools / a management tool during a version check
@Test(arguments: [true, false]) func forgettingIsRefusedWhileAVersionCheckRuns(remembers: Bool) async throws {
    // Also without a remembered sign-in: the tool takes the lock before it reads the preference, so a preference
    // changed by another program in between cannot make it skip the clearing.
    for tool in ["vpn_forget", "vpn_remove"] {
        let (store, dir) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try store.add("https://vpn.example.org/portal")
        if remembers { try store.remember(item.id, enabled: true) }
        let calls = Calls()
        let api = API(store: store, launch: { _ in }, clear: { id, _ in calls.note(id) })
        let args: [String: Value] = ["profile_id": .string(item.id)]
        let (_, check) = try store.reserveCheck(item.id)
        #expect(code(await api.call(tool, args)) == "busy", "\(tool)")
        #expect(calls.all.isEmpty, "\(tool)")
        let kept = try store.read().endpoints.first
        #expect(kept?.rememberLogin == remembers && kept?.askOnFirstLogin == !remembers, "\(tool)")
        check.release()
        #expect((await api.call(tool, args)).isError != true, "\(tool)")
        #expect(calls.all == (remembers ? [item.id] : []), "\(tool)")
    }
}

// spec-example: mcp-tools / one add dialog at a time
@Test func onlyOneProgramHoldsTheAddLock() async throws {
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let first = try #require(try AddEntry.lock(store))
    #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("add.lock").path))
    #expect(try AddEntry.lock(Store(directory: dir)) == nil)
    // An open dialog does not stop the other tools.
    let item = try store.add("https://vpn.example.org/portal")
    let args: [String: Value] = ["profile_id": .string(item.id), "mode": "pulse"]
    #expect(code(await API(store: store, launch: { _ in }).call("vpn_protocol", args)) == "protocol_set")
    #expect(try store.read().endpoints.map(\.transport) == [.pulse])
    first.release()
    #expect(try AddEntry.lock(store) != nil)
}

// spec-example: mcp-tools / fixed limits of adding
@Test func vpnAddWaitsFortyFiveSeconds() {
    #expect(AddLauncher(executable: URL(fileURLWithPath: "/usr/bin/true")).wait == .seconds(45))
}

// spec-example: mcp-tools / list without connections
@Test func anEmptyListSaysHowToAddAConnection() async throws {
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let result = await API(store: store, launch: { _ in }).call("vpn_list", [:])
    #expect(code(result) == "profiles" && listed(result).isEmpty && result.isError != true)
    let message = text(fields(result)["message"]) ?? ""
    #expect(message.contains("vpn_add") && message.contains("che-vpn add"))
}

// spec-example: mcp-tools / guidance for a client
@Test func theServerTellsAClientWhatOnlyThePersonDecides() {
    let guidance = Command.instructions
    for name in ["vpn_add", "vpn_remove", "vpn_forget", "vpn_remember", "vpn_protocol"] {
        #expect(guidance.contains(name), "\(name)")
    }
    #expect(guidance.contains("請勿索取或代填網址") && guidance.contains("本人明確要求"))
}

// spec-example: mcp-tools / remembering is switched on while website data is being cleared
@Test func rememberingSwitchedOnDuringTheClearingDoesNotStopTheChange() async throws {
    for tool in ["vpn_forget", "vpn_remove"] {
        let (store, dir) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try store.add("https://vpn.example.org/portal")
        try store.remember(item.id, enabled: true)
        let api = API(
            store: store, launch: { _ in },
            clear: { id, _ in try Store(directory: dir).remember(id, enabled: true) })
        let result = await api.call(tool, ["profile_id": .string(item.id)])
        #expect(code(result) == (tool == "vpn_forget" ? "forgotten" : "removed"), "\(tool)")
        let entry = try store.read().endpoints.first
        #expect(tool == "vpn_forget" ? entry?.rememberLogin == false : entry == nil, "\(tool)")
    }
    // The removal itself is one write that does not depend on the preference once the data is cleared.
    let (store, dir) = temporaryStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let item = try store.add("https://vpn.example.org/portal")
    try store.remember(item.id, enabled: true)
    #expect(throws: VPNError.busy) { try store.remove(item.id) }
    try store.remove(item.id, cleared: true)
    #expect(try store.read().endpoints.isEmpty)
}
